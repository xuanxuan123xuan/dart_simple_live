import Foundation
import SimpleLiveTVOSCore
import XCTest
@testable import SimpleLiveTVOS

final class XiaohongshuFavoriteTests: XCTestCase {
    private let host = "0123456789abcdef01234567"
    private let other = "abcdefabcdefabcdefabcdef"

    private final class ExpiredBroadcast: URLProtocol, @unchecked Sendable {
        override class func canInit(with request: URLRequest) -> Bool { true }
        override class func canonicalRequest(for request: URLRequest) -> URLRequest { request }
        override func stopLoading() {}
        override func startLoading() {
            guard let url = request.url else { return }
            let status: Int
            let body: String
            switch url.path {
            case "/livestream/11111111": (status, body) = (404, "")
            case "/livestream/11111112": (status, body) = (410, "")
            case "/api/sns/web/v1/user/hover_card":
                status = 200
                body = #"{"data":{"basic_info":{"user_id":"0123456789abcdef01234567","live":{"live_status":2,"room_id":"22222222"}}}}"#
            case "/livestream/22222222":
                status = 200
                body = #"window.__INITIAL_STATE__={"roomData":{"roomInfo":{"roomId":"22222222","hostId":"0123456789abcdef01234567","status":2},"liveStatus":"success"}}"#
            default: (status, body) = (503, "")
            }
            let response = HTTPURLResponse(url: url, statusCode: status, httpVersion: nil, headerFields: nil)!
            client?.urlProtocol(self, didReceive: response, cacheStoragePolicy: .notAllowed)
            client?.urlProtocol(self, didLoad: Data(body.utf8))
            client?.urlProtocolDidFinishLoading(self)
        }
    }

    func testExpiredHTTPPageCanMoveOnlyWithSavedAnchor() async throws {
        let config = URLSessionConfiguration.ephemeral
        config.protocolClasses = [ExpiredBroadcast.self]
        let service = XiaohongshuService(configuration: config)
        for id in ["11111111", "11111112"] {
            let result = try await service.resolveFavorite(room(id, host: host, live: false))
            XCTAssertEqual(result.roomId, "22222222")
            XCTAssertEqual(result.xiaohongshuHostId, host)
            XCTAssertEqual(result.isLive, true)
        }
        do {
            _ = try await service.resolveFavorite(room("11111111", host: nil, live: false))
            XCTFail("Missing host must not infer a new broadcast")
        } catch LiveProviderError.invalidResponse {}
        do {
            _ = try await service.resolveFavorite(room("11111113", host: host, live: false))
            XCTFail("Transport errors must not be treated as expired pages")
        } catch LiveProviderError.serviceUnavailable {}
    }

    private func room(_ id: String, host: String?, live: Bool?) -> RoomDescriptor {
        RoomDescriptor(provider: "xiaohongshu", roomId: id, title: "测试", cover: "", userName: "甲",
                       isLive: live, xiaohongshuHostId: host)
    }

    private func profile(_ user: String, status: Int = 2) throws -> Data {
        let live: [String: Any] = ["live_status": status, "room_id": "22222222"]
        let info: [String: Any] = ["user_id": user, "live": live]
        let response: [String: Any] = ["success": true, "data": ["basic_info": info]]
        return try JSONSerialization.data(withJSONObject: response)
    }

    func testOnlyMatchingLiveBroadcastReplacesExpiredRoom() async throws {
        let saved = room("11111111", host: host, live: true)
        let current = room("22222222", host: host, live: true)
        let result = try await XiaohongshuFavorite.resolve(saved, room: { id in
            if id == saved.roomId { throw LiveProviderError.invalidResponse }
            return current
        }, profile: { try self.profile($0) })
        XCTAssertEqual(result, current)
        for candidate in [room("22222222", host: other, live: true), room("22222222", host: nil, live: true),
                          room("22222222", host: host, live: false), room("33333333", host: host, live: true)] {
            let resolved = try await XiaohongshuFavorite.resolve(saved, room: { id in
                id == saved.roomId ? self.room(id, host: self.host, live: false) : candidate
            }, profile: { try self.profile($0) })
            XCTAssertEqual(resolved.key, saved.key)
            XCTAssertNil(resolved.isLive)
        }
    }

