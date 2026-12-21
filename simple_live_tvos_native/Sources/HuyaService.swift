import CryptoKit
import Foundation
import SimpleLiveTVOSCore
#if os(tvOS)
import VideoToolbox
#endif

actor HuyaService: LiveProviderService, DanmakuService {
    private static var supportsHEVC: Bool {
        #if os(tvOS)
        return VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)
        #else
        return true
        #endif
    }

    private static let mobile = "https://m.huya.com/"
    private static let headers = [
        "Referer": mobile,
        "User-Agent": "Mozilla/5.0 (Linux; Android 11; Pixel 5) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/126.0.0.0 Mobile Safari/537.36",
    ]

    private let http = ProviderHTTP()
    private let accounts: AccountRequestCredentials

    init(accounts: AccountRequestCredentials = AccountRequestCredentials()) {
        self.accounts = accounts
    }

    private var account: AccountCredential? {
        guard let value = accounts.credential(for: .huya), (value.expiresAt ?? .distantFuture) > Date() else { return nil }
        return value
    }

    func categories() async throws -> [CategoryDescriptor] {
        var result: [CategoryDescriptor] = []
        for (type, name) in [("1", "网游"), ("2", "单机"), ("8", "娱乐"), ("3", "手游")] {
            try Task.checkCancellation()
            let json = try await http.json("https://live.cdn.huya.com/liveconfig/game/bussLive", query: ["bussType": type], headers: Self.headers)
            try Self.checkStatus(json)
            let children = json.objects("data").compactMap { item -> CategoryDescriptor? in
                let raw = item.text("gid")
                let id = raw.isEmpty ? item["gid"].text("value").components(separatedBy: ",").first ?? "" : raw
                let name = item.text("gameFullName")
                guard !id.isEmpty, !name.isEmpty else { return nil }
                return CategoryDescriptor(categoryId: id, name: name, parentId: type)
            }
            result.append(.group(type, name: name, children: children))
        }
        return result
    }

    func rooms(in listing: RoomListing, page: Int) async throws -> RoomPage {
        switch listing {
        case let .search(keyword, mode):
            let offset = (page - 1) * 20
            let json = try await http.json("https://search.cdn.huya.com/", query: [
                "m": "Search", "do": "getSearchContent", "q": keyword, "uid": "0", "v": mode == .anchors ? "1" : "4", "typ": "-5",
                "livestate": "0", "rows": "20", "start": String(offset),
            ], headers: Self.headers)["response"][mode == .anchors ? "1" : "3"]
            guard let count = json.integer("numFound") else { throw LiveProviderError.invalidResponse }
            let rooms = json.objects("docs").compactMap { item in
                if mode == .anchors {
                    return RoomDescriptor.anchor(provider: "huya", id: item.text("room_id"), name: item.text("game_nick"),
                                                 avatar: item.text("game_avatarUrl180"), isLive: item.bool("gameLiveOn"))
                }
                return Self.room(item, idKey: "room_id", titleKeys: ["game_introduction", "game_roomName"],
                          coverKey: "game_screenshot", nameKey: "game_nick")
            }
            return RoomPage(rooms: rooms, hasMore: count > offset + 20)
        default:
            var query = ["m": "LiveList", "do": "getLiveListByPage", "tagAll": "0", "page": String(page)]
            if case let .category(category) = listing { query["gameId"] = category.categoryId }
            let json = try await http.json("https://www.huya.com/cache.php", query: query, headers: Self.headers)
            try Self.checkStatus(json)
            let data = json["data"]
            guard let total = data.integer("totalPage") else { throw LiveProviderError.invalidResponse }
            let rooms = data.objects("datas").compactMap {
                Self.room($0, idKey: "profileRoom", titleKeys: ["introduction", "roomName"], coverKey: "screenshot", nameKey: "nick")
            }
            return RoomPage(rooms: rooms, hasMore: page < total)
        }
    }

    func resolveRoom(_ input: String) async throws -> RoomDescriptor {
        let id = try normalizedRoomID(input, hosts: ["huya.com", "www.huya.com", "m.huya.com"])
        let data = try await detail(id)
        let live = data["roomInfo"]["tLiveInfo"]
        let title = [live.text("sIntroduction"), live.text("sRoomName")].first { !$0.isEmpty } ?? id
        let resolvedID = live.text("lProfileRoom")
        return RoomDescriptor(provider: "huya", roomId: resolvedID.isEmpty || resolvedID == "0" ? id : resolvedID,
                              title: title, cover: normalizedImage(live.text("sScreenshot")),
                              userName: data["roomInfo"]["tProfileInfo"].text("sNick"),
                              isLive: data["roomInfo"].integer("eLiveStatus").flatMap { [0, 1, 2].contains($0) ? $0 == 2 : nil })
    }

    func qualities(roomId: String) async throws -> [LiveQuality] {
        let live: JSONObject
        var hasAccount = account != nil && Self.supportsHEVC
        do {
            live = try await liveDetail(roomId)
        } catch {
            try Task.checkCancellation()
            guard account != nil else { throw error }
            live = try await liveDetail(roomId, guest: true)
            hasAccount = false
        }
        let stream = live["tLiveStreamInfo"]
        var seen = Set<String>()
        let qualities = stream["vBitRateInfo"].objects("value").compactMap { value -> LiveQuality? in
            let name = value.text("sDisplayName")
            let id = value.text("iBitRate")
            guard !name.isEmpty, (hasAccount || !name.contains("HDR")), let bitrate = Int(id), bitrate >= 0,
                  seen.insert(id).inserted else { return nil }
            return LiveQuality(id: id, name: name, recoveryRank: bitrate == 0 ? Int.max : bitrate)
        }
        return qualities.isEmpty ? [LiveQuality(id: "0", name: "原画")] : qualities
    }

    func playback(roomId: String, quality: LiveQuality) async throws -> [PlaybackResource] {
        let credential = account
        do {
            let live = try await liveDetail(roomId)
            var resources = try Self.playbackResources(live: live, quality: quality,
                                                       cookie: Self.supportsHEVC ? credential?.cookie : nil)
            if resources.contains(where: { $0.url.query?.contains("codec=265") == true }),
               let fallback = try? Self.playbackResources(live: live, quality: quality) {
                resources.append(contentsOf: fallback)
            }
            return resources
        } catch {
            try Task.checkCancellation()
            guard credential != nil else { throw error }
            return try Self.playbackResources(live: await liveDetail(roomId, guest: true), quality: quality)
        }
    }

    static func playbackResources(live: JSONObject, quality: LiveQuality, cookie: String? = nil) throws -> [PlaybackResource] {
        let premium = cookie != nil && ["HDR", "蓝光", "原画"].contains { quality.name.contains($0) }
        let stream = live["tLiveStreamInfo"]
        let uid = UInt64(live.text("lYyid")) ?? 0
        var preferred: [(url: URL, kind: StreamProtocol)] = []
        var fallbackHTTP: [(url: URL, kind: StreamProtocol)] = []
        for (prefix, kind) in [("Flv", StreamProtocol.flv), ("Hls", .hls)] {
            for line in stream["vStreamInfo"].objects("value") {
                let name = line.text("sStreamName")
                let suffix = line.text("s\(prefix)UrlSuffix")
                let base = normalizedImage(line.text("s\(prefix)Url"))
                guard !name.isEmpty, !suffix.isEmpty, !base.isEmpty,
                      var url = URLComponents(string: "\(base)/\(name).\(suffix)"),
                      let scheme = url.scheme, ["https", "http"].contains(scheme), let host = url.host else { continue }
                url.queryItems = try Self.mediaQuery(line.text("s\(prefix)AntiCode"), stream: name, uid: uid, quality: quality.id, premium: premium)
                guard let resolved = url.url else { continue }
                if scheme == "http" {
                    if host.lowercased().hasSuffix(".huya.com"), url.port == nil {
                        url.scheme = "https"
                        if let secureURL = url.url { preferred.append((secureURL, kind)) }
                    }
                    fallbackHTTP.append((resolved, kind))
                } else {
                    preferred.append((resolved, kind))
                }
            }
        }
        var seen = Set<URL>()
        let candidates = (preferred + fallbackHTTP).filter { seen.insert($0.url).inserted }
        guard !candidates.isEmpty else { throw LiveProviderError.noPlayback }
        return candidates.enumerated().map { index, candidate in
            let host = candidate.url.host?.lowercased() ?? ""
            let trusted = candidate.url.scheme == "https" && (host == "huya.com" || host.hasSuffix(".huya.com"))
            return PlaybackResource(url: candidate.url, protocolKind: candidate.kind, headers: Self.headers.merging((trusted ? cookie : nil).map { ["Cookie": $0] } ?? [:]) { _, new in new },
                             quality: quality.name, lineIndex: index)
        }
    }

    private func liveDetail(_ id: String, guest: Bool = false) async throws -> JSONObject {
        let room = try await detail(id, guest: guest)["roomInfo"]
        switch room.integer("eLiveStatus") {
        case 2: break
        case 0, 1: throw LiveProviderError.offline
        default: throw LiveProviderError.invalidResponse
        }
        return room["tLiveInfo"]
    }

    private func detail(_ id: String, guest: Bool = false) async throws -> JSONObject {
        let room = try normalizedRoomID(id, hosts: [])
        let headers = Self.headers.merging((guest ? nil : account?.cookie).map { ["Cookie": $0] } ?? [:]) { _, new in new }
        let (data, _) = try await http.response(Self.mobile + room, headers: headers)
        guard let html = String(data: data, encoding: .utf8),
              let marker = html.range(of: #"window\.HNF_GLOBAL_INIT\s*=\s*"#, options: .regularExpression),
              let end = html.range(of: "</script>", range: marker.upperBound..<html.endIndex) else {
            throw LiveProviderError.invalidResponse
        }
        let source = html[marker.upperBound..<end.lowerBound].trimmingCharacters(in: CharacterSet(charactersIn: ";").union(.whitespacesAndNewlines))
            .replacingOccurrences(of: #"function.*?\(.*?\)\s*\{[\s\S]*?\}"#, with: "\"\"", options: .regularExpression)
        var parsed = try JSONObject.decode(Data(source.utf8)).fields
        for (key, name) in [("lChannelId", "_topSid"), ("lSubChannelId", "_subSid")] {
            let pattern = "\"" + key + "\"\\s*:\\s*(\\d+)"
            if let range = html.range(of: pattern, options: .regularExpression),
               let number = html[range].components(separatedBy: ":").last?.trimmingCharacters(in: .whitespacesAndNewlines) {
                parsed[name] = number
            }
        }
        let result = JSONObject(parsed)
        guard !result["roomInfo"].fields.isEmpty else { throw LiveProviderError.invalidRoom }
        return result
    }

    nonisolated func danmaku(roomId: String) -> AsyncThrowingStream<DanmakuEvent, Error> {
        DanmakuConnection.stream(keepsReconnecting: true) { try await self.danmakuConnection(roomId) }
    }

    private func danmakuConnection(_ id: String) async throws -> DanmakuConnection {
        let detail = try await detail(id)
        let live = detail["roomInfo"]["tLiveInfo"]
        let uid = Int64(live.text("lYyid")) ?? 0
        let channel = Int64(detail.text("_topSid")) ?? Int64(live.text("lChannelId")) ?? 0
        let sub = Int64(detail.text("_subSid")) ?? channel
        guard channel > 0, let url = URL(string: "wss://cdnws.api.huya.com") else { throw LiveProviderError.invalidResponse }
        var request = URLRequest(url: url)
        request.allHTTPHeaderFields = Self.headers
        return DanmakuConnection(request: request, initialFrames: [HuyaDanmaku.join(uid: uid, channel: channel, subchannel: sub)],
            heartbeatInterval: .seconds(60), heartbeat: { Data([0, 20, 29, 0, 12, 44, 54, 0, 76]) }, usesNetworkWebSocket: true
        ) { bytes in
            (try HuyaDanmaku.decode(bytes, roomID: id).map { [$0] } ?? [], nil)
        }
    }

    private static func checkStatus(_ json: JSONObject) throws {
        guard json.integer("status") == 200 else { throw LiveProviderError.invalidResponse }
    }

    private static func room(_ data: JSONObject, idKey: String, titleKeys: [String], coverKey: String, nameKey: String) -> RoomDescriptor? {
        let id = data.text(idKey)
        guard !id.isEmpty else { return nil }
        let title = titleKeys.lazy.map { data.text($0) }.first { !$0.isEmpty } ?? id
        return RoomDescriptor(provider: "huya", roomId: id, title: title, cover: normalizedImage(data.text(coverKey)), userName: data.text(nameKey))
    }

    private static func mediaQuery(_ antiCode: String, stream: String, uid: UInt64, quality: String, premium: Bool = false) throws -> [URLQueryItem] {
        var components = URLComponents()
        components.percentEncodedQuery = antiCode.replacingOccurrences(of: "&amp;", with: "&")
            .addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed.union(CharacterSet(charactersIn: "%"))) ?? ""
        var query = (components.queryItems ?? []).reduce(into: [String: String]()) { result, item in
            result[item.name] = item.value
        }

        if let fm = query["fm"], let time = query["wsTime"], let data = Data(base64Encoded: fm.removingPercentEncoding ?? fm),
           let prefix = String(data: data, encoding: .utf8)?.split(separator: "_").first {
            let ctype = query["ctype"] ?? "huya_pc_exe"
            let type = query["t"] ?? "0"
            let now = UInt64(Date().timeIntervalSince1970 * 1000)
            let sequence = uid + now
            let rotated = (uid & ~0xffffffff) | UInt64(UInt32(truncatingIfNeeded: uid) << 8 | UInt32(truncatingIfNeeded: uid) >> 24)
            let account = type == "103" ? uid : rotated
            let intermediate = md5("\(sequence)|\(ctype)|\(type)")
            query["wsSecret"] = md5("\(prefix)_\(account)_\(stream)_\(intermediate)_\(time)")
            query["seqid"] = String(sequence)
            query["ver"] = "1"
            if type == "103" {
                query["uid"] = String(uid)
                query["uuid"] = String(UInt32.random(in: 1...UInt32.max))
            } else {
                query["u"] = String(account)
            }
        }
        query["codec"] = premium ? "265" : "264"
        if let rate = Int(quality), rate > 0 { query["ratio"] = quality }
        return query.sorted { $0.key < $1.key }.map { URLQueryItem(name: $0.key, value: $0.value) }
    }

    private static func md5(_ value: String) -> String {
        Insecure.MD5.hash(data: Data(value.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
