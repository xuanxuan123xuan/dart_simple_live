import AVFoundation
import Foundation
import KSPlayer
import Observation
import SimpleLiveTVOSCore
import UIKit

@MainActor
@Observable
final class PlaybackEngine {
    private(set) var player: AVPlayer?
    private(set) var nativeView: UIView?
    private(set) var state: PlaybackState = .idle
    private(set) var currentLine: Int?
    private(set) var pausedByUser = false
    private(set) var volume: Int
    private(set) var isMuted = false
    private(set) var isAudioSuppressed = false

    var isEffectivelyMuted: Bool { isMuted || isAudioSuppressed }

    private static let configureLogging: Void = {
        KSOptions.logger = PrivateMediaLogger()
        KSOptions.logLevel = .panic
    }()
    private var failover = PlaybackFailoverController()
    private var runID = UUID()
    private var nativePlayer: KSPlayerLayer?
    @ObservationIgnored private weak var videoLayer: AVPlayerLayer?
    @ObservationIgnored private var huyaFLVOptions: HuyaFLVOptions?
    private let defaults: UserDefaults

    init(initialVolume: Int? = nil, defaults: UserDefaults = .standard) {
        self.defaults = defaults
        volume = min(100, max(0, initialVolume ?? PlaybackTuning(defaults: defaults).initialVolume))
    }

    func run(resources: [PlaybackResource], preferredLine: Int? = nil) async throws {
        try Task.checkCancellation()
        stop()
        let id = runID
        defer {
            if runID == id { stop() }
        }
        var attempt = try failover.begin(resources: resources, preferredLine: preferredLine)
        while true {
            try Task.checkCancellation()
            guard runID == id else { throw CancellationError() }
            currentLine = attempt.resource.lineIndex
            state = pausedByUser ? .paused : .preparing
            do {
                try await play(attempt, id: id)
                return
            } catch is CancellationError {
                throw CancellationError()
            } catch {
                guard runID == id, !Task.isCancelled else { throw CancellationError() }
                releaseBackend()
                do {
                    attempt = try failover.failCurrent(generation: attempt.generation)
                } catch {
                    throw LiveProviderError.noPlayback
                }
            }
        }
    }

    func stop() {
        runID = UUID()
        releaseBackend()
        failover.stop()
        currentLine = nil
        state = .stopped
    }

    private func releaseBackend() {
        videoLayer = nil
        player?.pause()
        player?.replaceCurrentItem(with: nil)
        player = nil
        huyaFLVOptions?.cancel()
        huyaFLVOptions = nil
        nativePlayer?.pause()
        nativePlayer?.stop()
        nativePlayer = nil
        nativeView = nil
    }

    func attachVideoLayer(_ layer: AVPlayerLayer) {
        guard layer.player === player, player != nil else { return }
        videoLayer = layer
    }

    private func play(_ attempt: PlaybackAttempt, id: UUID) async throws {
        let resource = attempt.resource
        switch resource.protocolKind {
        case .hls where resource.url.scheme == "https":
            try await playHLS(attempt, id: id)
        case .hls, .flv, .rtmp:
            try await playNative(attempt, id: id)
        case .unknown: throw LiveProviderError.unsupported
        }
    }

    private func playHLS(_ attempt: PlaybackAttempt, id: UUID) async throws {
        let resource = attempt.resource
        let asset = AVURLAsset(url: resource.url, options: ["AVURLAssetHTTPHeaderFieldsKey": resource.headers])
        let item = AVPlayerItem(asset: asset)
        let buffering = PlaybackTuning(defaults: defaults).buffering
        if let buffer = buffering.seconds { item.preferredForwardBufferDuration = buffer }
        let player = AVPlayer(playerItem: item)
        self.player = player
        applyAudio()
        if !pausedByUser {
            if buffering == .lowLatency {
                // Start with available media and let AVPlayer resume automatically after stalls.
                player.playImmediately(atRate: 1)
            } else {
                player.play()
            }
        }
        var firstPositionWithoutVideo: Double?
        var displayedVideo = false
        try await monitor(attempt, id: id) {
            if item.status == .failed || player.status == .failed { throw LiveProviderError.noPlayback }
            let position = player.currentTime().seconds
            if !displayedVideo, let videoLayer {
                displayedVideo = videoLayer.isReadyForDisplay
                if !displayedVideo {
                    if player.timeControlStatus == .playing, position.isFinite {
                        let firstPosition = firstPositionWithoutVideo ?? position
                        firstPositionWithoutVideo = firstPosition
                        if position - firstPosition >= 4 { throw LiveProviderError.noPlayback }
                    }
                    return .nan
                }
            }
            return position
        }
    }

