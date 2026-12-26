import Foundation
import SimpleLiveTVOSCore

actor XiaohongshuService: LiveProviderService, DanmakuService {
    private static let web = "https://www.xiaohongshu.com"
    private static let live = "https://live-room.xiaohongshu.com"
    private static let roomHosts: Set<String> = ["www.xiaohongshu.com", "xiaohongshu.com"]
    private static let shortLinkHosts: Set<String> = ["xhslink.com", "www.xhslink.com"]
    private static let headers = [
        "Referer": web + "/",
        "User-Agent": "Mozilla/5.0 (iPhone; CPU iPhone OS 17_0 like Mac OS X) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/17.0 Mobile/15E148 Safari/604.1",
    ]
    private let http: ProviderHTTP
    private let accounts: AccountRequestCredentials
    private let phone: XiaohongshuPhoneDiscovery?
    private var categorySessions: [String: UUID] = [:]

    init(accounts: AccountRequestCredentials = AccountRequestCredentials(),
         phone: XiaohongshuPhoneDiscovery? = nil, configuration: URLSessionConfiguration = .ephemeral) {
        http = ProviderHTTP(redirectHosts: Self.roomHosts.union(Self.shortLinkHosts), configuration: configuration)
        self.accounts = accounts
        self.phone = phone
    }

    private var accountHeaders: [String: String] {
        var headers = Self.headers
        headers["Cookie"] = accounts.credential(for: .xiaohongshu)?.cookie
        return headers
    }

    func categories() async throws -> [CategoryDescriptor] {
        guard let phone else { throw XiaohongshuPhoneError.disconnected }
        return try await phone.categories()
    }

    func rooms(in listing: RoomListing, page: Int) async throws -> RoomPage {
        let category = try categoryID(for: listing)
        guard let phone else { throw XiaohongshuPhoneError.disconnected }
        if page == 1 { categorySessions[category] = UUID() }
        guard let session = categorySessions[category] else { throw XiaohongshuPhoneError.expiredList }
        return try await phone.rooms(category: category, page: page, browseSession: session)
    }

    func rooms(in listing: RoomListing, page: Int, browseSession: UUID) async throws -> RoomPage {
        let category = try categoryID(for: listing)
        guard let phone else { throw XiaohongshuPhoneError.disconnected }
        return try await phone.rooms(category: category, page: page, browseSession: browseSession)
    }

    private func categoryID(for listing: RoomListing) throws -> String {
        switch listing {
        case .recommended: "0"
        case let .category(category): category.categoryId
        case let .search(_, mode): throw LiveProviderError.remote("小红书暂不支持搜索\(mode.title)，请使用直播分享链接进房")
        }
    }

    func resolveRoom(_ input: String) async throws -> RoomDescriptor {
        let value = input.trimmingCharacters(in: .whitespacesAndNewlines)
        let id: String
        if let link = URL(string: value), let host = link.host {
            let url: URL
            if Self.shortLinkHosts.contains(host), link.scheme == "https", link.port == nil || link.port == 443 {
                let (_, response) = try await http.response(link.absoluteString, headers: Self.headers)
                guard let redirected = response.url else { throw LiveProviderError.invalidRoom }
                url = redirected
            } else {
                url = link
            }
            let path = url.pathComponents.dropFirst()
            guard path.count == 2, path.first == "livestream" else { throw LiveProviderError.invalidRoom }
            id = try normalizedRoomID(url.absoluteString, hosts: Self.roomHosts)
        } else {
            id = try normalizedRoomID(value, hosts: [])
        }
        let (room, host, data) = try await detail(id)
        return try Self.descriptor(id: id, room: room, host: host, data: data)
    }

    static func descriptor(id: String, room: JSONObject, host: JSONObject, data: JSONObject) throws -> RoomDescriptor {
        for key in ["roomIdStr", "roomId", "room_id"] where !room.text(key).isEmpty {
            guard room.text(key) == id else { throw LiveProviderError.invalidRoom }
        }
        let status = room.integer("status") ?? data.integer("status")
        let text = [data.text("liveStatus"), room.text("liveStatus")].first { !$0.isEmpty }?.lowercased()
        let isLive: Bool?
        switch status {
        case 2 where text == nil || text == "success": isLive = true
        case 2: throw LiveProviderError.remote("暂无法确认主播当前场次")
        case 0, 1, 3:
            guard text != "success" else { throw LiveProviderError.remote("暂无法确认主播当前场次") }
            isLive = false
        default: isLive = nil
        }
        let keys = ["user_id", "userId", "host_id", "hostId"]
        let deepLink = URLComponents(string: room.text("deeplink"))?.queryItems
        let embedded = deepLink?.filter { ["host_id", "hostId"].contains($0.name) }.compactMap(\.value) ?? []
        let candidates = (keys + ["id"]).map(host.text) + keys.map(room.text) + embedded
        let ids = Set(candidates.compactMap(XiaohongshuFavorite.hostID))
        guard ids.count <= 1 else { throw LiveProviderError.invalidRoom }
        return RoomDescriptor(provider: "xiaohongshu", roomId: id,
                              title: [room.text("roomTitle"), room.text("title")].first { !$0.isEmpty } ?? id,
                              cover: normalizedImage([room.text("cover"), room.text("roomCover"), host.text("cover")].first { !$0.isEmpty } ?? ""),
                              userName: [host.text("nickname"), host.text("nickName"), host.text("name")].first { !$0.isEmpty } ?? "",
                              isLive: isLive, xiaohongshuHostId: ids.first)
    }

    func resolveFavorite(_ saved: RoomDescriptor) async throws -> RoomDescriptor {
        let headers = accountHeaders
        return try await XiaohongshuFavorite.resolve(saved, room: { try await self.resolveRoom($0) }) { host in
            let (data, _) = try await self.http.response("https://edith.xiaohongshu.com/api/sns/web/v1/user/hover_card",
                query: ["target_user_id": host, "image_formats": "jpg,webp", "xsec_source": "pc_hovercard", "xsec_token": ""],
                headers: headers)
            return data
        }
    }

    func qualities(roomId: String) async throws -> [LiveQuality] {
        try await playbackOptions(roomId).variants.map(\.quality)
    }

    func playback(roomId: String, quality: LiveQuality) async throws -> [PlaybackResource] {
        try await playback(roomId: roomId, quality: quality, expectedHost: nil)
    }

    func playback(roomId: String, quality: LiveQuality, expectedHost: String?) async throws -> [PlaybackResource] {
        let values = try await playbackOptions(roomId, expectedHost: expectedHost).variants
        guard let selection = values.first(where: { $0.quality.id == quality.id }) else { throw LiveProviderError.noPlayback }
        var headers = Self.headers
        headers["Referer"] = Self.web + "/livestream/" + roomId
        return selection.resources(headers: headers)
    }

    private func detail(_ id: String) async throws -> (room: JSONObject, host: JSONObject, data: JSONObject) {
        guard XiaohongshuFavorite.validRoomID(id) else { throw LiveProviderError.invalidRoom }
        var headers = accountHeaders
        headers["xy-common-params"] = "platform=iOS"
        let (bytes, response) = try await http.response(Self.web + "/livestream/" + id, headers: headers, acceptedStatusCodes: [404, 410])
        if [404, 410].contains(response.statusCode) { throw LiveProviderError.invalidResponse }
        let state = try EmbeddedPageData.initialState(in: String(decoding: bytes, as: UTF8.self))
        let requested = state["liveStream"]["roomData"]
        var data = requested.fields.isEmpty ? state["roomData"] : requested
        if data.fields.isEmpty { data = state["liveStream"] }
        if data.fields["liveStatus"] == nil, let status = state["liveStream"].fields["liveStatus"] {
            data = JSONObject(data.fields.merging(["liveStatus": status]) { old, _ in old })
        }
        let room = data["roomInfo"]
        guard !room.fields.isEmpty else { throw LiveProviderError.invalidResponse }
        return (room, data["hostInfo"].fields.isEmpty ? room["hostInfo"] : data["hostInfo"], data)
    }

    func playbackOptions(_ id: String, expectedHost: String? = nil) async throws -> (room: RoomDescriptor, variants: [MediaVariant]) {
        let (room, host, data) = try await detail(id)
        let descriptor = try Self.descriptor(id: id, room: room, host: host, data: data)
        if let expectedHost, descriptor.xiaohongshuHostId != expectedHost {
            throw LiveProviderError.remote("暂无法确认当前直播间的主播身份")
        }
        if descriptor.isLive == false { throw LiveProviderError.offline }
        if expectedHost != nil, descriptor.isLive != true { throw LiveProviderError.remote("暂无法确认主播当前场次") }
        let raw = data.fields["pullConfig"] ?? room.fields["pullConfig"]
        return (descriptor, try Self.parseVariants(raw))
    }

    static func parseVariants(_ raw: Any?) throws -> [MediaVariant] {
        var byQuality: [String: [(URL, StreamProtocol)]] = [:]
        var order: [String] = []
        var seen = Set<URL>()
        func collect(_ value: Any?, name: String, depth: Int = 0) {
            guard depth < 12 else { return }
            if let string = value as? String, let nested = try? JSONSerialization.jsonObject(with: Data(string.utf8)) {
                collect(nested, name: name, depth: depth + 1)
            } else if let values = value as? [Any] {
                values.forEach { collect($0, name: name, depth: depth + 1) }
            } else if let raw = value as? [String: Any] {
                let node = JSONObject(raw)
                let nextName = ["quality_type_name", "quality_type", "quality", "qualityName", "name"].lazy
                    .map { node.text($0) }.first { !$0.isEmpty } ?? name
                for (key, hint) in [("master_url", StreamProtocol.hls), ("hlsUrl", .hls), ("hls", .hls), ("flvUrl", .flv), ("flv", .flv)] {
                    if let url = MediaVariant.url(node.text(key), hint: hint),
                       url.0.pathExtension.isEmpty || ["flv", "m3u8"].contains(url.0.pathExtension.lowercased()),
                       seen.insert(url.0).inserted {
                        if byQuality[nextName] == nil { order.append(nextName) }
                        byQuality[nextName, default: []].append(url)
                    }
                }
                if let url = MediaVariant.url(node.text("url")), seen.insert(url.0).inserted {
                    if byQuality[nextName] == nil { order.append(nextName) }
                    byQuality[nextName, default: []].append(url)
                }
                for key in raw.keys.sorted() where !(raw[key] is String) {
                    collect(raw[key], name: nextName, depth: depth + 1)
                }
            }
        }
        collect(raw, name: "默认")
        guard !order.isEmpty else { throw LiveProviderError.noPlayback }
        return order.map { MediaVariant(quality: LiveQuality(id: $0, name: $0), urls: byQuality[$0] ?? []) }
    }

    nonisolated func danmaku(roomId: String) -> AsyncThrowingStream<DanmakuEvent, Error> {
        danmaku(roomId: roomId, report: { _ in })
    }

    nonisolated func danmaku(roomId: String, report: @escaping @MainActor @Sendable (XiaohongshuInteraction.Stats) -> Void)
        -> AsyncThrowingStream<DanmakuEvent, Error> {
        AsyncThrowingStream(bufferingPolicy: .bufferingNewest(128)) { continuation in
            let task = Task {
                do {
                    var interaction = XiaohongshuInteraction(roomID: roomId)
                    while !Task.isCancelled {
                        let batch = try await interaction.next { cursor in
                            try await self.comments(roomId, cursor: cursor)
                        }
                        try Task.checkCancellation()
                        await report(batch.stats)
                        for event in batch.events {
                            try Task.checkCancellation()
                            continuation.yield(event)
                        }
                        try await Task.sleep(for: batch.delay)
                    }
                    continuation.finish()
                } catch {
                    continuation.finish(throwing: Task.isCancelled ? nil : error)
                }
            }
            continuation.onTermination = { _ in task.cancel() }
        }
    }

    private var retryAfter = [String: Date]()

    func comments(_ id: String, cursor: Int) async throws -> Data {
        let now = Date()
        retryAfter = retryAfter.filter { $0.value > now }
        if retryAfter[id] != nil { throw LiveProviderError.rateLimited }
        let (data, response) = try await http.response(Self.live + "/api/sns/red/live/h5/v1/interaction/get_simple_interaction", query: [
            "roomId": id, "startTimestamp": String(cursor), "size": "10", "needPraise": "true", "needViewer": "true",
        ], headers: accountHeaders, acceptedStatusCodes: [403, 404, 406, 412, 429])
        try Task.checkCancellation()
        if [403, 406].contains(response.statusCode) {
            throw LiveProviderError.remote("评论访问受限，请检查小红书网页会话")
        }
        if response.statusCode == 404 { throw LiveProviderError.remote("当前直播间评论不可用") }
        if [412, 429].contains(response.statusCode) {
            let header = response.value(forHTTPHeaderField: "Retry-After")
            retryAfter[id] = XiaohongshuInteraction.resumeDate(header, now: Date())
            throw LiveProviderError.rateLimited
        }
        return data
    }
}
