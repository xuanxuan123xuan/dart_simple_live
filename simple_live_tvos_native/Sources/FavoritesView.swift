import SwiftUI

struct FavoritePreferences {
    static let pageSize = "simple_live_tvos.follow.pageSize"
    static let layout = "simple_live_tvos.follow.layout"
    static let onlyLive = "simple_live_tvos.follow.onlyLive"
    static let refreshOnEnter = "simple_live_tvos.follow.refreshOnEnter"
    static let refreshMinutes = "simple_live_tvos.follow.refreshMinutes"
    static let showLiveCover = "simple_live_tvos.follow.showLiveCover"
}

enum FavoriteLayout: String, CaseIterable, Identifiable {
    case standard, compact, card

    var id: Self { self }
    var title: String {
        switch self {
        case .standard: "默认"
        case .compact: "紧凑"
        case .card: "大卡片"
        }
    }
    var minimumWidth: CGFloat {
        switch self {
        case .standard: 280
        case .compact: 220
        case .card: 365
        }
    }
}

private enum FavoriteFilter: Equatable {
    case status(FavoritePresence?)
    case platform(String?)

    var filtersByStatus: Bool {
        if case .status = self { return true }
        return false
    }

    var selectedStatus: FavoritePresence? {
        if case let .status(presence) = self { return presence }
        return nil
    }
}

private enum FavoriteSort: String, CaseIterable, Identifiable {
    case live = "开播状态", name = "名称", platform = "平台", added = "关注时间", watched = "最近观看"
    var id: Self { self }
}

struct FavoritesView: View {
    @EnvironmentObject private var core: NativeCoreClient
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var status: FavoriteStatusStore
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage(FavoritePreferences.pageSize) private var pageSize = 200
    @AppStorage(FavoritePreferences.layout) private var layout = FavoriteLayout.standard
    @AppStorage(FavoritePreferences.onlyLive) private var onlyLive = false
    @AppStorage(FavoritePreferences.refreshOnEnter) private var refreshOnEnter = false
    @AppStorage(FavoritePreferences.refreshMinutes) private var refreshMinutes = 0
    @AppStorage(FavoritePreferences.showLiveCover) private var showLiveCover = false
    @State private var selectedFilter: FavoriteFilter?
    @State private var priorityOnly = false
    @State private var page = 0
    @State private var manage = false
    @State private var selected = Set<String>()
    @State private var bulkUnfollow = false
    @State private var query = ""
    @State private var tagInput = ""
    @State private var tagFilter = "全部"
    @State private var sort: FavoriteSort = .live
    @State private var pendingUnfollow: FavoriteEntry?
    @State private var refreshRequest: RefreshRequest?
    @FocusState private var focusedRoom: String?
    @State private var lastFocusedRoom: String?
    var preview = false
    var showAll: (() -> Void)?

    var body: some View {
        let entries = filteredEntries
        let pageCount = max(1, (entries.count + limit - 1) / limit)
        let currentPage = min(page, pageCount - 1)
        let visible = Array(entries.dropFirst(currentPage * limit).prefix(limit))
        let roomsToRefresh = shouldRefreshOnEntry ? library.favorites : []
        VStack(alignment: .leading, spacing: 14) {
            tools(visible: visible)
            if !preview {
                filters
            }
            if visible.isEmpty {
                emptyState
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                grid(visible, queue: entries.map(\.room))
                if !preview && pageCount > 1 { pager(currentPage, of: pageCount) }
            }
        }
        .fullScreenCover(item: $pendingUnfollow) { entry in
            DestructiveConfirmation(title: "取消关注？", message: entry.displayName, confirmTitle: "取消关注") {
                if library.isFavorite(entry.room) { library.toggleFavorite(entry.room) }
            }
        }
        .fullScreenCover(isPresented: $bulkUnfollow) {
            DestructiveConfirmation(title: "取消选中的关注？", message: "将取消所选的 \(selected.count) 个关注。", confirmTitle: "取消关注") {
                library.removeFavorites(selected)
                selected.removeAll()
            }
        }
        .onChange(of: filter) { _, _ in page = 0 }
        .onChange(of: priorityOnly) { _, _ in page = 0 }
        .onChange(of: tagFilter) { _, _ in page = 0 }
        .onChange(of: query) { _, _ in page = 0 }
        .onChange(of: library.favoriteEntries) { _, entries in
            if tagFilter != "全部" && !entries.contains(where: { $0.tags.contains(tagFilter) }) {
                tagFilter = "全部"
            }
            selected.formIntersection(Set(entries.map(\.id)))
        }
        .onChange(of: pageSize) { _, _ in page = 0 }
        .task(id: refreshRequest) {
            guard let request = refreshRequest else { return }
            await refresh(request.rooms)
            if request == refreshRequest { refreshRequest = nil }
        }
        .task(id: roomsToRefresh.map(\.key)) {
            await refresh(roomsToRefresh)
        }
        .task(id: scenePhase == .active ? refreshMinutes : 0) {
            guard scenePhase == .active, refreshMinutes > 0 else { return }
            let interval = Duration.seconds(min(refreshMinutes, 120) * 60)
            while !Task.isCancelled {
                do { try await Task.sleep(for: interval) } catch { break }
                await refresh(library.favorites)
            }
        }
    }

