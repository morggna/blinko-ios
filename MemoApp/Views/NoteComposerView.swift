import PhotosUI
import SwiftUI
import UIKit

private struct StagedPhoto: Identifiable {
    let id = UUID()
    let jpegData: Data
    let preview: UIImage
    let filename: String
}

struct NoteComposerView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    let editingNote: BlinkoNote?
    var onSaved: ((BlinkoNote?) -> Void)?

    @State private var selectedKind: BlinkoNoteKind
    @State private var userChangedKind = false
    @State private var content: String
    @State private var existingAttachments: [BlinkoAttachment]
    @State private var uploadedDraftAttachments: [BlinkoAttachment] = []
    @State private var stagedPhotos: [StagedPhoto] = []

    @State private var selectedPhotoItems: [PhotosPickerItem] = []
    @State private var isPreparingPhotos = false
    @State private var isGeneratingTags = false
    @State private var isSaving = false
    @State private var inlineError: String?

    @FocusState private var isEditorFocused: Bool

    init(initialKind: BlinkoNoteKind, editingNote: BlinkoNote? = nil, onSaved: ((BlinkoNote?) -> Void)? = nil) {
        self.editingNote = editingNote
        self.onSaved = onSaved
        _selectedKind = State(initialValue: editingNote?.knownKind ?? initialKind)
        _content = State(initialValue: editingNote?.content ?? "")
        _existingAttachments = State(initialValue: editingNote?.attachments ?? [])
    }

    private var effectiveRawType: Int {
        if let editingNote, editingNote.knownKind == nil, !userChangedKind {
            return editingNote.type
        }
        return selectedKind.rawValue
    }

    private var canSave: Bool {
        let hasText = !content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        return (hasText || !existingAttachments.isEmpty || !uploadedDraftAttachments.isEmpty || !stagedPhotos.isEmpty) && !isSaving && !isPreparingPhotos
    }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                if let inlineError {
                    HStack(spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill")
                            .foregroundStyle(.red)
                        Text(inlineError)
                            .font(.caption)
                            .foregroundStyle(.primary)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        Button {
                            self.inlineError = nil
                        } label: {
                            Image(systemName: "xmark")
                                .font(.caption2.weight(.semibold))
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 9)
                    .background(Color.red.opacity(0.1))
                }

                // Kind segmented selector (supports Blinko, Diary, TODO)
                Picker("类型", selection: $selectedKind) {
                    ForEach(BlinkoNoteKind.allCases) { item in
                        Text(item.title).tag(item)
                    }
                }
                .pickerStyle(.segmented)
                .padding(.horizontal, 16)
                .padding(.top, 10)
                .padding(.bottom, 8)
                .onChange(of: selectedKind) { _, _ in
                    userChangedKind = true
                }

                ZStack(alignment: .topLeading) {
                    TextEditor(text: $content)
                        .focused($isEditorFocused)
                        .font(.body)
                        .lineSpacing(5)
                        .scrollContentBackground(.hidden)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)

                    if content.isEmpty {
                        Text(placeholderText)
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 17)
                            .padding(.vertical, 14)
                            .allowsHitTesting(false)
                    }
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)

                if !existingAttachments.isEmpty || !uploadedDraftAttachments.isEmpty || !stagedPhotos.isEmpty {
                    attachmentsStrip
                }
            }
            .background(Color(uiColor: .systemBackground))
            .safeAreaInset(edge: .bottom) {
                composerToolbar
            }
            .navigationTitle(editingNote == nil ? "新建\(selectedKind.title)" : "编辑\(selectedKind.title)")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("取消") {
                        dismiss()
                    }
                    .disabled(isSaving)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button {
                        Task { await save() }
                    } label: {
                        if isSaving {
                            ProgressView()
                        } else {
                            Text(editingNote == nil ? "发布" : "保存")
                                .fontWeight(.semibold)
                        }
                    }
                    .disabled(!canSave)
                }
            }
            .onAppear {
                if editingNote == nil {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) {
                        isEditorFocused = true
                    }
                }
            }
            .onChange(of: selectedPhotoItems) { _, newItems in
                guard !newItems.isEmpty else { return }
                let items = newItems
                selectedPhotoItems = []
                Task { await stageSelectedPhotos(items) }
            }
        }
    }

    private var placeholderText: String {
        switch selectedKind {
        case .blinko:
            return "记下此刻的闪念，支持 Markdown 与 #标签..."
        case .note:
            return "第一行作为标题，写下今天的日记与想法..."
        case .todo:
            return "记录待办事项，支持 #标签..."
        }
    }

    private var attachmentsStrip: some View {
        VStack(alignment: .leading, spacing: 4) {
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    // Existing server-bound attachments (Blinko upsert does not detach omitted bindings)
                    ForEach(existingAttachments + uploadedDraftAttachments) { att in
                        ZStack(alignment: .bottomLeading) {
                            if att.isImage {
                                AuthenticatedImage(path: att.path, contentMode: .fill)
                                    .frame(width: 76, height: 76)
                                    .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                            } else {
                                VStack(spacing: 4) {
                                    Image(systemName: "doc.fill")
                                        .font(.title3)
                                        .foregroundStyle(.secondary)
                                    Text(att.name)
                                        .font(.caption2)
                                        .lineLimit(1)
                                }
                                .padding(6)
                                .frame(width: 76, height: 76)
                                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                            }

                            Text("已关联")
                                .font(.system(size: 9, weight: .medium))
                                .foregroundStyle(.white)
                                .padding(.horizontal, 5)
                                .padding(.vertical, 2)
                                .background(Color.black.opacity(0.55), in: Capsule())
                                .padding(4)
                        }
                    }

                    // Locally staged photos (only uploaded when Save is tapped)
                    ForEach(stagedPhotos) { photo in
                        ZStack(alignment: .topTrailing) {
                            Image(uiImage: photo.preview)
                                .resizable()
                                .aspectRatio(contentMode: .fill)
                                .frame(width: 76, height: 76)
                                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))

                            Button {
                                stagedPhotos.removeAll { $0.id == photo.id }
                            } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .font(.system(size: 18))
                                    .foregroundStyle(.white, Color.black.opacity(0.65))
                            }
                            .offset(x: 5, y: -5)
                            .disabled(isSaving)
                        }
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
            }
        }
        .background(Color(uiColor: .systemGroupedBackground))
    }

    private var composerToolbar: some View {
        VStack(spacing: 0) {
            Divider()
            HStack(spacing: 16) {
                PhotosPicker(
                    selection: $selectedPhotoItems,
                    maxSelectionCount: 6,
                    matching: .images
                ) {
                    if isPreparingPhotos {
                        ProgressView()
                            .frame(width: 24, height: 24)
                    } else {
                        Image(systemName: "photo.on.rectangle")
                            .font(.system(size: 19))
                            .foregroundStyle(.primary)
                    }
                }
                .disabled(isPreparingPhotos || isSaving)

                Menu {
                    Button("插入 #") {
                        appendText(content.isEmpty || content.hasSuffix(" ") || content.hasSuffix("\n") ? "#" : " #")
                    }
                    if !store.tags.isEmpty {
                        Divider()
                        ForEach(store.tags.prefix(30)) { tag in
                            let path = BlinkoTag.fullPath(for: tag, in: store.tags)
                            Button("#\(path)") {
                                appendTag("#\(path)")
                            }
                        }
                    }
                } label: {
                    Image(systemName: "number")
                        .font(.system(size: 18, weight: .medium))
                        .foregroundStyle(.primary)
                }
                .disabled(isSaving)

                Button {
                    Task { await runAIAutoTag() }
                } label: {
                    HStack(spacing: 4) {
                        if isGeneratingTags {
                            ProgressView()
                                .scaleEffect(0.75)
                        } else {
                            Image(systemName: "sparkles")
                                .font(.system(size: 14, weight: .medium))
                        }
                        Text("AI 标签")
                            .font(.caption.weight(.medium))
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Color.primary.opacity(0.07), in: Capsule())
                    .foregroundStyle(.primary)
                }
                .disabled(isGeneratingTags || isSaving || content.trimmingCharacters(in: .whitespacesAndNewlines).count < 4)
                .opacity(content.trimmingCharacters(in: .whitespacesAndNewlines).count < 4 ? 0.45 : 1)

                Spacer()

                Text("\(content.count) 字")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            .padding(.horizontal, 16)
            .padding(.vertical, 10)
            .background(.bar)
        }
    }

    private func appendText(_ text: String) {
        content += text
    }

    private func existingHashtagTokens() -> Set<String> {
        let tokens = content.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        return Set(tokens.filter { $0.hasPrefix("#") }.map { $0.lowercased() })
    }

    private func appendTag(_ tag: String) {
        let normalized = tag.hasPrefix("#") ? tag : "#\(tag)"
        if existingHashtagTokens().contains(normalized.lowercased()) { return }
        if content.isEmpty || content.hasSuffix(" ") || content.hasSuffix("\n") {
            content += "\(normalized) "
        } else {
            content += " \(normalized) "
        }
    }

    private func stageSelectedPhotos(_ items: [PhotosPickerItem]) async {
        isPreparingPhotos = true
        inlineError = nil
        defer { isPreparingPhotos = false }

        var failedCount = 0
        for (idx, item) in items.enumerated() {
            do {
                guard let rawData = try await item.loadTransferable(type: Data.self),
                      let prepared = Self.prepareJPEG(rawData, maxDimension: 2048, quality: 0.82)
                else {
                    failedCount += 1
                    continue
                }
                let filename = "memo_\(Int(Date().timeIntervalSince1970))_\(idx).jpg"
                stagedPhotos.append(StagedPhoto(jpegData: prepared.data, preview: prepared.preview, filename: filename))
            } catch {
                failedCount += 1
            }
        }
        if failedCount > 0 {
            inlineError = "有 \(failedCount) 张图片格式不受支持或转换失败，已跳过"
        }
    }

    private func runAIAutoTag() async {
        guard let session = store.session else { return }
        let trimmed = content.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 4 else { return }

        isGeneratingTags = true
        inlineError = nil
        defer { isGeneratingTags = false }

        do {
            let suggested = try await store.api.autoTag(session: session, content: trimmed)
            let existing = existingHashtagTokens()
            let newTags = suggested.filter { !existing.contains($0.lowercased()) }
            if newTags.isEmpty {
                inlineError = "AI 未返回新的标签建议"
            } else {
                let suffix = (content.hasSuffix("\n") || content.isEmpty) ? "" : "\n\n"
                content += suffix + newTags.joined(separator: " ")
                UINotificationFeedbackGenerator().notificationOccurred(.success)
            }
        } catch is CancellationError {
            return
        } catch {
            if case BlinkoAPIError.unauthorized = error {
                store.signOut(showMessage: "登录已过期，请重新登录")
                dismiss()
                return
            }
            inlineError = error.localizedDescription
        }
    }

    private func save() async {
        guard canSave, let session = store.session else { return }
        isSaving = true
        inlineError = nil
        defer { isSaving = false }

        do {
            while let photo = stagedPhotos.first {
                let att = try await store.api.uploadImage(
                    session: session,
                    imageData: photo.jpegData,
                    filename: photo.filename
                )
                uploadedDraftAttachments.append(att)
                stagedPhotos.removeFirst()
            }

            let allAttachments = existingAttachments + uploadedDraftAttachments
            let returned = try await store.saveNote(
                id: editingNote?.id,
                content: content,
                rawType: effectiveRawType,
                attachments: allAttachments
            )

            // Build updated snapshot for detail view fallback if server didn't echo full note
            var fallbackUpdated = editingNote
            fallbackUpdated?.content = content
            fallbackUpdated?.type = effectiveRawType
            fallbackUpdated?.attachments = allAttachments

            onSaved?(returned ?? fallbackUpdated)
            dismiss()
        } catch is CancellationError {
            return
        } catch {
            if case BlinkoAPIError.unauthorized = error {
                dismiss()
                return
            }
            inlineError = error.localizedDescription
        }
    }

    private static func prepareJPEG(_ data: Data, maxDimension: CGFloat, quality: CGFloat) -> (data: Data, preview: UIImage)? {
        guard let image = UIImage(data: data) else { return nil }
        let size = image.size
        guard size.width > 0, size.height > 0 else { return nil }
        let maxSide = max(size.width, size.height)
        let targetImage: UIImage
        if maxSide > maxDimension {
            let scale = maxDimension / maxSide
            let targetSize = CGSize(width: floor(size.width * scale), height: floor(size.height * scale))
            let format = UIGraphicsImageRendererFormat()
            format.scale = 1
            let renderer = UIGraphicsImageRenderer(size: targetSize, format: format)
            targetImage = renderer.image { _ in
                image.draw(in: CGRect(origin: .zero, size: targetSize))
            }
        } else {
            targetImage = image
        }
        guard let jpegData = targetImage.jpegData(compressionQuality: quality) else { return nil }
        return (jpegData, targetImage)
    }
}
