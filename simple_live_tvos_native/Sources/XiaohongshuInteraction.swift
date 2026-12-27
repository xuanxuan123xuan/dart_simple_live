import Foundation
import SimpleLiveTVOSCore

/// One cursor and bounded deduplication window per active room subscription.
struct XiaohongshuInteraction {
    struct Stats: Sendable {
        let audience: String?
        let received: Int
        let emitted: Int
    }

    struct Batch {
        let events: [DanmakuEvent]
        let stats: Stats
        let delay: Duration
    }

    private enum Key: Hashable {
        case id(String)
        case text(timestamp: String, author: String, message: String)
    }

    private let roomID: String
    private var seen = Set<Key>()
    private var recent: [Key] = []
    private(set) var cursor = 0

    init(roomID: String) { self.roomID = roomID }

    mutating func next(retryDelay: Duration = .seconds(1), fetch: (Int) async throws -> Data) async throws -> Batch {
        var attempts = 0
        while true {
            try Task.checkCancellation()
            attempts += 1
            do {
                let bytes = try await fetch(cursor)
                try Task.checkCancellation()
                return try consume(JSONObject.decode(bytes))
            } catch LiveProviderError.serviceUnavailable where attempts < 3 {
                try await Task.sleep(for: retryDelay)
            }
        }
    }

    static func resumeDate(_ header: String?, now: Date) -> Date {
        if let value = header?.trimmingCharacters(in: .whitespacesAndNewlines) {
            if let seconds = Int(value), seconds > 0 { return now.addingTimeInterval(TimeInterval(seconds)) }
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(secondsFromGMT: 0)
            formatter.dateFormat = "EEE',' dd MMM yyyy HH':'mm':'ss z"
            if let date = formatter.date(from: value), date > now { return date }
        }
        return now.addingTimeInterval(5)
    }

    mutating func consume(_ result: JSONObject) throws -> Batch {
        switch result.integer("code") {
        case -101, 401: throw LiveProviderError.authenticationRequired
        case 403, 406: throw LiveProviderError.remote("评论访问受限，请检查小红书网页会话")
        case 429: throw LiveProviderError.rateLimited
        case nil, 0: break
        default: throw LiveProviderError.invalidResponse
        }
        let data = result.fields["data"] == nil ? result : result["data"]
        guard result.bool("success") != false,
              result.fields["code"] == nil || result.integer("code") != nil,
              data.fields["endTimestamp"] == nil || (data.integer("endTimestamp") ?? -1) >= 0 else {
            throw LiveProviderError.invalidResponse
        }
        let audience = Self.firstText(data, ["displayViewerCount", "viewerCount"])
        if let raw = data.fields["comments"] {
            guard raw is [[String: Any]] else { throw LiveProviderError.invalidResponse }
        } else if audience.isEmpty && data.integer("endTimestamp") == nil {
            throw LiveProviderError.invalidResponse
        }
        let comments = data.objects("comments")
        var events = [DanmakuEvent]()
        var validMessage = false
        for comment in comments {
            guard let raw = comment.fields["desc"] as? String else { continue }
            let message = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !message.isEmpty else { continue }
            validMessage = true
            let name = comment["profile"].text("nickname").trimmingCharacters(in: .whitespacesAndNewlines)
            let author = name.isEmpty ? "小红书用户" : name
            let id = Self.firstText(comment, ["id", "commentId"])
            let key: Key
            if id.isEmpty {
                // No reliable time means repeated identical messages can merge within this window.
                let time = Self.firstText(comment, ["timestamp", "createTime", "createdAt", "create_time", "time"])
                key = .text(timestamp: time, author: author, message: message)
            } else {
                key = .id(id)
            }
            guard seen.insert(key).inserted else { continue }
            recent.append(key)
            if recent.count > 1000 { seen.remove(recent.removeFirst()) }
            events.append(DanmakuEvent(
                id: id.isEmpty ? UUID().uuidString : id, room: RoomKey(provider: .xiaohongshu, roomId: roomID),
                userName: author, message: message, color: DanmakuColor(red: 255, green: 255, blue: 255),
                spans: DanmakuEmoji.xiaohongshu(message)
            ))
        }
        guard validMessage || comments.isEmpty else { throw LiveProviderError.invalidResponse }
        cursor = max(cursor, data.integer("endTimestamp") ?? 0)
        let interval = data.integer("nextRequestInterval") ?? data.integer("next_request_interval") ?? 0
        let stats = Stats(audience: audience.isEmpty ? nil : audience, received: comments.count, emitted: events.count)
        return Batch(events: events, stats: stats, delay: .milliseconds(interval > 0 ? interval : 5000))
    }

    private static func firstText(_ source: JSONObject, _ names: [String]) -> String {
        names.lazy.map { source.text($0).trimmingCharacters(in: .whitespacesAndNewlines) }.first { !$0.isEmpty } ?? ""
    }
}