    private var limit: Int { preview ? 6 : min(max(2, pageSize), 400) }

    private var filter: FavoriteFilter {
        selectedFilter ?? .status(!preview && onlyLive ? .live : nil)
    }

    private var shouldRefreshOnEntry: Bool {
        scenePhase == .active && (preview || refreshOnEnter || filter.selectedStatus != nil || showLiveCover)
    }

    @ViewBuilder
    private var emptyState: some View {
        if library.favoriteEntries.isEmpty {
            ContentUnavailableView("还没有关注", systemImage: "star")
        } else if filter.selectedStatus != nil && status.isRefreshing {
            ProgressView("正在查询开播状态")
        } else if filter.selectedStatus == .live {
            ContentUnavailableView("暂无已确认开播的关注", systemImage: "dot.radiowaves.left.and.right")
        } else {
            ContentUnavailableView("没有符合条件的关注", systemImage: "star")
        }
    }

    private var filteredEntries: [FavoriteEntry] {
        let filter = filter
        let entries = library.favoriteEntries.filter { entry in
            guard !priorityOnly || entry.isPriority else { return false }
            guard tagFilter == "全部" || entry.tags.contains(tagFilter) else { return false }
            let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
            guard text.isEmpty || entry.displayName.localizedCaseInsensitiveContains(text)
                    || entry.room.title.localizedCaseInsensitiveContains(text)
                    || entry.tags.contains(where: { $0.localizedCaseInsensitiveContains(text) }) else { return false }
            switch filter {
            case let .status(presence):
                return presence == nil || status.presence(for: entry.room) == presence
            case let .platform(provider):
                return provider == nil || entry.room.provider == provider
            }
        }
        let watched = Dictionary(uniqueKeysWithValues: library.historyEntries.map { ($0.id, $0.watchedAt ?? .distantPast) })
        let liveSorted = status.sortedEntries(entries)
        let rank = Dictionary(uniqueKeysWithValues: liveSorted.enumerated().map { ($0.element.id, $0.offset) })
        return entries.sorted { a, b in
            if a.isPriority != b.isPriority { return a.isPriority }
            switch sort {
            case .live: return rank[a.id, default: 0] < rank[b.id, default: 0]
            case .name: return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
            case .platform:
                if a.room.provider != b.room.provider { return a.room.provider < b.room.provider }
                return a.displayName.localizedStandardCompare(b.displayName) == .orderedAscending
            case .added: return (a.addedAt ?? .distantPast) > (b.addedAt ?? .distantPast)
            case .watched: return watched[a.id, default: .distantPast] > watched[b.id, default: .distantPast]
            }
        }
    }

    private func tools(visible: [FavoriteEntry]) -> some View {
        HStack(spacing: 18) {
            Text("我的关注").font(.system(size: preview ? 34 : 42, weight: .bold)).accessibilityAddTraits(.isHeader)
            Text("\(library.favoriteEntries.count) 个").foregroundStyle(.secondary)
            Spacer()
            if let showAll { Button("查看全部", action: showAll).accessibilityIdentifier("favorites-open-all") }
            if !preview {
                Button(manage ? "完成管理" : "管理") {
                    manage.toggle()
                    selected.removeAll()
                    if !manage { focusedRoom = lastFocusedRoom ?? visible.first?.id }
                }.disabled(library.favoriteEntries.isEmpty)
                NavigationLink("多屏观看", value: HomeRoute.selectMultiRoom)
                    .accessibilityIdentifier("favorites-multi-room")
                Button("刷新本页") { refreshRequest = RefreshRequest(rooms: visible.map(\.room)) }
                    .disabled(visible.isEmpty || status.isRefreshing)
            }
            Button(status.isRefreshing ? "正在刷新" : "刷新全部") {
                refreshRequest = RefreshRequest(rooms: library.favorites)
            }
            .disabled(library.favoriteEntries.isEmpty || status.isRefreshing)
        }
        .focusSection()
    }

