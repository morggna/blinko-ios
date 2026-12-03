import SwiftUI

struct NoteCardView: View {
    let note: BlinkoNote
    let style: BlinkoNoteKind
    var onTapImage: ((String) -> Void)?

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            // Header: timestamp + pin badge
            HStack(spacing: 6) {
                Text(style == .note ? note.formattedDayHeader : note.formattedDateTime)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if style == .note {
                    Text("·")
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                    Text(note.formattedDateTime.suffix(5))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }
                if note.knownKind == .todo {
                    Text("待办")
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(Color.primary.opacity(0.06), in: Capsule())
                }
                Spacer()
                if note.isTop {
                    Label("置顶", systemImage: "pin.fill")
                        .labelStyle(.iconOnly)
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }

            // Content
            if style == .note {
                VStack(alignment: .leading, spacing: 6) {
                    Text(note.firstLineTitle)
                        .font(.headline)
                        .foregroundStyle(.primary)
                        .lineLimit(2)
                    if !note.bodyPreview.isEmpty {
                        Text(markdownPreview(note.bodyPreview))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                            .lineSpacing(3)
                            .lineLimit(5)
                    }
                }
            } else {
                if !note.content.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                    Text(markdownPreview(note.content))
                        .font(.body)
                        .foregroundStyle(.primary)
                        .lineSpacing(4)
                        .lineLimit(10)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            // Image thumbnails
            let images = note.imageAttachments
            if !images.isEmpty {
                imageGrid(images)
            }

            // Tags row
            if !note.tags.isEmpty {
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 6) {
                        ForEach(note.tags, id: \.tag.id) { rel in
                            Text("#\(rel.tag.name)")
                                .font(.caption2.weight(.medium))
                                .foregroundStyle(.secondary)
                                .padding(.horizontal, 8)
                                .padding(.vertical, 4)
                                .background(Color.primary.opacity(0.06), in: Capsule())
                        }
                    }
                }
            }
        }
        .padding(16)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 14, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .strokeBorder(Color.primary.opacity(0.05), lineWidth: 1)
        )
    }

    @ViewBuilder
    private func imageGrid(_ images: [BlinkoAttachment]) -> some View {
        if images.count == 1, let first = images.first {
            AuthenticatedImage(path: first.path, contentMode: .fill)
                .frame(maxWidth: .infinity)
                .frame(height: 190)
                .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
                .onTapGesture { onTapImage?(first.path) }
        } else {
            let cols = [GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6), GridItem(.flexible(), spacing: 6)]
            LazyVGrid(columns: cols, spacing: 6) {
                ForEach(images.prefix(6)) { img in
                    AuthenticatedImage(path: img.path, contentMode: .fill)
                        .frame(height: 92)
                        .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .onTapGesture { onTapImage?(img.path) }
                }
            }
        }
    }

    private func markdownPreview(_ raw: String) -> AttributedString {
        (try? AttributedString(
            markdown: raw,
            options: AttributedString.MarkdownParsingOptions(interpretedSyntax: .inlineOnlyPreservingWhitespace)
        )) ?? AttributedString(raw)
    }
}