    private func playNative(_ attempt: PlaybackAttempt, id: UUID) async throws {
        _ = Self.configureLogging
        let resource = attempt.resource
        let useHuyaStream = resource.protocolKind == .flv && resource.url.scheme == "https"
            && resource.url.host?.lowercased().hasSuffix(".huya.com") == true
        let huyaOptions = useHuyaStream ? HuyaFLVOptions(resource: resource) : nil
        huyaFLVOptions = huyaOptions
        let options: KSOptions = huyaOptions ?? KSOptions()
        let tuning = PlaybackTuning(defaults: defaults)
        options.hardwareDecode = tuning.hardwareDecode
        if let buffer = tuning.buffering.seconds {
            options.preferredForwardBufferDuration = buffer
            options.maxBufferDuration = max(buffer * 3, 10)
        }
        options.registerRemoteControll = false
        options.appendHeader(resource.headers)
        let previousPlayerType = KSOptions.firstPlayerType
        KSOptions.firstPlayerType = KSMEPlayer.self
        let layer = KSPlayerLayer(url: resource.url, isAutoPlay: false, options: options)
        KSOptions.firstPlayerType = previousPlayerType
        nativePlayer = layer
        nativeView = layer.player.view
        applyAudio()
        if !pausedByUser { layer.play() }
        try await monitor(attempt, id: id) {
            if layer.state == .error || layer.state == .playedToTheEnd { throw LiveProviderError.noPlayback }
            if useHuyaStream, let view = self.nativeView as? MetalPlayView, view.window != nil, view.pixelBuffer == nil {
                return .nan
            }
            return layer.player.currentPlaybackTime
        }
    }

    func togglePlayback() { setPaused(!pausedByUser) }

    func setPaused(_ paused: Bool) {
        guard pausedByUser != paused else { return }
        pausedByUser = paused
        if paused {
            player?.pause()
            nativePlayer?.pause()
            state = .paused
        } else {
            player?.play()
            nativePlayer?.play()
            state = .preparing
        }
    }

    func setVolume(_ value: Int) {
        volume = min(100, max(0, value))
        applyAudio()
    }

    func setMuted(_ muted: Bool) {
        isMuted = muted
        applyAudio()
    }

    func setAudioSuppressed(_ suppressed: Bool) {
        guard isAudioSuppressed != suppressed else { return }
        isAudioSuppressed = suppressed
        applyAudio()
    }

    private func applyAudio() {
        let gain = Float(volume) / 100
        player?.volume = gain
        player?.isMuted = isEffectivelyMuted
        nativePlayer?.player.playbackVolume = gain
        nativePlayer?.player.isMuted = isEffectivelyMuted
    }

    private func monitor(_ attempt: PlaybackAttempt, id: UUID, sample: () throws -> Double) async throws {
        var progress = PlaybackProgress(now: .now)
        while true {
            try await Task.sleep(for: .milliseconds(350))
            guard id == runID else { throw CancellationError() }
            if pausedByUser {
                progress.pause(at: .now)
                continue
            }
            let hadStarted = progress.hasStarted
            guard let nextState = try progress.observe(position: sample(), now: .now) else { continue }
            if !hadStarted && nextState == .playing {
                try failover.markPlaying(lineIndex: attempt.resource.lineIndex, generation: attempt.generation)
            }
            if state != nextState { state = nextState }
        }
    }
}

struct PlaybackProgress {
    private var lastProgress: ContinuousClock.Instant
    private var lastPosition: Double?
    private(set) var hasStarted = false

    init(now: ContinuousClock.Instant) {
        lastProgress = now
    }

    mutating func pause(at now: ContinuousClock.Instant) {
        lastProgress = now
        lastPosition = nil
    }

