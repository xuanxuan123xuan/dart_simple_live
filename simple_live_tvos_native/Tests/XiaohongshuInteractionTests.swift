import Foundation
import SimpleLiveTVOSCore
import XCTest
@testable import SimpleLiveTVOS

final class XiaohongshuInteractionTests: XCTestCase {
    func testRedmojiPreservesUnknownTextAndRepeatedImages() throws {
        var receiver = XiaohongshuInteraction(roomID: "12345678")
        let message = "😀[笑哭R][天幕R][笑哭][笑哭R]"
        let batch = try receiver.consume(JSONObject(["data": ["comments": [["desc": message]]]]))
        let event = try XCTUnwrap(batch.events.first)
        let laugh = try XCTUnwrap(URL(string: "https://picasso-static.xiaohongshu.com/fe-platform/ca75b2fc85b0a3e171fe5df1cbf90efdcd3ba571.png"))
        let tent = try XCTUnwrap(URL(string: "https://fe-video-qc.xhscdn.com/fe-platform/7642341e830f97c45f3261b9adee8b5a7336499d.png"))
        XCTAssertEqual(event.message, message)
        XCTAssertEqual(event.spans, [.text("😀"), .image(url: laugh, fallbackText: "[笑哭R]"),
                                     .image(url: tent, fallbackText: "[天幕R]"), .text("[笑哭]"),
                                     .image(url: laugh, fallbackText: "[笑哭R]")])
        XCTAssertFalse(DanmakuStickerURL.permits(URL(string: "https://picasso-static.xiaohongshu.com/other/a.png")!))
    }

    func testRoomIsolationIDFallbackCursorAndAudience() throws {
        var first = XiaohongshuInteraction(roomID: "12345678")
        var second = XiaohongshuInteraction(roomID: "22345678")
        let page: [[String: Any]] = [
            ["id": "1", "desc": "一"],
            ["commentId": "1", "desc": "二"],
            ["createTime": 7, "desc": "三", "profile": ["nickname": "甲"]],
            ["createTime": 8, "desc": "三", "profile": ["nickname": "甲"]],
            ["desc": "四"],
        ]
        let root = JSONObject(["data": ["comments": page, "endTimestamp": 15, "nextRequestInterval": 70000]])
        let batch = try first.consume(root)
        XCTAssertEqual(batch.stats.received, 5)
        XCTAssertEqual(batch.stats.emitted, 4)
        XCTAssertEqual(batch.delay, .seconds(70))
        XCTAssertEqual(batch.events.map(\.userName), ["小红书用户", "甲", "甲", "小红书用户"])
        XCTAssertEqual(try second.consume(root).events.first?.room.roomId, "22345678")
        let repeatBatch = try first.consume(JSONObject(["data": ["comments": page, "endTimestamp": 10, "viewerCount": 0]]))
        XCTAssertTrue(repeatBatch.events.isEmpty)
        XCTAssertEqual(repeatBatch.stats.audience, "0")
        XCTAssertEqual(repeatBatch.delay, .seconds(5))
        XCTAssertEqual(first.cursor, 15)
        XCTAssertEqual(try first.consume(JSONObject(["data": ["displayViewerCount": "1万+"]])).stats.audience, "1万+")
        XCTAssertThrowsError(try first.consume(JSONObject(["data": ["comments": "bad"]])))
        XCTAssertThrowsError(try first.consume(JSONObject(["data": ["comments": [["desc": 4]]]])))
        XCTAssertThrowsError(try first.consume(JSONObject(["data": ["endTimestamp": -1]])))
        XCTAssertThrowsError(try first.consume(JSONObject(["data": [:] as [String: Any]])))
        XCTAssertThrowsError(try first.consume(JSONObject(["success": false, "data": ["comments": []]])))
    }

    func testRetryBudgetResetsAndExcludesPermanentFailures() async throws {
        var receiver = XiaohongshuInteraction(roomID: "12345678")
        var cursors: [Int] = []
        _ = try await receiver.next(retryDelay: .zero) { cursor in
            cursors.append(cursor)
            guard cursors.count == 3 else { throw LiveProviderError.serviceUnavailable }
            return Data(#"{"data":{"endTimestamp":24,"comments":[]}}"#.utf8)
        }
        do {
            _ = try await receiver.next(retryDelay: .zero) { cursor in
                cursors.append(cursor)
                throw LiveProviderError.serviceUnavailable
            }
            XCTFail("Should stop after three attempts")
        } catch LiveProviderError.serviceUnavailable {}
        XCTAssertEqual(cursors, [0, 0, 0, 24, 24, 24])
        for failure in [LiveProviderError.authenticationRequired, .rateLimited, .invalidResponse] {
            var calls = 0
            do {
                _ = try await receiver.next(retryDelay: .zero) { _ in
                    calls += 1
                    throw failure
                }
                XCTFail("Should stop immediately")
            } catch {
                XCTAssertEqual(calls, 1)
                XCTAssertEqual(error.localizedDescription, failure.localizedDescription)
            }
        }
        let start = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(XiaohongshuInteraction.resumeDate("77", now: start), start.addingTimeInterval(77))
        XCTAssertEqual(XiaohongshuInteraction.resumeDate("Thu, 01 Jan 1970 00:03:00 GMT", now: start), start.addingTimeInterval(180))
    }

    func testCancelledRequestDiscardsLateResult() async throws {
        var receiver = XiaohongshuInteraction(roomID: "12345678")
        let task = Task {
            try await receiver.next { _ in
                withUnsafeCurrentTask { $0?.cancel() }
                return Data(#"{"data":{"endTimestamp":24,"comments":[{"desc":"迟到"}]}}"#.utf8)
            }
        }
        do {
            _ = try await task.value
            XCTFail("A cancelled request emitted an event")
        } catch is CancellationError {}
    }

    @MainActor
    func testManualReconnectDoesNotRefreshPlayback() async throws {
        let room = RoomDescriptor(provider: "xiaohongshu", roomId: "12345678", title: "", cover: "", userName: "")
        let session = RoomPlaybackSession(room: room)
        let before = session.request(active: true)
        await session.runDanmaku(enabled: true) { throw LiveProviderError.authenticationRequired }
        XCTAssertTrue(session.danmakuError?.contains("登录") == true)
        session.reconnectDanmaku()
        XCTAssertNil(session.danmakuError)
        XCTAssertEqual(session.danmakuRefresh, 1)
        XCTAssertEqual(session.request(active: true), before)
        session.selectQuality(LiveQuality(id: "HD", name: "高清"))
        XCTAssertEqual(session.danmakuRefresh, 1)
    }
}
