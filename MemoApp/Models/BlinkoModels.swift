import Foundation

enum BlinkoNoteKind: Int, Codable, CaseIterable, Identifiable, Hashable {
    case blinko = 0 // 闪念（备忘录）
    case note = 1   // 笔记（日记）
    case todo = 2   // 待办

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .blinko: return "闪念"
        case .note: return "日记"
        case .todo: return "待办"
        }
    }

    var iconName: String {
        switch self {
        case .blinko: return "bolt.fill"
        case .note: return "book.closed.fill"
        case .todo: return "checkmark.circle.fill"
        }
    }
}

struct BlinkoSession: Codable, Equatable {
    let serverURL: String
    let token: String
    let username: String
    let nickname: String
    let role: String
}

struct BlinkoLoginResponse: Decodable {
    let id: Int?
    let name: String?
    let nickname: String?
    let role: String?
    let token: String
}

struct BlinkoAttachment: Codable, Identifiable, Equatable, Hashable {
    let localID: UUID
    let serverID: Int?
    let name: String
    let path: String
    let size: Int
    let type: String

    var id: String {
        if let serverID {
            return "srv-\(serverID)"
        }
        return "loc-\(localID.uuidString)"
    }

    enum CodingKeys: String, CodingKey {
        case serverID = "id"
        case name, path, size, type
    }

    init(serverID: Int? = nil, name: String, path: String, size: Int, type: String) {
        self.localID = UUID()
        self.serverID = serverID
        self.name = name
        self.path = path
        self.size = size
        self.type = type
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        localID = UUID()
        serverID = try? c.decode(Int.self, forKey: .serverID)
        name = (try? c.decode(String.self, forKey: .name)) ?? "file"
        path = (try? c.decode(String.self, forKey: .path)) ?? ""
        type = (try? c.decode(String.self, forKey: .type)) ?? "application/octet-stream"
        if let intSize = try? c.decode(Int.self, forKey: .size) {
            size = intSize
        } else if let strSize = try? c.decode(String.self, forKey: .size), let parsed = Int(strSize) {
            size = parsed
        } else {
            size = 0
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encodeIfPresent(serverID, forKey: .serverID)
        try c.encode(name, forKey: .name)
        try c.encode(path, forKey: .path)
        try c.encode(size, forKey: .size)
        try c.encode(type, forKey: .type)
    }

    var isImage: Bool {
        let lowerType = type.lowercased()
        if lowerType.hasPrefix("image/") { return true }
        let lowerPath = path.lowercased()
        return lowerPath.hasSuffix(".png")
            || lowerPath.hasSuffix(".jpg")
            || lowerPath.hasSuffix(".jpeg")
            || lowerPath.hasSuffix(".webp")
            || lowerPath.hasSuffix(".gif")
            || lowerPath.hasSuffix(".heic")
    }
}

struct BlinkoTag: Codable, Identifiable, Equatable, Hashable {
    let id: Int
    let name: String
    let icon: String?
    let parent: Int?

    var displayName: String {
        if let icon, !icon.isEmpty {
            return "\(icon) \(name)"
        }
        return name
    }

    static func fullPath(for tag: BlinkoTag, in allTags: [BlinkoTag]) -> String {
        let byId = Dictionary(uniqueKeysWithValues: allTags.map { ($0.id, $0) })
        var segments: [String] = [tag.name]
        var visited: Set<Int> = [tag.id]
        var currentParent = tag.parent
        while let pid = currentParent, let parentTag = byId[pid], !visited.contains(pid) {
            visited.insert(pid)
            segments.append(parentTag.name)
            currentParent = parentTag.parent
        }
        return segments.reversed().joined(separator: "/")
    }
}

struct BlinkoTagRelation: Codable, Equatable, Hashable {
    let tag: BlinkoTag
}

struct BlinkoNote: Codable, Identifiable, Equatable, Hashable {
    let id: Int
    var type: Int
    var content: String
    var isArchived: Bool
    var isRecycle: Bool
    var isTop: Bool
    let createdAt: String
    let updatedAt: String
    var attachments: [BlinkoAttachment]
    var tags: [BlinkoTagRelation]

    enum CodingKeys: String, CodingKey {
        case id, type, content, isArchived, isRecycle, isTop, createdAt, updatedAt, attachments, tags
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        id = try c.decode(Int.self, forKey: .id)
        type = (try? c.decode(Int.self, forKey: .type)) ?? 0
        content = (try? c.decode(String.self, forKey: .content)) ?? ""
        isArchived = (try? c.decode(Bool.self, forKey: .isArchived)) ?? false
        isRecycle = (try? c.decode(Bool.self, forKey: .isRecycle)) ?? false
        isTop = (try? c.decode(Bool.self, forKey: .isTop)) ?? false
        createdAt = (try? c.decode(String.self, forKey: .createdAt)) ?? ""
        updatedAt = (try? c.decode(String.self, forKey: .updatedAt)) ?? ""
        attachments = (try? c.decode([BlinkoAttachment].self, forKey: .attachments)) ?? []
        tags = (try? c.decode([BlinkoTagRelation].self, forKey: .tags)) ?? []
    }

    var knownKind: BlinkoNoteKind? {
        BlinkoNoteKind(rawValue: type)
    }

    var kind: BlinkoNoteKind {
        knownKind ?? .blinko
    }

    var kindTitle: String {
        knownKind?.title ?? "记录"
    }

    var kindIconName: String {
        knownKind?.iconName ?? "doc.text.fill"
    }

    var createdDate: Date? {
        BlinkoDateParser.parse(createdAt)
    }

    var formattedDateTime: String {
        guard let date = createdDate else { return String(createdAt.prefix(16)) }
        return BlinkoDateParser.displayDateTime.string(from: date)
    }

    var formattedDayHeader: String {
        guard let date = createdDate else { return "" }
        return BlinkoDateParser.dayHeader.string(from: date)
    }

    var imageAttachments: [BlinkoAttachment] {
        attachments.filter(\.isImage)
    }

    var firstLineTitle: String {
        let lines = content
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard let first = lines.first else {
            return imageAttachments.isEmpty ? "无标题" : "图片记录"
        }
        return first.replacingOccurrences(of: #"^#+\s*"#, with: "", options: .regularExpression)
    }

    var bodyPreview: String {
        let lines = content
            .split(whereSeparator: \.isNewline)
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        if lines.count <= 1 { return "" }
        return lines.dropFirst().joined(separator: "\n")
    }
}

struct BlinkoUploadResponse: Decodable {
    let filePath: String
    let fileName: String
    let type: String?
    let size: Int?
}

enum BlinkoDateParser {
    private static let isoWithFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        return f
    }()

    private static let isoNoFrac: ISO8601DateFormatter = {
        let f = ISO8601DateFormatter()
        f.formatOptions = [.withInternetDateTime]
        return f
    }()

    static let displayDateTime: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "yyyy-MM-dd HH:mm"
        return f
    }()

    static let dayHeader: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "zh_CN")
        f.dateFormat = "M月d日 EEEE"
        return f
    }()

    static func parse(_ raw: String) -> Date? {
        isoWithFrac.date(from: raw) ?? isoNoFrac.date(from: raw)
    }
}