    private var matchingTags: [String] {
        let names = Set(library.favoriteEntries.flatMap(\.tags))
        let search = tagInput.trimmingCharacters(in: .whitespacesAndNewlines)
        if search.isEmpty || names.contains(search) { return names.sorted() }
        return names.filter { $0.localizedCaseInsensitiveContains(search) }.sorted()
    }

    private func tagCaption(_ name: String) -> String {
        let count = library.favoriteEntries.filter { selected.contains($0.id) && $0.tags.contains(name) }.count
        if count == 0 { return name }
        return count == selected.count ? "✓ " + name : "\(name)（部分 \(count)/\(selected.count)）"
    }

    private var filters: some View {
        let filter = filter
        return VStack(alignment: .leading, spacing: 10) {
            HStack {
                TextField("搜索关注或标签", text: $query)
                Picker("排序", selection: $sort) {
                    ForEach(FavoriteSort.allCases) { Text($0.rawValue).tag($0) }
                }
                Picker("标签", selection: $tagFilter) {
                    Text("全部标签").tag("全部")
                    ForEach(Array(Set(library.favoriteEntries.flatMap(\.tags))).sorted(), id: \.self) { Text($0).tag($0) }
                }
            }
            if manage {
                HStack {
                    Button("全选结果") { selected.formUnion(filteredEntries.map(\.id)) }
                    Button("反选结果") { selected.formSymmetricDifference(Set(filteredEntries.map(\.id))) }
                    Button("设为特别关注") { library.setPriorities(true, ids: selected) }.disabled(selected.isEmpty)
                    Button("取消特别关注") { library.setPriorities(false, ids: selected) }.disabled(selected.isEmpty)
                    Button("取消关注 (\(selected.count))") { bulkUnfollow = true }.disabled(selected.isEmpty)
                }
                HStack {
                    TextField("搜索或新建标签", text: $tagInput)
                    Picker("已有标签", selection: Binding(
                        get: { matchingTags.contains(tagInput) ? tagInput : "" },
                        set: { tagInput = $0 }
                    )) {
                        Text("选择标签").tag("")
                        ForEach(matchingTags, id: \.self) { name in
                            Text(tagCaption(name)).tag(name)
                        }
                    }
                    Button("添加标签") { library.setTags(tagInput, adding: true, ids: selected) }.disabled(selected.isEmpty)
                    Button("移除标签") { library.setTags(tagInput, adding: false, ids: selected) }.disabled(selected.isEmpty)
                }
            }
            HStack(spacing: 13) {
                chip("按状态", selected: filter.filtersByStatus) {
                    if !filter.filtersByStatus { selectedFilter = .status(nil) }
                }
                chip("按平台", selected: !filter.filtersByStatus) {
                    if filter.filtersByStatus { selectedFilter = .platform(nil) }
                }
                Spacer()
                chip("特别关注", selected: priorityOnly) { priorityOnly.toggle() }
            }
            .focusSection()

            HStack(spacing: 13) {
                let all: FavoriteFilter = filter.filtersByStatus ? .status(nil) : .platform(nil)
                chip("全部", selected: filter == all) { selectedFilter = all }
                if filter.filtersByStatus {
                    ForEach(FavoritePresence.allCases, id: \.self) { presence in
                        chip(presence.title, selected: filter == .status(presence)) { selectedFilter = .status(presence) }
                    }
                } else {
                    ForEach(core.providers) { provider in
                        chip(provider.title, selected: filter == .platform(provider.id)) { selectedFilter = .platform(provider.id) }
                    }
                }
            }
            .focusSection()
        }
    }

