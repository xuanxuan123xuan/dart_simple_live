import Foundation
import Combine

struct FavoriteTagState: Codable, Equatable {
    var adds: [String: Set<String>] = [:]
    var removed: [String: Set<String>] = [:]

    var active: [String] {
        adds.keys.filter { !(adds[$0, default: []].subtracting(removed[$0, default: []])).isEmpty }.sorted()
    }
    mutating func add(_ name: String) {
        guard !active.contains(name) else { return }
        adds[name, default: []].insert(UUID().uuidString.lowercased())
    }
    mutating func remove(_ name: String) {
        removed[name, default: []].formUnion(adds[name, default: []])
        removed[name, default: []].insert("legacy")
    }
    mutating func merge(_ other: Self) {
        for (name, tokens) in other.adds { adds[name, default: []].formUnion(tokens) }
        for (name, tokens) in other.removed { removed[name, default: []].formUnion(tokens) }
    }
    static func legacy(_ names: [String]) -> Self {
        var state = Self()
        for name in names where !name.isEmpty && name != "全部" { state.adds[name, default: []].insert("legacy") }
        return state
    }
}

struct FavoriteEntry: Codable, Equatable, Identifiable {
    var room: RoomDescriptor
    var isPriority = false
    var tagState: FavoriteTagState? = nil
    var addedAt: Date? = nil
    var pinOrder: Int? = nil
    var pinOverride: Bool? = nil
    var tags: [String] { tagState?.active ?? [] }
    var id: String { room.key }
    var displayName: String { room.userName.isEmpty ? room.title : room.userName }
}

struct HistoryEntry: Codable, Equatable, Identifiable {
    let room: RoomDescriptor
    // v1 kept order but recorded no time; leave that timestamp unknown.
    let watchedAt: Date?
    var id: String { room.key }
}

@MainActor
final class LibraryStore: ObservableObject {
    @Published private(set) var favoriteEntries: [FavoriteEntry]
    @Published private(set) var historyEntries: [HistoryEntry]
    @Published private(set) var rotationRooms: [RoomDescriptor]
    @Published private(set) var blockedWords: [String]

    var favorites: [RoomDescriptor] { favoriteEntries.map(\.room) }
    var recent: [RoomDescriptor] { historyEntries.map(\.room) }

