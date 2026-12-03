import SwiftUI
import UIKit

struct NoteDetailView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let initialNote: BlinkoNote
    var onMutate: (() -> Void)?

    @State private var localNote: BlinkoNote
    @State private var isEditing = false
    @State private var isMutating = false
    @State private var showTrashConfirm = false
    @State private var previewImage: ImagePreviewItem?

    init(initialNote: BlinkoNote, onMutate: (() -> Void)? = nil) {
        self.initialNote = initialNote
        self.onMutate = onMutate
        _localNote = State(initialValue: initialNote)
    }

    private var note: BlinkoNote {
        store.note(byId: initialNote.id) ?? localNote
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                metadataHeader

                if !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(renderedMarkdown(note.content))
                        .font(.body)
                        .lineSpacing(6)
                        .foregroundStyle(.primary)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }

                let images = note.imageAttachments
                if !images.isEmpty {
                    VStack(spacing: 12) {
                        ForEach(images) { img in
                            AuthenticatedImage(path: img.path, contentMode: .fit)
                                .frame(maxWidth: .infinity)
                                .frame(maxHeight: 420)
                                .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                                .onTapGesture {
                                    previewImage = ImagePreviewItem(path: img.path)
                                }
                        }
                    }
                }

                let otherFiles = note.attachments.filter { !$0.isImage }
                if !otherFiles.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("附件")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        ForEach(otherFiles) { file in
                            HStack(spacing: 10) {
                                Image(systemName: "doc.fill")
                                    .foregroundStyle(.secondary)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(file.name)
                                        .font(.subheadline)
                                        .lineLimit(1)
                                    if file.size > 0 {
                                        Text(ByteCountFormatter.string(fromByteCount: Int64(file.size), countStyle: .file))
                                            .font(.caption2)
                                            .foregroundStyle(.secondary)
                                    }
                                }
                                Spacer()
                            }
                            .padding(12)
                            .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                        }
                    }
                }

                if !note.tags.isEmpty {
                    ScrollView(.horizontal, showsIndicators: false) {
                        HStack(spacing: 8) {
                            ForEach(note.tags, id: \.tag.id) { rel in
                                Text("#\(rel.tag.name)")
                                    .font(.caption.weight(.medium))
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 10)
                                    .padding(.vertical, 5)
                                    .background(Color.primary.opacity(0.06), in: Capsule())
                            }
                        }
                    }
                }
            }
            .padding(20)
        }
        .background(Color(uiColor: .systemGroupedBackground))
        .navigationTitle(note.kindTitle)
        .navigationBarTitleDisplayMode(.inline)
        .toolbar {
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    isEditing = true
                } label: {
                    Image(systemName: "pencil")
                }
                .disabled(isMutating)

                Menu {
                    Button {
                        Task {
                            isMutating = true
                            defer { isMutating = false }
                            let current = note
                            if await store.togglePin(current) {
                                localNote = current
                                localNote.isTop = !current.isTop
                                onMutate?()
                            }
                        }
                    } label: {
                        Label(note.isTop ? "取消置顶" : "置顶", systemImage: note.isTop ? "pin.slash" : "pin")
                    }

                    Button {
                        Task {
                            isMutating = true
                            defer { isMutating = false }
                            let current = note
                            if await store.toggleArchive(current) {
                                localNote = current
                                localNote.isArchived = !current.isArchived
                                onMutate?()
                            }
                        }
                    } label: {
                        Label(note.isArchived ? "取消归档" : "归档", systemImage: "archivebox")
                    }

                    Button {
                        UIPasteboard.general.string = note.content
                        store.showToast("已复制全文")
                    } label: {
                        Label("复制全文", systemImage: "doc.on.doc")
                    }

                    Divider()

                    Button(role: .destructive) {
                        showTrashConfirm = true
                    } label: {
                        Label("移入回收站", systemImage: "trash")
                    }
                } label: {
                    Image(systemName: "ellipsis.circle")
                }
                .disabled(isMutating)
            }
        }
        .sheet(isPresented: $isEditing) {
            NoteComposerView(initialKind: note.kind, editingNote: note) { updated in
                if let updated {
                    localNote = updated
                }
                onMutate?()
            }
        }
        .fullScreenCover(item: $previewImage) { item in
            FullscreenImageSheet(path: item.path)
        }
        .confirmationDialog("将此条目移入回收站？", isPresented: $showTrashConfirm, titleVisibility: .visible) {
            Button("移入回收站", role: .destructive) {
                Task {
                    isMutating = true
                    defer { isMutating = false }
                    if await store.trash(note) {
                        onMutate?()
                        dismiss()
                    }
                }
            }
            Button("取消", role: .cancel) {}
        }
    }

    private var metadataHeader: some View {
        HStack(spacing: 8) {
            Label(note.kindTitle, systemImage: note.kindIconName)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(Color.primary.opacity(0.06), in: Capsule())

            Text(note.formattedDateTime)
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Spacer()

            if note.isTop {
                Label("已置顶", systemImage: "pin.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
            if note.isArchived {
                Label("已归档", systemImage: "archivebox.fill")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        }
    }

    private func renderedMarkdown(_ raw: String) -> AttributedString {
        (try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(raw)
    }
}