    private func chip(_ title: String, selected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            HomePill(selected: selected, quiet: false) { Text(title).lineLimit(1) }
        }
        .buttonStyle(HomeButtonStyle())
        .focusEffectDisabled()
        .accessibilityAddTraits(selected ? .isSelected : [])
    }

    private func grid(_ entries: [FavoriteEntry], queue: [RoomDescriptor]) -> some View {
        ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: preview ? 238 : layout.minimumWidth), spacing: 24)], spacing: 24) {
                ForEach(entries) { entry in
                    Group {
                        if manage {
                            Button {
                                if selected.contains(entry.id) { selected.remove(entry.id) } else { selected.insert(entry.id) }
                            } label: {
                                card(entry).overlay(alignment: .topTrailing) {
                                    Image(systemName: selected.contains(entry.id) ? "checkmark.circle.fill" : "circle").padding(12)
                                }
                            }
                        } else {
                            let route = entry.room.provider == "xiaohongshu"
                                ? HomeRoute.xiaohongshuFavorite(entry.room, queue: queue)
                                : HomeRoute.room(entry.room, queue: queue)
                            NavigationLink(value: route) { card(entry) }
                                .contextMenu { actions(entry) }
                        }
                    }
                    .buttonStyle(HomeButtonStyle())
                    .focusEffectDisabled()
                    .focused($focusedRoom, equals: entry.id)
                }
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 12)
            .id(HomeContentAnchor.top)
        }
        .defaultFocus($focusedRoom, entries.contains(where: { $0.id == lastFocusedRoom }) ? lastFocusedRoom : entries.first?.id)
        .onChange(of: focusedRoom) { _, value in
            if let value { lastFocusedRoom = value }
        }
        .focusSection()
        .focusFirstItemFromBottomBar(entries.first?.id, focus: $focusedRoom)
    }

    private func card(_ entry: FavoriteEntry) -> some View {
        let presence = status.presence(for: entry.room)
        let platform = core.providers.first(where: { $0.id == entry.room.provider })?.title ?? entry.room.provider
        let title = entry.isPriority ? "★ \(entry.displayName)" : entry.displayName
        let label = entry.room.provider == "xiaohongshu" && presence == .unknown ? "暂无法确认" : presence.title
        return RoomTile(room: entry.room, heading: title, caption: "\(platform) · \(label)" + (entry.tags.isEmpty ? "" : " · " + entry.tags.joined(separator: "、")),
                        showCover: showLiveCover && presence == .live,
                        coverOverride: presence == .live ? status.snapshots[entry.id]?.cover : nil)
    }

    @ViewBuilder
    private func actions(_ entry: FavoriteEntry) -> some View {
        Button(entry.isPriority ? "取消特别关注" : "设为特别关注") {
            library.setPriority(!entry.isPriority, room: entry.room)
        }
        Button("取消关注…") { pendingUnfollow = entry }
    }

    private func pager(_ index: Int, of count: Int) -> some View {
        HStack {
            Spacer()
            Button("上一页") { page = index - 1 }.disabled(index == 0)
            Text("\(index + 1) / \(count)").foregroundStyle(.secondary)
            Button("下一页") { page = index + 1 }.disabled(index + 1 == count)
            Spacer()
        }
        .focusSection()
    }

    private func refresh(_ rooms: [RoomDescriptor]) async {
        await status.refresh(rooms) { room in
            try await core.resolveFavorite(room, library: library)
        }
    }

    private struct RefreshRequest: Equatable {
        let rooms: [RoomDescriptor]
        let id = UUID()
    }
}

struct FavoriteSettingsView: View {
    @AppStorage(FavoritePreferences.pageSize) private var pageSize = 200
    @AppStorage(FavoritePreferences.layout) private var layout = FavoriteLayout.standard
    @AppStorage(FavoritePreferences.onlyLive) private var onlyLive = false
    @AppStorage(FavoritePreferences.refreshOnEnter) private var refreshOnEnter = false
    @AppStorage(FavoritePreferences.refreshMinutes) private var refreshMinutes = 0
    @AppStorage(FavoritePreferences.showLiveCover) private var showLiveCover = false

    var body: some View {
        List {
            Section {
                SettingsPicker("布局", selection: $layout, options: FavoriteLayout.allCases) {
                    Text($0.title)
                }
                SettingsPicker("每页数量", selection: $pageSize,
                               options: [12, 24, 48, 100, 200, 400].includingSelection(pageSize)) {
                    Text("\($0) 个")
                }
                Toggle("默认只显示开播关注", isOn: $onlyLive)
                Toggle("显示直播封面", isOn: $showLiveCover)
            } header: {
                Text("关注列表")
            } footer: {
                Text("每页数量和默认开播筛选适用于完整「关注」页。直播封面设置也适用于首页的关注卡片。")
            }
            Section {
                Toggle("进入关注页时刷新", isOn: $refreshOnEnter)
                SettingsPicker("定时刷新", selection: $refreshMinutes,
                               options: [0, 5, 10, 15, 30, 60].includingSelection(refreshMinutes)) { minutes in
                    Text(minutes == 0 ? "关闭" : "每 \(minutes) 分钟")
                }
            } header: {
                Text("状态刷新")
            } footer: {
                Text("定时刷新在应用处于前台并显示首页或关注页时运行。选择具体状态或显示直播封面时，关注页会主动查询开播状态。")
            }
        }
        .navigationTitle("关注设置")
    }
}
