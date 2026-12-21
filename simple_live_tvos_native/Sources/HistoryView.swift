import SwiftUI

struct HistoryView: View {
    @EnvironmentObject private var library: LibraryStore
    @EnvironmentObject private var core: NativeCoreClient
    @State private var removal: Removal?
    @State private var manage = false
    @State private var query = ""
    @State private var sort: HistorySort = .time
    @State private var selected = Set<String>()

    private enum HistorySort: String, CaseIterable, Identifiable {
        case time = "观看时间", name = "名称", platform = "平台"
        var id: Self { self }
    }

    private var filteredEntries: [HistoryEntry] {
        let text = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let providers = Set(core.providers.filter { $0.title.localizedCaseInsensitiveContains(text) }.map(\.id))
        let entries = library.historyEntries.filter {
            text.isEmpty || $0.room.userName.localizedCaseInsensitiveContains(text)
                || $0.room.roomId.localizedCaseInsensitiveContains(text)
                || $0.room.title.localizedCaseInsensitiveContains(text)
                || providers.contains($0.room.provider)
                || $0.room.provider.localizedCaseInsensitiveContains(text)
        }
        switch sort {
        case .time: return entries
        case .name:
            return entries.sorted { ($0.room.userName.isEmpty ? $0.room.title : $0.room.userName)
                .localizedStandardCompare($1.room.userName.isEmpty ? $1.room.title : $1.room.userName) == .orderedAscending }
        case .platform:
            return entries.sorted { $0.room.provider.localizedStandardCompare($1.room.provider) == .orderedAscending }
        }
    }
    @FocusState private var focusedRoom: String?
    @State private var lastFocusedRoom: String?

    private enum Removal: Identifiable {
        case all
        case selected(Set<String>)
        case entry(HistoryEntry)

        var id: String {
            switch self {
            case .all: "all"
            case .selected: "selected"
            case let .entry(entry): "entry:\(entry.id)"
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            HStack {
                Text("观看历史").font(.system(size: 42, weight: .bold)).accessibilityAddTraits(.isHeader)
                Spacer()
                NavigationLink("导入历史", value: HomeRoute.sync(.histories))
                    .accessibilityIdentifier("history-import")
                Button(manage ? "完成管理" : "管理") {
                    manage.toggle()
                    selected.removeAll()
                    if !manage { focusedRoom = lastFocusedRoom ?? filteredEntries.first?.id }
                }
                    .disabled(library.historyEntries.isEmpty)
                Button("清空记录", role: .destructive) { removal = .all }
                    .destructiveButtonStyle()
                    .disabled(library.historyEntries.isEmpty)
                    .accessibilityIdentifier("history-clear")
            }
            .focusSection()
            HStack {
                TextField("搜索主播、房间号或平台", text: $query)
                Picker("排序", selection: $sort) {
                    ForEach(HistorySort.allCases) { value in Text(value.rawValue).tag(value) }
                }
                if manage {
                    Button("全选当前结果") { selected.formUnion(filteredEntries.map(\.id)) }
                    Button("反选当前结果") {
                        selected.formSymmetricDifference(Set(filteredEntries.map(\.id)))
                    }
                    Button("删除已选 (\(selected.count))", role: .destructive) { removal = .selected(selected) }
                        .disabled(selected.isEmpty)
                }
            }
            .focusSection()
            if library.historyEntries.isEmpty {
                ContentUnavailableView("暂无观看历史", systemImage: "clock")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                historyGrid(filteredEntries)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .onChange(of: query) { _, _ in
            selected.formIntersection(Set(filteredEntries.map(\.id)))
        }
        .fullScreenCover(item: $removal) { removal in
            switch removal {
            case .all:
                DestructiveConfirmation(title: "清空观看历史？", message: "此操作会删除此设备上的全部观看记录。",
                                        confirmTitle: "清空") {
                    library.clearRecent()
                    manage = false
                }
            case let .selected(ids):
                DestructiveConfirmation(title: "删除选中的记录？", message: "将删除所选的 \(ids.count) 条观看记录。", confirmTitle: "删除") {
                    library.removeVisits(ids)
                    selected.subtract(ids)
                }
            case let .entry(entry):
                DestructiveConfirmation(title: "删除此记录？", message: entry.room.title,
                                        confirmTitle: "删除此记录") {
                    library.removeVisit(entry.room)
                }
            }
        }
    }

    private func historyGrid(_ entries: [HistoryEntry]) -> some View {
        let source = entries.map(\.room)
        return ScrollView {
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 300), spacing: 24)], spacing: 24) {
                ForEach(entries) { entry in
                    Group {
                        if manage {
                            Button {
                                if selected.contains(entry.id) { selected.remove(entry.id) } else { selected.insert(entry.id) }
                            } label: {
                                card(entry).overlay(alignment: .topTrailing) {
                                    Image(systemName: selected.contains(entry.id) ? "checkmark.circle.fill" : "circle")
                                        .padding(12)
                                }
                            }
                        } else {
                            NavigationLink(value: HomeRoute.room(entry.room, queue: source)) { card(entry) }
                                .contextMenu {
                                    Button("删除此记录…") { removal = .entry(entry) }
                                }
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

    private func card(_ entry: HistoryEntry) -> some View {
        let time = entry.watchedAt?.formatted(date: .abbreviated, time: .shortened) ?? "观看时间未知"
        return RoomTile(room: entry.room, caption: time)
    }
}
