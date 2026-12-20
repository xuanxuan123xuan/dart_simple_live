import AVFoundation
import AVKit
import Flutter

/// A single manual PiP session, owned by the existing libmpv video output.
/// All AVKit operations and Flutter messages run on the platform thread.
final class LivePictureInPicture: NSObject, AVPictureInPictureControllerDelegate,
  AVPictureInPictureSampleBufferPlaybackDelegate {
  static var isSupported: Bool {
    AVPictureInPictureController.isPictureInPictureSupported()
  }

  private let handle: Int64
  private let channel: FlutterMethodChannel
  private let layer = AVSampleBufferDisplayLayer()
  private var controller: AVPictureInPictureController!
  private var startResult: FlutterResult?
  private var onFinish: (() -> Void)?
  private var readiness: NSKeyValueObservation?
  private var requested = false
  private var restoring = false
  private var format: CMVideoFormatDescription?
  private var lastFrame = CMTime.invalid
  var playing = true {
    didSet {
      if oldValue != playing { controller.invalidatePlaybackState() }
    }
  }

  init?(handle: Int64, channel: FlutterMethodChannel) {
    guard Self.isSupported, UIApplication.shared.applicationState == .active,
          let window = UIApplication.shared.connectedScenes
            .compactMap({ $0 as? UIWindowScene })
            .first(where: { $0.activationState == .foregroundActive })?.keyWindow else {
      return nil
    }
    self.handle = handle
    self.channel = channel
    super.init()
    // Keep the source in the window hierarchy behind Flutter. No overlay
    // obscures the room controls, and AVKit can animate back into this window.
    layer.frame = window.bounds
    layer.videoGravity = .resizeAspect
    window.layer.insertSublayer(layer, at: 0)
    let source = AVPictureInPictureController.ContentSource(
      sampleBufferDisplayLayer: layer, playbackDelegate: self)
    controller = AVPictureInPictureController(contentSource: source)
    controller.delegate = self
    controller.canStartPictureInPictureAutomaticallyFromInline = false
    controller.requiresLinearPlayback = true
  }

  func start(result: @escaping FlutterResult, onFinish: @escaping () -> Void) {
    self.startResult = result
    self.onFinish = onFinish
    readiness = controller.observe(\.isPictureInPicturePossible, options: [.new]) { [weak self] _, _ in
      DispatchQueue.main.async { self?.startIfReady() }
    }
    DispatchQueue.main.asyncAfter(deadline: .now() + 8) { [weak self] in
      guard let self = self, self.startResult != nil else { return }
      let reason = !self.lastFrame.isValid ? "no_frame" :
        (self.requested ? "start_timeout" : "not_possible")
      if self.requested { self.controller.stopPictureInPicture() }
      self.finish(error: FlutterError(code: "pip_timeout", message: reason, details: nil))
    }
  }

  func enqueue(_ frame: CVPixelBuffer) {
    if layer.status == .failed || layer.requiresFlushToResumeDecoding {
      layer.flush()
    }
    guard layer.isReadyForMoreMediaData else { return }
    let now = CMClockGetTime(CMClockGetHostTimeClock())
    if lastFrame.isValid && CMTimeSubtract(now, lastFrame).seconds < 1.0 / 32.0 { return }
    if format == nil || !CMVideoFormatDescriptionMatchesImageBuffer(format!, imageBuffer: frame) {
      guard CMVideoFormatDescriptionCreateForImageBuffer(
        allocator: kCFAllocatorDefault, imageBuffer: frame, formatDescriptionOut: &format
      ) == noErr else { return }
    }
    guard let format = format else { return }
    var sample: CMSampleBuffer?
    var timing = CMSampleTimingInfo(duration: .invalid, presentationTimeStamp: now, decodeTimeStamp: .invalid)
    guard CMSampleBufferCreateReadyWithImageBuffer(
      allocator: kCFAllocatorDefault, imageBuffer: frame, formatDescription: format,
      sampleTiming: &timing, sampleBufferOut: &sample
    ) == noErr, let sample = sample else { return }
    // libmpv has already synchronized this frame with its audio clock.
    if let attachments = CMSampleBufferGetSampleAttachmentsArray(sample, createIfNecessary: true) {
      let entry = unsafeBitCast(CFArrayGetValueAtIndex(attachments, 0), to: CFMutableDictionary.self)
      CFDictionarySetValue(entry, Unmanaged.passUnretained(kCMSampleAttachmentKey_DisplayImmediately).toOpaque(),
                           Unmanaged.passUnretained(kCFBooleanTrue).toOpaque())
    }
    layer.enqueue(sample)
    lastFrame = now
    startIfReady()
  }

  private func startIfReady() {
    guard !requested, startResult != nil, lastFrame.isValid,
          controller.isPictureInPicturePossible else { return }
    requested = true
    readiness = nil
    controller.startPictureInPicture()
  }

  func stop() {
    if requested { controller.stopPictureInPicture() }
    finish()
  }

  private func finish(error: FlutterError? = nil) {
    guard let cleanup = onFinish else { return }
    onFinish = nil
    readiness = nil
    controller.delegate = nil
    controller.contentSource = nil
    layer.flushAndRemoveImage()
    layer.removeFromSuperlayer()
    cleanup()
    if let result = startResult {
      startResult = nil
      if let error = error {
        result(error)
      } else {
        result(false)
      }
    } else {
      channel.invokeMethod("stopped", arguments: ["handle": handle, "restoring": restoring])
    }
  }

  func pictureInPictureControllerDidStartPictureInPicture(_ controller: AVPictureInPictureController) {
    startResult?(true)
    startResult = nil
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  failedToStartPictureInPictureWithError error: Error) {
    let failure = error as NSError
    finish(error: FlutterError(
      code: "pip_start_failed",
      message: "\(failure.domain): \(failure.localizedDescription)",
      details: failure.code
    ))
  }

  func pictureInPictureControllerDidStopPictureInPicture(_ controller: AVPictureInPictureController) {
    finish()
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  restoreUserInterfaceForPictureInPictureStopWithCompletionHandler done: @escaping (Bool) -> Void) {
    // The same room and its Flutter texture remain mounted during PiP.
    restoring = true
    done(true)
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController, setPlaying playing: Bool) {
    channel.invokeMethod(playing ? "play" : "pause", arguments: ["handle": handle])
  }

  func pictureInPictureControllerIsPlaybackPaused(_ controller: AVPictureInPictureController) -> Bool {
    !playing
  }

  func pictureInPictureControllerTimeRangeForPlayback(_ controller: AVPictureInPictureController) -> CMTimeRange {
    CMTimeRange(start: .zero, duration: .positiveInfinity)
  }

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  didTransitionToRenderSize newRenderSize: CMVideoDimensions) {}

  func pictureInPictureController(_ controller: AVPictureInPictureController,
                                  skipByInterval interval: CMTime, completion done: @escaping @Sendable () -> Void) {
    done()
  }
}