    func testConflictUnknownOfflineAndNetworkFailure() async throws {
        let saved = room("11111111", host: host, live: true)
        let ended = room("11111111", host: host, live: false)
        let mismatch = try await XiaohongshuFavorite.resolve(saved, room: { _ in ended },
                                                            profile: { _ in try self.profile(self.other) })
        XCTAssertNil(mismatch.isLive)
        let offline = try await XiaohongshuFavorite.resolve(saved, room: { _ in ended },
                                                           profile: { try self.profile($0, status: 0) })
        XCTAssertEqual(offline.isLive, false)
        do {
            _ = try await XiaohongshuFavorite.resolve(saved, room: { _ in ended },
                                                      profile: { _ in throw LiveProviderError.serviceUnavailable })
            XCTFail("A timeout is not confirmation of an offline channel")
        } catch LiveProviderError.serviceUnavailable {}
        XCTAssertThrowsError(try XiaohongshuService.descriptor(id: saved.roomId, room: JSONObject(["status": 2]),
                                                               host: JSONObject(["userId": host]), data: JSONObject(["liveStatus": "end"])))
        XCTAssertThrowsError(try XiaohongshuService.descriptor(id: saved.roomId, room: JSONObject(["hostId": other]),
                                                               host: JSONObject(["userId": host]), data: JSONObject()))
    }

    @MainActor
    func testReusedRoomNumberCannotUnfollowOrReplaceAnotherHost() throws {
        let suite = "XiaohongshuFavorite.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let saved = room("11111111", host: host, live: false)
        let conflicting = room(saved.roomId, host: other, live: true)
        library.toggleFavorite(saved)
        XCTAssertTrue(library.hasFavoriteHostConflict(conflicting))
        XCTAssertFalse(library.isFavorite(conflicting))
        library.toggleFavorite(conflicting)
        XCTAssertEqual(library.favorites, [saved])
        XCTAssertTrue(library.isFavorite(room("22222222", host: host, live: true)))
        library.toggleFavorite(saved)
        XCTAssertTrue(library.favorites.isEmpty)
    }

    @MainActor
    func testFavoriteMigrationPreservesMetadataAndSyncIdentity() async throws {
        let suite = "XiaohongshuFavorite.\(UUID())"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let library = LibraryStore(defaults: defaults)
        let saved = room("11111111", host: host, live: true)
        let current = room("22222222", host: host, live: true)
        library.toggleFavorite(saved)
        library.setPriority(true, room: saved)
        library.setTags("测试", adding: true, ids: [saved.key])
        library.updateXiaohongshuFavorite(saved, with: room("22222222", host: other, live: true))
        XCTAssertEqual(library.favorites, [saved])
        library.updateXiaohongshuFavorite(saved, with: current)
        XCTAssertEqual(library.favorites, [current])
        XCTAssertEqual(library.favoriteEntries.first?.tags, ["测试"])
        XCTAssertEqual(library.favoriteEntries.first?.isPriority, true)
        let statuses = FavoriteStatusStore()
        statuses.keepOnly([saved])
        await statuses.refresh([saved]) { _ in current }
        statuses.keepOnly([current])
        XCTAssertEqual(statuses.presence(for: current), .live)
        let selection = SyncSelection(categories: [.follows])
        let bytes = try SyncArchive.encode(library.syncBackup(selection: selection))
        let restored = try SyncArchive.decode(bytes, selection: selection).prepare(selection)
        XCTAssertEqual(restored.favorites?.first?.room.xiaohongshuHostId, host)
        library.toggleFavorite(current)
        library.updateXiaohongshuFavorite(saved, with: current)
        XCTAssertTrue(library.favorites.isEmpty)
    }

    func testGroupedPlaybackURLsRejectUnsupportedMedia() throws {
        let values = try XiaohongshuService.parseVariants([
            ["name": "HD", "master_url": "https://example.org/a.m3u8", "flvUrl": "https://example.org/a.flv"],
            ["name": "HD", "hlsUrl": "https://example.org/a.m3u8"],
            ["name": "SD", "hls": "https://example.org/b.m3u8"],
            ["name": "bad", "master_url": "https://example.org/poster.jpg"],
        ])
        XCTAssertEqual(values.map(\.quality.id), ["HD", "SD"])
        XCTAssertEqual(values.first?.urls.map { $0.1 }, [.hls, .flv])
    }

    func testBothSearchModesReportUnsupportedBeforeUsingRelay() async throws {
        let service = XiaohongshuService()
        for mode in SearchMode.allCases {
            do {
                _ = try await service.rooms(in: .search("测试", mode), page: 1)
                XCTFail("No verified search provider")
            } catch let LiveProviderError.remote(message) {
                XCTAssertTrue(message.contains(mode.title))
                XCTAssertTrue(message.contains("分享链接"))
            }
        }
    }
}
