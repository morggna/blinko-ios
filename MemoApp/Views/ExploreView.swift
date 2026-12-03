import SwiftUI
import UIKit

private struct ExploreQuery: Equatable {
    let searchText: String
    let tagId: Int?
    let archivedOnly: Bool
    let refreshToken: Int
}

struct ExploreView: View {
    @EnvironmentObject private var store: AppStore

    @State private var searchText = ""
    @State private var selectedTagId: Int?
    @State private var showArchivedOnly = false
    @State private var refreshToken = 0

    @State private var results: [BlinkoNote] = []
    @State private var page = 1
    @State private var hasMore = false
    @State private var isLoading = false
    @State private var isLoadingMore = false
    @State private var queryGeneration: UInt64 = 0

    @State private var selectedNote: BlinkoNote?
    @State private var editingNote: BlinkoNote?
    @State private var previewImage: ImagePreviewItem?
    @State private var showSettings = false

    private let pageSize = 30

    private var activeQuery: ExploreQuery {
        ExploreQuery(
            searchText: searchText.trimmingCharacters(in: .whitespacesAndNewlines),
            tagId: selectedTagId,
            archivedOnly: showArchivedOnly,
            refreshToken: refreshToken
        )
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                filterBar
                resultsContent
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle("发现")
            .searchable(text: $searchText, placement: .navigationBarDrawer(displayMode: .always), prompt: "搜索闪念、日记或关键词")
            .toolbar {
                ToolbarItem(placement: .topBarTrailing) {
                    Button {
                        showSettings = true
                    } label: {
                        Image(systemName: "gearshape")
                    }
                    .accessibilityLabel("设置")
                }
            }
            .navigationDestination(item: $selectedNote) { note in
                NoteDetailView(initialNote: note) {
                    refreshToken &+= 1
                }
            }
            .sheet(isPresented: $showSettings) {
                SettingsView()
            }
            .sheet(item: $editingNote) { note in
                NoteComposerView(initialKind: note.kind, editingNote: note) { _ in
                    refreshToken &+= 1
                }
            }
            .fullScreenCover(item: $previewImage) { item in
                FullscreenImageSheet(path: item.path)
            }
            .task(id: activeQuery) {
                await runQuery(activeQuery)
            }
        }
    }

    private var filterBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: 8) {
                filterChip(title: "全部", isSelected: !showArchivedOnly && selectedTagId == nil) {
                    showArchivedOnly = false
                    selectedTagId = nil
                }

                filterChip(title: "已归档", isSelected: showArchivedOnly) {
                    showArchivedOnly.toggle()
                }

                if !store.tags.isEmpty {
                    Divider()
                        .frame(height: 18)
                        .padding(.horizontal, 2)

                    ForEach(store.tags) { tag in
                        let path = BlinkoTag.fullPath(for: tag, in: store.tags)
                        filterChip(title: "#\(path)", isSelected: selectedTagId == tag.id) {
                            selectedTagId = (selectedTagId == tag.id) ? nil : tag.id
                        }
                    }
                }
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private func filterChip(title: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(isSelected ? Color(uiColor: .systemBackground) : Color.primary)
                .padding(.horizontal, 12)
                .padding(.vertical, 6)
                .background(
                    isSelected ? Color.primary : Color(uiColor: .secondarySystemGroupedBackground),
                    in: Capsule()
                )
                .overlay(
                    Capsule()
                        .strokeBorder(Color.primary.opacity(isSelected ? 0 : 0.08), lineWidth: 1)
                )
        }
        .buttonStyle(.plain)
    }

    @ViewBuilder
    private var resultsContent: some View {
        if isLoading && results.isEmpty {
            VStack(spacing: 10) {
                ProgressView()
                Text("正在检索...")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if results.isEmpty {
            ScrollView {
                ContentUnavailableView(
                    "未找到匹配记录",
                    systemImage: "magnifyingglass",
                    description: Text(searchText.isEmpty ? "尝试切换标签或归档筛选条件" : "没有包含「\(searchText)」的记录")
                )
                .padding(.top, 80)
            }
            .refreshable {
                _ = await store.refreshTags(showErrorToast: true)
                refreshToken &+= 1
            }
        } else {
            List {
                ForEach(results) { note in
                    NoteCardView(
                        note: note,
                        style: note.kind,
                        onTapImage: { path in
                            previewImage = ImagePreviewItem(path: path)
                        }
                    )
                    .contentShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    .onTapGesture {
                        selectedNote = note
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                    .listRowInsets(EdgeInsets(top: 6, leading: 16, bottom: 6, trailing: 16))
                    .contextMenu {
                        Button {
                            editingNote = note
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        Button {
                            Task {
                                if await store.togglePin(note) {
                                    refreshToken &+= 1
                                }
                            }
                        } label: {
                            Label(note.isTop ? "取消置顶" : "置顶", systemImage: note.isTop ? "pin.slash" : "pin")
                        }
                        Button {
                            Task {
                                if await store.toggleArchive(note) {
                                    refreshToken &+= 1
                                }
                            }
                        } label: {
                            Label(note.isArchived ? "取消归档" : "归档", systemImage: "archivebox")
                        }
                        Button {
                            UIPasteboard.general.string = note.content
                            store.showToast("已复制内容")
                        } label: {
                            Label("复制内容", systemImage: "doc.on.doc")
                        }
                        Divider()
                        Button(role: .destructive) {
                            Task {
                                if await store.trash(note) {
                                    refreshToken &+= 1
                                }
                            }
                        } label: {
                            Label("移入回收站", systemImage: "trash")
                        }
                    }
                    .onAppear {
                        if note.id == results.last?.id, hasMore, !isLoading, !isLoadingMore {
                            Task { await loadNextPage() }
                        }
                    }
                }

                if hasMore {
                    HStack {
                        Spacer()
                        if isLoadingMore {
                            ProgressView()
                                .padding(.vertical, 10)
                        }
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                _ = await store.refreshTags(showErrorToast: true)
                refreshToken &+= 1
            }
        }
    }

    private func runQuery(_ query: ExploreQuery) async {
        guard let session = store.session else { return }
        if !query.searchText.isEmpty {
            try? await Task.sleep(nanoseconds: 300_000_000)
            if Task.isCancelled { return }
        }

        let sGen = store.sessionGeneration
        queryGeneration &+= 1
        let qGen = queryGeneration
        isLoading = true
        isLoadingMore = false
        defer {
            if qGen == queryGeneration {
                isLoading = false
            }
        }

        do {
            let items = try await store.api.listNotes(
                session: session,
                type: -1,
                page: 1,
                size: pageSize,
                isArchived: query.archivedOnly,
                searchText: query.searchText,
                tagId: query.tagId
            )
            guard !Task.isCancelled, sGen == store.sessionGeneration, qGen == queryGeneration else { return }
            results = items
            page = 1
            hasMore = items.count >= pageSize
        } catch {
            store.handleError(error, expectedGeneration: sGen)
        }
    }

    private func loadNextPage() async {
        guard let session = store.session, hasMore, !isLoading, !isLoadingMore else { return }
        let sGen = store.sessionGeneration
        let qGen = queryGeneration
        let query = activeQuery
        let nextPage = page + 1
        isLoadingMore = true
        defer {
            if qGen == queryGeneration {
                isLoadingMore = false
            }
        }

        do {
            let items = try await store.api.listNotes(
                session: session,
                type: -1,
                page: nextPage,
                size: pageSize,
                isArchived: query.archivedOnly,
                searchText: query.searchText,
                tagId: query.tagId
            )
            guard !Task.isCancelled, sGen == store.sessionGeneration, qGen == queryGeneration else { return }
            page = nextPage
            let existing = Set(results.map(\.id))
            results.append(contentsOf: items.filter { !existing.contains($0.id) })
            hasMore = items.count >= pageSize
        } catch {
            store.handleError(error, expectedGeneration: sGen)
        }
    }
}