    private let defaults: UserDefaults
    private static let blockedWordsKey = "simple_live_tvos.danmaku.blockedWords.v1"
    private static let rotationKey = "simple_live_tvos.rotation.rooms.v1"
    private static let favoritesKey = "simple_live_tvos.favorites.v2"
    private static let recentKey = "simple_live_tvos.recent.v2"
    private static let legacyFavoritesKey = "simple_live_tvos.favorites.v1"
    private static let legacyRecentKey = "simple_live_tvos.recent.v1"

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        blockedWords = Self.cleanedWords(defaults.stringArray(forKey: Self.blockedWordsKey) ?? [])
        rotationRooms = Self.unique(Self.load(Self.rotationKey, from: defaults) ?? [])
        let savedFavorites: [FavoriteEntry]? = Self.load(Self.favoritesKey, from: defaults)
        let savedHistory: [HistoryEntry]? = Self.load(Self.recentKey, from: defaults)
        let legacyFavorites: [RoomDescriptor] = savedFavorites == nil ? Self.load(Self.legacyFavoritesKey, from: defaults) ?? [] : []
        let legacyHistory: [RoomDescriptor] = savedHistory == nil ? Self.load(Self.legacyRecentKey, from: defaults) ?? [] : []
        favoriteEntries = Self.unique(savedFavorites ?? legacyFavorites.map { FavoriteEntry(room: $0) })
        historyEntries = Self.unique(savedHistory ?? legacyHistory.map { HistoryEntry(room: $0, watchedAt: nil) })
        if savedFavorites == nil && !legacyFavorites.isEmpty { saveFavorites() }
        if savedHistory == nil && !legacyHistory.isEmpty { saveHistory() }
    }

    func isFavorite(_ room: RoomDescriptor) -> Bool {
        favoriteIndex(room) != nil
    }

    func hasFavoriteHostConflict(_ room: RoomDescriptor) -> Bool {
        guard room.provider == "xiaohongshu", let host = room.xiaohongshuHostId else { return false }
        return favoriteEntries.contains {
            $0.id == room.key && $0.room.xiaohongshuHostId != nil && $0.room.xiaohongshuHostId != host
        }
    }

    private func favoriteIndex(_ room: RoomDescriptor) -> Int? {
        favoriteEntries.firstIndex { item in
            if room.provider == "xiaohongshu", item.room.provider == room.provider,
               let host = room.xiaohongshuHostId, let savedHost = item.room.xiaohongshuHostId {
                return host == savedHost
            }
            return item.id == room.key
        }
    }

    /// Only replace a still-present snapshot after the service has verified its current host.
    func updateXiaohongshuFavorite(_ saved: RoomDescriptor, with verified: RoomDescriptor) {
        guard saved.provider == "xiaohongshu", verified.provider == saved.provider, verified.isLive == true,
              let host = verified.xiaohongshuHostId, saved.xiaohongshuHostId == nil || saved.xiaohongshuHostId == host,
              let index = favoriteEntries.firstIndex(where: { $0.room == saved }), saved != verified else { return }
        var entries = favoriteEntries
        entries[index].room = verified
        if let other = entries.indices.first(where: { $0 != index && entries[$0].id == verified.key }) {
            let duplicate = entries[other]
            guard duplicate.room.xiaohongshuHostId == nil || duplicate.room.xiaohongshuHostId == host else { return }
            var state = entries[index].tagState ?? FavoriteTagState()
            state.merge(duplicate.tagState ?? FavoriteTagState())
            entries[index].tagState = state
            if duplicate.isPriority { entries[index].isPriority = true }
            entries.remove(at: other)
        }
        favoriteEntries = entries
        saveFavorites()
    }

    func toggleFavorite(_ room: RoomDescriptor) {
        guard !hasFavoriteHostConflict(room) else { return }
        if let index = favoriteIndex(room) {
            favoriteEntries.remove(at: index)
        } else {
            favoriteEntries.insert(FavoriteEntry(room: room, addedAt: Date()), at: 0)
        }
        saveFavorites()
    }

    func setPriority(_ value: Bool, room: RoomDescriptor) {
        guard let index = favoriteEntries.firstIndex(where: { $0.id == room.key }),
              favoriteEntries[index].isPriority != value else { return }
        favoriteEntries[index].isPriority = value
        saveFavorites()
    }

    func setTags(_ name: String, adding: Bool, ids: Set<String>) {
        let label = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !label.isEmpty, label != "全部" else { return }
        for index in favoriteEntries.indices where ids.contains(favoriteEntries[index].id) {
            var state = favoriteEntries[index].tagState ?? FavoriteTagState()
            if adding { state.add(label) } else { state.remove(label) }
            favoriteEntries[index].tagState = state
        }
        saveFavorites()
    }

    func setPriorities(_ value: Bool, ids: Set<String>) {
        for index in favoriteEntries.indices where ids.contains(favoriteEntries[index].id) {
            favoriteEntries[index].isPriority = value
        }
        saveFavorites()
    }

    func removeFavorites(_ ids: Set<String>) {
        favoriteEntries.removeAll { ids.contains($0.id) }
        saveFavorites()
    }

    func importBlockedWords(_ words: [String], replacing: Bool = false) {
        blockedWords = Self.cleanedWords(replacing ? words : blockedWords + words)
        defaults.set(blockedWords, forKey: Self.blockedWordsKey)
    }

    func removeBlockedWord(_ word: String) {
        blockedWords.removeAll { $0 == word }
        defaults.set(blockedWords, forKey: Self.blockedWordsKey)
    }

    private static func cleanedWords(_ words: [String]) -> [String] {
        var seen = Set<String>()
        return words.map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
            .filter { !$0.isEmpty && seen.insert($0).inserted }
    }

    func hasRotationRoom(_ room: RoomDescriptor) -> Bool {
        rotationRooms.contains { $0.key == room.key }
    }

    func toggleRotationRoom(_ room: RoomDescriptor) {
        if let index = rotationRooms.firstIndex(where: { $0.key == room.key }) {
            rotationRooms.remove(at: index)
        } else {
            rotationRooms.append(room)
        }
        save(rotationRooms, key: Self.rotationKey)
    }

    func moveRotationRoom(_ room: RoomDescriptor, by delta: Int) {
        guard let index = rotationRooms.firstIndex(where: { $0.key == room.key }) else { return }
        let (next, overflow) = index.addingReportingOverflow(delta)
        guard !overflow, next != index, rotationRooms.indices.contains(next) else { return }
        let moved = rotationRooms.remove(at: index)
        rotationRooms.insert(moved, at: next)
        save(rotationRooms, key: Self.rotationKey)
    }

    func visit(_ room: RoomDescriptor, at date: Date = Date()) {
        historyEntries.removeAll { $0.id == room.key }
        historyEntries.insert(HistoryEntry(room: room, watchedAt: date), at: 0)
        saveHistory()
    }

    func removeVisit(_ room: RoomDescriptor) {
        historyEntries.removeAll { $0.id == room.key }
        saveHistory()
    }

    func removeVisits(_ ids: Set<String>) {
        guard !ids.isEmpty else { return }
        historyEntries.removeAll { ids.contains($0.id) }
        saveHistory()
    }

    func clearRecent() {
        historyEntries.removeAll()
        saveHistory()
    }

    /// Keep the most recent snapshot for each platform/room identity when merging an import.
    func importHistory(_ entries: [HistoryEntry], replacing: Bool = false) {
        let combined = replacing ? entries : historyEntries + entries
        historyEntries = Self.sortedHistory(combined)
        saveHistory()
    }

    /// Encode every selected category before publishing or mutating disk state.
    func applySync(_ plan: SyncImportPlan, overwrite: Bool,
                   beforeCommit: (() throws -> Void)?) throws {
        func replaces(_ category: SyncCategory) -> Bool { overwrite && !plan.mergeOnly.contains(category) }
        var favorites = plan.favorites.map { entries in
            Self.mergeFavorites(replaces(.follows) ? entries : favoriteEntries + entries)
        }
        if let index = plan.legacyMemberships {
            favorites = (favorites ?? favoriteEntries).map { original in
                let id = "\(original.room.provider)_\(original.room.roomId)"
                guard let names = index[id] else { return original }
                var entry = original
                var tags = entry.tagState ?? FavoriteTagState()
                tags.merge(.legacy(names))
                entry.tagState = tags
                return entry
            }
        }
        let history = plan.histories.map { entries in
            Self.sortedHistory(replaces(.histories) ? entries : historyEntries + entries)
        }
        let words = plan.shields.map { entries in
            Self.cleanedWords(replaces(.shields) ? entries : blockedWords + entries)
        }
        let encoder = JSONEncoder()
        let favoriteData = try favorites.map(encoder.encode)
        let historyData = try history.map(encoder.encode)

        try beforeCommit?()
        if let favoriteData { defaults.set(favoriteData, forKey: Self.favoritesKey) }
        if let historyData { defaults.set(historyData, forKey: Self.recentKey) }
        if let words { defaults.set(words, forKey: Self.blockedWordsKey) }
        if let settings = plan.settings {
            for (key, value) in settings { defaults.set(value, forKey: key) }
        }
        if let favorites { favoriteEntries = favorites }
        if let history { historyEntries = history }
        if let words { blockedWords = words }
    }

    func syncBackup(selection: SyncSelection) -> SyncImportPlan {
        var plan = SyncImportPlan()
        if selection.categories.contains(.follows) { plan.favorites = favoriteEntries }
        if selection.categories.contains(.histories) { plan.histories = historyEntries }
        if selection.categories.contains(.shields) { plan.shields = blockedWords }
        if selection.categories.contains(.settings) { plan.settings = SyncPreferences.read(defaults) }
        return plan
    }

    private static func mergeFavorites(_ entries: [FavoriteEntry]) -> [FavoriteEntry] {
        var result: [FavoriteEntry] = []
        var positions: [String: Int] = [:]
        for entry in entries {
            if let index = positions[entry.id] {
                var state = result[index].tagState ?? FavoriteTagState()
                state.merge(entry.tagState ?? FavoriteTagState())
                result[index].tagState = state
                if result[index].pinOrder == nil {
                    result[index].pinOrder = entry.pinOrder
                    result[index].pinOverride = entry.pinOverride
                }
            } else {
                positions[entry.id] = result.count
                result.append(entry)
            }
        }
        return result
    }

    private static func sortedHistory(_ entries: [HistoryEntry]) -> [HistoryEntry] {
        let sorted = entries.enumerated().sorted { lhs, rhs in
            switch (lhs.element.watchedAt, rhs.element.watchedAt) {
            case let (a?, b?) where a != b: return a > b
            case (_?, nil): return true
            case (nil, _?): return false
            default: return lhs.offset < rhs.offset
            }
        }.map(\.element)
        return Self.unique(sorted)
    }

    private static func load<T: Decodable>(_ key: String, from defaults: UserDefaults) -> T? {
        guard let data = defaults.data(forKey: key) else { return nil }
        return try? JSONDecoder().decode(T.self, from: data)
    }

    private static func unique<T: Identifiable>(_ values: [T]) -> [T] {
        var seen = Set<T.ID>()
        return values.filter { seen.insert($0.id).inserted }
    }

    private func saveFavorites() { save(favoriteEntries, key: Self.favoritesKey) }
    private func saveHistory() { save(historyEntries, key: Self.recentKey) }

    private func save<T: Encodable>(_ value: T, key: String) {
        guard let data = try? JSONEncoder().encode(value) else { return }
        defaults.set(data, forKey: key)
    }
}
