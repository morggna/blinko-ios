import SwiftUI
import UIKit

struct NoteFeedView: View {
    @EnvironmentObject private var store: AppStore
    let kind: BlinkoNoteKind

    @State private var isComposing = false
    @State private var editingNote: BlinkoNote?
    @State private var selectedNote: BlinkoNote?
    @State private var previewImage: ImagePreviewItem?

    private var notes: [BlinkoNote] {
        kind == .blinko ? store.blinkos : store.diaries
    }

    private var isLoading: Bool {
        kind == .blinko ? store.isLoadingBlinkos : store.isLoadingDiaries
    }

    private var hasMore: Bool {
        kind == .blinko ? store.hasMoreBlinkos : store.hasMoreDiaries
    }

    var body: some View {
        NavigationStack {
            ZStack(alignment: .bottomTrailing) {
                contentList
                composeFloatingButton
            }
            .background(Color(uiColor: .systemGroupedBackground))
            .navigationTitle(kind.title)
            .navigationDestination(item: $selectedNote) { note in
                NoteDetailView(initialNote: note)
            }
            .sheet(isPresented: $isComposing) {
                NoteComposerView(initialKind: kind)
            }
            .sheet(item: $editingNote) { note in
                NoteComposerView(initialKind: note.kind, editingNote: note)
            }
            .fullScreenCover(item: $previewImage) { item in
                FullscreenImageSheet(path: item.path)
            }
        }
    }

    @ViewBuilder
    private var contentList: some View {
        if notes.isEmpty && isLoading {
            VStack(spacing: 12) {
                ProgressView()
                Text("正在同步\(kind.title)...")
                    .font(.footnote)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if notes.isEmpty {
            ScrollView {
                ContentUnavailableView(
                    kind == .blinko ? "还没有闪念" : "还没有日记",
                    systemImage: kind == .blinko ? "bolt" : "book.closed",
                    description: Text(kind == .blinko ? "点击右下角 + 随时记录一条灵感" : "点击右下角 + 写下今天的所思所想")
                )
                .padding(.top, 90)
            }
            .refreshable {
                await store.refreshFeed(kind)
            }
        } else {
            List {
                ForEach(notes) { note in
                    NoteCardView(
                        note: note,
                        style: kind,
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
                    .swipeActions(edge: .leading, allowsFullSwipe: true) {
                        Button {
                            Task { await store.togglePin(note) }
                        } label: {
                            Label(note.isTop ? "取消置顶" : "置顶", systemImage: note.isTop ? "pin.slash" : "pin")
                        }
                        .tint(.indigo)
                    }
                    .swipeActions(edge: .trailing, allowsFullSwipe: false) {
                        Button(role: .destructive) {
                            Task { await store.trash(note) }
                        } label: {
                            Label("删除", systemImage: "trash")
                        }
                        Button {
                            Task { await store.toggleArchive(note) }
                        } label: {
                            Label(note.isArchived ? "取消归档" : "归档", systemImage: "archivebox")
                        }
                        .tint(.orange)
                    }
                    .contextMenu {
                        Button {
                            editingNote = note
                        } label: {
                            Label("编辑", systemImage: "pencil")
                        }
                        Button {
                            Task { await store.togglePin(note) }
                        } label: {
                            Label(note.isTop ? "取消置顶" : "置顶", systemImage: note.isTop ? "pin.slash" : "pin")
                        }
                        Button {
                            Task { await store.toggleArchive(note) }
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
                            Task { await store.trash(note) }
                        } label: {
                            Label("移入回收站", systemImage: "trash")
                        }
                    }
                    .onAppear {
                        if note.id == notes.last?.id, hasMore, !isLoading {
                            Task { await store.loadMore(kind) }
                        }
                    }
                }

                if hasMore {
                    HStack {
                        Spacer()
                        if isLoading {
                            ProgressView()
                                .padding(.vertical, 12)
                        }
                        Spacer()
                    }
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
                }

                // Bottom breathing room for floating compose button
                Color.clear
                    .frame(height: 76)
                    .listRowSeparator(.hidden)
                    .listRowBackground(Color.clear)
            }
            .listStyle(.plain)
            .scrollContentBackground(.hidden)
            .refreshable {
                await store.refreshFeed(kind)
            }
        }
    }

    private var composeFloatingButton: some View {
        Button {
            UIImpactFeedbackGenerator(style: .medium).impactOccurred()
            isComposing = true
        } label: {
            Image(systemName: "plus")
                .font(.system(size: 22, weight: .semibold))
                .foregroundStyle(Color(uiColor: .systemBackground))
                .frame(width: 54, height: 54)
                .background(Color.primary, in: Circle())
                .shadow(color: .black.opacity(0.18), radius: 10, y: 4)
        }
        .accessibilityLabel("新建\(kind.title)")
        .padding(.trailing, 20)
        .padding(.bottom, 20)
    }
}
