import XCTest
@testable import SimpleLiveTVOS

final class SyncRemoteTests: XCTestCase {
    func testBatchKeysIsolateConcurrentTransfersAndPreserveLegacy() throws {
        let legacy = try SyncChunk.transferKey(sender: "sender", category: .follows, fields: [:])
        let first = try SyncChunk.transferKey(sender: "sender", category: .follows, fields: ["batchId": "first"])
        let second = try SyncChunk.transferKey(sender: "sender", category: .follows, fields: ["batchId": "second"])
        XCTAssertNotEqual(first, second)
        XCTAssertNotEqual(first, legacy)
        XCTAssertThrowsError(try SyncChunk.transferKey(sender: "sender", category: .follows, fields: ["batchId": ""]))
        var chunks = SyncChunks()
        let start = try SyncChunk(fields: ["chunkIndex": 1, "chunkTotal": 2, "itemStart": 0, "itemEnd": 1, "itemTotal": 2])
        let end = try SyncChunk(fields: ["chunkIndex": 2, "chunkTotal": 2, "itemStart": 1, "itemEnd": 2, "itemTotal": 2])
        _ = try chunks.receive(start, data: Data("[1]".utf8), overwrite: true, key: first)
        _ = try chunks.receive(start, data: Data("[2]".utf8), overwrite: false, key: second)
        guard case let .complete(rows, overwrite) = try chunks.receive(end, data: Data("[3]".utf8), overwrite: false, key: first) else { return XCTFail() }
        XCTAssertEqual(rows as? [Int], [1, 3])
        XCTAssertTrue(overwrite)
        guard case let .complete(other, _) = try chunks.receive(end, data: Data("[4]".utf8), overwrite: false, key: second) else { return XCTFail() }
        XCTAssertEqual(other as? [Int], [2, 4])
    }

    func testWebSocketEnvelopeAndProxyConfiguration() throws {
        let room = try RemoteSyncFrame(#"{"type":"roomCreated","requestId":"1","roomId":"ABC123"}"#)
        guard case .room("ABC123") = room else { return XCTFail("Expected room code") }
        let received = try RemoteSyncFrame(#"{"type":"historyReceived","payload":{"overlay":true,"content":"[]","chunkIndex":1}}"#)
        guard case let .content(category, fields, _) = received else { return XCTFail("Expected history data") }
        XCTAssertEqual(category, .histories)
        XCTAssertEqual(fields["content"] as? String, "[]")
        XCTAssertThrowsError(try RemoteSyncSettings(server: "https://server", proxy: "direct"))
        XCTAssertThrowsError(try RemoteSyncSettings(server: "wss://server/sync", proxy: "host:0"))
        XCTAssertNoThrow(try RemoteSyncSettings(server: "wss://server/sync", proxy: "http://host:51888"))
    }
}