    mutating func observe(position: Double, now: ContinuousClock.Instant) throws -> PlaybackState? {
        if position.isFinite {
            if let lastPosition, abs(position - lastPosition) > 0.03 {
                self.lastPosition = position
                lastProgress = now
                hasStarted = true
                return .playing
            }
            lastPosition = lastPosition ?? position
        }

        let stalledFor = lastProgress.duration(to: now)
        if stalledFor > .seconds(15) { throw LiveProviderError.noPlayback }
        if hasStarted && stalledFor >= .seconds(1) { return .buffering }
        return nil
    }
}

private final class HuyaFLVOptions: KSOptions {
    private let input: HTTPFLVInput

    init(resource: PlaybackResource) {
        input = HTTPFLVInput(resource: resource)
        super.init()
    }

    override func process(url: URL) -> AbstractAVIOContext? {
        input.start()
        return input
    }

    func cancel() { input.close() }
}

private final class HTTPFLVInput: AbstractAVIOContext {
    private let buffer: HTTPFLVBuffer

    init(resource: PlaybackResource) {
        buffer = HTTPFLVBuffer(resource: resource)
        super.init()
    }

    func start() { buffer.start() }

    override func read(buffer destination: UnsafePointer<UInt8>?, size: Int32) -> Int32 {
        guard let destination, size > 0 else { return -EINVAL }
        return buffer.read(into: UnsafeMutablePointer(mutating: destination), size: Int(size))
    }

    override func seek(offset: Int64, whence: Int32) -> Int64 { -1 }

    override func close() { buffer.cancel() }
}

private final class HTTPFLVBuffer: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    private let condition = NSCondition()
    private let highWaterMark = 4 * 1024 * 1024
    private var pending = Data()
    private var offset = 0
    private var session: URLSession?
    private var task: URLSessionDataTask?
    private var started = false
    private var finished = false
    private var suspended = false

    init(resource: PlaybackResource) {
        super.init()
        var request = URLRequest(url: resource.url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 10)
        request.allHTTPHeaderFields = resource.headers
        let session = URLSession(configuration: .ephemeral, delegate: self, delegateQueue: nil)
        self.session = session
        task = session.dataTask(with: request)
    }

    func start() {
        condition.lock()
        defer { condition.unlock() }
        guard !started, !finished else { return }
        started = true
        task?.resume()
    }

    func read(into destination: UnsafeMutablePointer<UInt8>, size: Int) -> Int32 {
        condition.lock()
        defer { condition.unlock() }
        let deadline = Date().addingTimeInterval(10)
        while offset == pending.count && !finished {
            if !condition.wait(until: deadline) && offset == pending.count && !finished { return -ETIMEDOUT }
        }
        let count = min(size, pending.count - offset)
        guard count > 0 else { return KSPlayer.AVError.eof.code }
        pending.copyBytes(to: destination, from: offset..<(offset + count))
        offset += count
        let remaining = pending.count - offset
        if remaining == 0 {
            pending.removeAll(keepingCapacity: true)
            offset = 0
        } else if offset >= highWaterMark / 4 && remaining <= offset {
            pending = Data(pending[offset...])
            offset = 0
        }
        if suspended && !finished && remaining < highWaterMark / 2 {
            suspended = false
            task?.resume()
        }
        return Int32(count)
    }

    func cancel() {
        condition.lock()
        finished = true
        pending.removeAll()
        offset = 0
        let session = self.session
        self.session = nil
        task = nil
        condition.broadcast()
        condition.unlock()
        session?.invalidateAndCancel()
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive response: URLResponse,
                    completionHandler: @escaping (URLSession.ResponseDisposition) -> Void) {
        let response = response as? HTTPURLResponse
        completionHandler(response?.statusCode == 200 ? .allow : .cancel)
    }

    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        condition.lock()
        defer { condition.unlock() }
        guard !finished else { return }
        pending.append(data)
        if !suspended && pending.count - offset >= highWaterMark {
            suspended = true
            dataTask.suspend()
        }
        condition.signal()
    }

    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        condition.lock()
        finished = true
        self.session = nil
        self.task = nil
        condition.broadcast()
        condition.unlock()
        session.finishTasksAndInvalidate()
    }
}

private struct PrivateMediaLogger: LogHandler {
    // FFmpeg diagnostic messages can include temporary CDN credentials.
    func log(level: KSPlayer.LogLevel, message: CustomStringConvertible, file: String, function: String, line: UInt) {}
}
