import Foundation

/// The local favorite identifies an anchor. Room IDs identify individual broadcasts.
enum XiaohongshuFavorite {
    static func hostID(_ value: String) -> String? {
        let id = value.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard id.utf8.count == 24, id.utf8.allSatisfy({ (48...57).contains($0) || (97...102).contains($0) }) else { return nil }
        return id
    }

    static func validRoomID(_ id: String) -> Bool {
        (8...32).contains(id.utf8.count) && id.utf8.allSatisfy { (48...57).contains($0) }
    }

    static func resolve(_ saved: RoomDescriptor, room: (String) async throws -> RoomDescriptor,
                        profile: (String) async throws -> Data) async throws -> RoomDescriptor {
        guard saved.provider == "xiaohongshu", validRoomID(saved.roomId) else { throw LiveProviderError.invalidRoom }
        var unknown = saved
        unknown.isLive = nil
        let old: RoomDescriptor
        do {
            old = try await room(saved.roomId)
        } catch LiveProviderError.invalidResponse where saved.xiaohongshuHostId != nil {
            // An expired page may have lost its room data. A stored anchor can still be verified.
            old = unknown
        }
        try Task.checkCancellation()
        guard old.key == saved.key else { return unknown }
        if let expected = saved.xiaohongshuHostId, let actual = old.xiaohongshuHostId, actual != expected { return unknown }
        if old.isLive == true {
            guard saved.xiaohongshuHostId == nil || saved.xiaohongshuHostId == old.xiaohongshuHostId else { return unknown }
            return old
        }
        guard let host = (saved.xiaohongshuHostId ?? old.xiaohongshuHostId).flatMap(hostID) else { return unknown }
        let bytes = try await profile(host)
        try Task.checkCancellation()
        let root = try JSONObject.decode(bytes)
        guard root.bool("success") != false, (root.integer("code") ?? 0) == 0 else { return unknown }
        let data = root["data"]
        let basic = data["basic_info"].fields.isEmpty ? data["basicInfo"] : data["basic_info"]
        for source in [basic, data] {
            for key in ["user_id", "userId", "target_user_id", "targetUserId"] where !source.text(key).isEmpty {
                guard hostID(source.text(key)) == host else { return unknown }
            }
        }
        let live = basic["live"]
        switch live.integer("live_status") ?? live.integer("liveStatus") {
        case 0, 1, 3:
            var offline = saved
            offline.isLive = false
            offline.xiaohongshuHostId = host
            return offline
        case 2:
            let target = live.text("room_id").isEmpty ? live.text("roomId") : live.text("room_id")
            guard validRoomID(target) else { return unknown }
            let current = try await room(target)
            try Task.checkCancellation()
            guard current.provider == saved.provider, current.roomId == target,
                  current.isLive == true, current.xiaohongshuHostId == host else { return unknown }
            return current
        default:
            return unknown
        }
    }
}
