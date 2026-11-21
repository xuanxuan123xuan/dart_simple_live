import CFNetwork
import CryptoKit
import Foundation
import Network
import SimpleLiveTVOSCore
import zlib

typealias DanmakuContinuation = AsyncThrowingStream<DanmakuEvent, Error>.Continuation

struct DanmakuConnection {
    let request: URLRequest
    let initialFrames: [Data]
    let heartbeatInterval: Duration
    let heartbeat: () -> Data
    var usesNetworkWebSocket = false
    let decode: (Data) throws -> (events: [DanmakuEvent], reply: Data?)

    static func stream(keepsReconnecting: Bool = false,
                       connect: @escaping @Sendable () async throws -> DanmakuConnection) -> AsyncThrowingStream<DanmakuEvent, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(128)) { continuation in
            let task = Task {
                var failures = 0
                var recent = keepsReconnecting ? RecentDanmakuFrames() : nil
                while !Task.isCancelled {
                    let startedAt = ContinuousClock.now
                    do {
                        try Task.checkCancellation()
                        let connection = try await connect()
                        try await connection.consume(continuation, recent: &recent)
                        continuation.finish()
                        return
                    } catch {
                        if Task.isCancelled { break }
                        if keepsReconnecting && startedAt.duration(to: .now) >= .seconds(30) { failures = 0 }
                        failures = min(failures + 1, 4)
                        if failures >= 3 && !keepsReconnecting {
                            continuation.finish(throwing: error)
                            return
                        }
                        do { try await Task.sleep(for: .seconds(1 << failures)) }
                        catch { break }
                    }
                }
                continuation.finish()
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private func consume(_ continuation: DanmakuContinuation, recent: inout RecentDanmakuFrames?) async throws {
        let socket = DanmakuWebSocket(request: request, usesNetworkWebSocket: usesNetworkWebSocket)
        defer { socket.cancel() }
        try await withTaskCancellationHandler {
            for frame in initialFrames { try await socket.send(frame) }
            let heartbeat = Task {
                do {
                    while !Task.isCancelled {
                        try await socket.send(self.heartbeat())
                        try await Task.sleep(for: heartbeatInterval)
                    }
                } catch {
                    if !Task.isCancelled { socket.cancel() }
                }
            }
            defer { heartbeat.cancel() }
            while !Task.isCancelled {
                guard let frame = try await socket.receive() else { continue }
                let result = try decode(frame)
                if let reply = result.reply { try await socket.send(reply) }
                if !result.events.isEmpty, recent?.insert(frame) == false { continue }
                for event in result.events { continuation.yield(event) }
            }
        } onCancel: {
            socket.cancel()
        }
    }
}

private struct RecentDanmakuFrames {
    private var order: [SHA256.Digest] = []
    private var known: Set<SHA256.Digest> = []

    mutating func insert(_ frame: Data) -> Bool {
        let digest = SHA256.hash(data: frame)
        guard known.insert(digest).inserted else { return false }
        order.append(digest)
        if order.count > 128 { known.remove(order.removeFirst()) }
        return true
    }
}

private enum DanmakuWebSocket: Sendable {
    case session(URLSessionWebSocketTask)
    case network(NWConnection)

    private static let queue = DispatchQueue(label: "simple-live.danmaku-websocket")
    private static let maximumMessageSize = 4 * 1024 * 1024

    init(request: URLRequest, usesNetworkWebSocket: Bool) {
        if usesNetworkWebSocket, let url = request.url, let parameters = Self.networkParameters(for: request) {
            let connection = NWConnection(to: .url(url), using: parameters)
            self = .network(connection)
            connection.start(queue: Self.queue)
        } else {
            let task = URLSession.shared.webSocketTask(with: request)
            task.maximumMessageSize = Self.maximumMessageSize
            self = .session(task)
            task.resume()
        }
    }

    private static func networkParameters(for request: URLRequest) -> NWParameters? {
        guard let url = request.url, var address = URLComponents(url: url, resolvingAgainstBaseURL: false),
              address.scheme == "wss" else { return nil }
        address.scheme = "https"
        guard let proxyURL = address.url,
              let settings = CFNetworkCopySystemProxySettings()?.takeRetainedValue(),
              let proxies = CFNetworkCopyProxiesForURL(proxyURL as CFURL, settings).takeRetainedValue() as? [[String: Any]],
              let proxy = proxies.first, let type = proxy[kCFProxyTypeKey as String] as? String else { return nil }

        let tcp = NWProtocolTCP.Options()
        tcp.connectionTimeout = 10
        let parameters = NWParameters(tls: NWProtocolTLS.Options(), tcp: tcp)
        if type != kCFProxyTypeNone as String {
            guard let host = proxy[kCFProxyHostNameKey as String] as? String,
                  let rawPort = proxy[kCFProxyPortNumberKey as String] as? Int,
                  let port = UInt16(exactly: rawPort).flatMap(NWEndpoint.Port.init(rawValue:)) else { return nil }
            let endpoint = NWEndpoint.hostPort(host: .init(host), port: port)
            let configuration: ProxyConfiguration
            if [kCFProxyTypeHTTP as String, kCFProxyTypeHTTPS as String].contains(type) {
                configuration = ProxyConfiguration(httpCONNECTProxy: endpoint)
            } else if type == kCFProxyTypeSOCKS as String {
                configuration = ProxyConfiguration(socksv5Proxy: endpoint)
            } else {
                return nil
            }
            let privacyContext = NWParameters.PrivacyContext(description: "Simple Live Danmaku")
            privacyContext.proxyConfigurations = [configuration]
            parameters.setPrivacyContext(privacyContext)
        }
        let options = NWProtocolWebSocket.Options()
        options.autoReplyPing = true
        options.maximumMessageSize = maximumMessageSize
        options.setAdditionalHeaders((request.allHTTPHeaderFields ?? [:]).map { (name: $0.key, value: $0.value) })
        parameters.defaultProtocolStack.applicationProtocols.insert(options, at: 0)
        return parameters
    }

    func send(_ frame: Data) async throws {
        switch self {
        case let .session(task):
            try await task.send(.data(frame))
        case let .network(connection):
            let context = NWConnection.ContentContext(identifier: "danmaku", metadata: [NWProtocolWebSocket.Metadata(opcode: .binary)])
            try await withCheckedThrowingContinuation { (continuation: CheckedContinuation<Void, Error>) in
                connection.send(content: frame, contentContext: context, isComplete: true, completion: .contentProcessed { error in
                    if let error { continuation.resume(throwing: error) }
                    else { continuation.resume() }
                })
            }
        }
    }

    func receive() async throws -> Data? {
        switch self {
        case let .session(task):
            if case let .data(frame) = try await task.receive() { return frame }
            return nil
        case let .network(connection):
            return try await withCheckedThrowingContinuation { continuation in
                connection.receiveMessage { data, context, _, error in
                    if let error { continuation.resume(throwing: error); return }
                    let message = context?.protocolMetadata(definition: NWProtocolWebSocket.definition) as? NWProtocolWebSocket.Metadata
                    if context == nil || message?.opcode == .close {
                        continuation.resume(throwing: URLError(.networkConnectionLost))
                    } else {
                        continuation.resume(returning: message?.opcode == .binary ? data : nil)
                    }
                }
            }
        }
    }

    func cancel() {
        switch self {
        case let .session(task): task.cancel(with: .goingAway, reason: nil)
        case let .network(connection): connection.cancel()
        }
    }
}

enum DanmakuCompression {
    static func inflate(_ bytes: Data) throws -> Data {
        guard !bytes.isEmpty, bytes.count <= 4 * 1024 * 1024 else { throw LiveProviderError.invalidResponse }
        var stream = z_stream()
        // Auto-detect gzip or zlib wrapping and verify its checksum.
        guard inflateInit2_(&stream, 47, ZLIB_VERSION, Int32(MemoryLayout<z_stream>.size)) == Z_OK else {
            throw LiveProviderError.invalidResponse
        }
        defer { inflateEnd(&stream) }
        var output = Data()
        var buffer = [UInt8](repeating: 0, count: 32 * 1024)
        return try bytes.withUnsafeBytes { input in
            stream.next_in = UnsafeMutablePointer(mutating: input.bindMemory(to: UInt8.self).baseAddress)
            stream.avail_in = UInt32(bytes.count)
            while true {
                let (result, written) = buffer.withUnsafeMutableBufferPointer { chunk in
                    stream.next_out = chunk.baseAddress
                    stream.avail_out = UInt32(chunk.count)
                    let result = zlib.inflate(&stream, Z_NO_FLUSH)
                    return (result, chunk.count - Int(stream.avail_out))
                }
                guard output.count + written <= 4 * 1024 * 1024 else { throw LiveProviderError.invalidResponse }
                output.append(contentsOf: buffer.prefix(written))
                if result == Z_STREAM_END { return output }
                guard result == Z_OK, written > 0 else { throw LiveProviderError.invalidResponse }
            }
        }
    }
}

struct ProtoMessage {
    private enum Value {
        case integer(UInt64)
        case bytes(Data)
    }

    private var fields: [Int: [Value]] = [:]

    init(_ data: Data) throws {
        guard data.count <= 4 * 1024 * 1024 else { throw LiveProviderError.invalidResponse }
        let bytes = Array(data)
        var index = 0
        func varint() throws -> UInt64 {
            var result: UInt64 = 0
            for shift in stride(from: 0, through: 63, by: 7) {
                guard index < bytes.count else { throw LiveProviderError.invalidResponse }
                let value = bytes[index]
                index += 1
                guard shift != 63 || value <= 1 else { throw LiveProviderError.invalidResponse }
                result |= UInt64(value & 127) << shift
                if value < 128 { return result }
            }
            throw LiveProviderError.invalidResponse
        }
        var count = 0
        while index < bytes.count {
            count += 1
            let tag = try varint()
            guard (1...536870911).contains(tag >> 3), count <= 8192 else { throw LiveProviderError.invalidResponse }
            let field = Int(tag >> 3)
            switch tag & 7 {
            case 0:
                fields[field, default: []].append(.integer(try varint()))
            case 2:
                let length = try varint()
                guard length <= UInt64(bytes.count - index) else { throw LiveProviderError.invalidResponse }
                let end = index + Int(length)
                fields[field, default: []].append(.bytes(Data(bytes[index..<end])))
                index = end
            case 1, 5:
                let length = tag & 7 == 1 ? 8 : 4
                guard bytes.count - index >= length else { throw LiveProviderError.invalidResponse }
                index += length
            default: throw LiveProviderError.invalidResponse
            }
        }
    }

    func number(_ field: Int) -> UInt64 {
        if case let .integer(value) = fields[field]?.last { return value }
        return 0
    }

    func data(_ field: Int) -> Data { values(field).last ?? Data() }

    func values(_ field: Int) -> [Data] {
        (fields[field] ?? []).compactMap { if case let .bytes(value) = $0 { value } else { nil } }
    }

    func text(_ field: Int) -> String { String(decoding: data(field), as: UTF8.self) }
}

struct ProtoWriter {
    private(set) var data = Data()

    mutating func number(_ field: Int, _ value: UInt64) {
        varint(UInt64(field << 3))
        varint(value)
    }

    mutating func bytes(_ field: Int, _ value: Data) {
        varint(UInt64(field << 3 | 2))
        varint(UInt64(value.count))
        data.append(value)
    }

    mutating func text(_ field: Int, _ value: String) {
        if !value.isEmpty { bytes(field, Data(value.utf8)) }
    }

    private mutating func varint(_ value: UInt64) {
        var value = value
        while value >= 128 {
            data.append(UInt8(value & 127) | 128)
            value >>= 7
        }
        data.append(UInt8(value))
    }
}
