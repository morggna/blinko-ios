import Foundation

enum BlinkoAPIError: LocalizedError {
    case invalidURL(String)
    case loginFailed(String)
    case unauthorized
    case serverError(Int, String)
    case decodingFailed
    case network(Error)

    var errorDescription: String? {
        switch self {
        case let .invalidURL(reason):
            return reason
        case let .loginFailed(msg):
            return msg.isEmpty ? "用户名或密码错误" : msg
        case .unauthorized:
            return "登录状态已失效，请重新登录"
        case let .serverError(_, msg):
            return msg.isEmpty ? "服务器请求失败" : msg
        case .decodingFailed:
            return "数据解析失败，请确认服务器版本"
        case let .network(err):
            return err.localizedDescription
        }
    }
}

final class BlinkoAPIClient {
    private let urlSession: URLSession
    private let redirectDelegate = SameOriginRedirectDelegate()

    init() {
        let cfg = URLSessionConfiguration.default
        cfg.timeoutIntervalForRequest = 30
        cfg.timeoutIntervalForResource = 120
        urlSession = URLSession(configuration: cfg, delegate: redirectDelegate, delegateQueue: nil)
    }

    static func normalizeAndValidateBaseURL(_ raw: String) throws -> String {
        var trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            throw BlinkoAPIError.invalidURL("请输入 Blinko 服务器地址")
        }
        if !trimmed.contains("://") {
            trimmed = "https://\(trimmed)"
        }
        while trimmed.hasSuffix("/") {
            trimmed.removeLast()
        }
        guard let comps = URLComponents(string: trimmed) else {
            throw BlinkoAPIError.invalidURL("服务器地址格式不正确")
        }
        guard let scheme = comps.scheme?.lowercased(), scheme == "https" else {
            throw BlinkoAPIError.invalidURL("请使用 HTTPS 服务器地址（如 https://blinko.example.com）")
        }
        guard let host = comps.host, !host.isEmpty else {
            throw BlinkoAPIError.invalidURL("服务器地址缺少有效域名")
        }
        if comps.user != nil || comps.password != nil || comps.query != nil || comps.fragment != nil {
            throw BlinkoAPIError.invalidURL("服务器地址不能包含账号、查询参数或锚点")
        }
        guard let normalized = comps.url?.absoluteString else {
            throw BlinkoAPIError.invalidURL("服务器地址格式不正确")
        }
        return normalized.hasSuffix("/") ? String(normalized.dropLast()) : normalized
    }

    private func makeRequest(
        baseURL: String,
        path: String,
        method: String = "GET",
        token: String? = nil,
        body: Data? = nil,
        contentType: String? = "application/json"
    ) throws -> URLRequest {
        guard let url = URL(string: baseURL + path) else {
            throw BlinkoAPIError.invalidURL("服务器请求地址无效")
        }
        var req = URLRequest(url: url)
        req.httpMethod = method
        if let contentType {
            req.setValue(contentType, forHTTPHeaderField: "Content-Type")
        }
        if let token, !token.isEmpty {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }
        req.httpBody = body
        return req
    }

    private func execute(_ req: URLRequest, isLogin: Bool = false) async throws -> Data {
        let data: Data
        let response: URLResponse
        do {
            (data, response) = try await urlSession.data(for: req)
        } catch is CancellationError {
            throw CancellationError()
        } catch let urlErr as URLError where urlErr.code == .cancelled {
            throw CancellationError()
        } catch {
            throw BlinkoAPIError.network(error)
        }
        guard let http = response as? HTTPURLResponse else {
            throw BlinkoAPIError.serverError(0, "无效的服务器响应")
        }
        if http.statusCode == 401 {
            if isLogin {
                let serverMsg = Self.extractErrorMessage(from: data) ?? ""
                if serverMsg.lowercased().contains("2fa") || serverMsg.lowercased().contains("two-factor") || serverMsg.lowercased().contains("totp") {
                    throw BlinkoAPIError.loginFailed("该账号开启了两步验证（2FA），当前客户端暂不支持 2FA 登录")
                }
                throw BlinkoAPIError.loginFailed(serverMsg.isEmpty ? "用户名或密码错误" : serverMsg)
            }
            throw BlinkoAPIError.unauthorized
        }
        guard (200 ..< 300).contains(http.statusCode) else {
            let msg = Self.extractErrorMessage(from: data) ?? "HTTP \(http.statusCode)"
            throw BlinkoAPIError.serverError(http.statusCode, msg)
        }
        return data
    }

    private static func extractErrorMessage(from data: Data) -> String? {
        if let obj = try? JSONSerialization.jsonObject(with: data) as? [String: Any] {
            if let msg = obj["message"] as? String { return msg }
            if let err = obj["error"] as? [String: Any], let msg = err["message"] as? String { return msg }
            if let err = obj["error"] as? [String: Any],
               let json = err["json"] as? [String: Any],
               let msg = json["message"] as? String { return msg }
        }
        return String(data: data, encoding: .utf8)?.prefix(160).description
    }

    // MARK: - Auth

    func login(baseURL: String, username: String, password: String) async throws -> BlinkoSession {
        let normalized = try Self.normalizeAndValidateBaseURL(baseURL)
        let trimmedUser = username.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedUser.isEmpty, !password.isEmpty else {
            throw BlinkoAPIError.loginFailed("请输入用户名和密码")
        }
        let payload = try JSONSerialization.data(withJSONObject: [
            "name": trimmedUser,
            "password": password,
        ])
        let req = try makeRequest(baseURL: normalized, path: "/api/v1/user/login", method: "POST", body: payload)
        let data = try await execute(req, isLogin: true)
        guard let resp = try? JSONDecoder().decode(BlinkoLoginResponse.self, from: data) else {
            throw BlinkoAPIError.decodingFailed
        }
        return BlinkoSession(
            serverURL: normalized,
            token: resp.token,
            username: resp.name ?? trimmedUser,
            nickname: resp.nickname ?? resp.name ?? trimmedUser,
            role: resp.role ?? "user"
        )
    }

    // MARK: - Notes

    func listNotes(
        session: BlinkoSession,
        type: Int = -1,
        page: Int = 1,
        size: Int = 30,
        isArchived: Bool = false,
        searchText: String = "",
        tagId: Int? = nil
    ) async throws -> [BlinkoNote] {
        var bodyObj: [String: Any] = [
            "page": page,
            "size": size,
            "orderBy": "desc",
            "type": type,
            "isArchived": isArchived,
            "isRecycle": false,
            "searchText": searchText,
        ]
        if let tagId {
            bodyObj["tagId"] = tagId
        }
        let body = try JSONSerialization.data(withJSONObject: bodyObj)
        let req = try makeRequest(
            baseURL: session.serverURL,
            path: "/api/v1/note/list",
            method: "POST",
            token: session.token,
            body: body
        )
        let data = try await execute(req)
        do {
            return try JSONDecoder().decode([BlinkoNote].self, from: data)
        } catch {
            throw BlinkoAPIError.decodingFailed
        }
    }

    func upsertNote(
        session: BlinkoSession,
        id: Int? = nil,
        content: String? = nil,
        type: Int? = nil,
        attachments: [BlinkoAttachment]? = nil,
        isTop: Bool? = nil,
        isArchived: Bool? = nil
    ) async throws -> BlinkoNote? {
        var bodyObj: [String: Any] = [:]
        if let id { bodyObj["id"] = id }
        if let content { bodyObj["content"] = content }
        if let type { bodyObj["type"] = type }
        if let isTop { bodyObj["isTop"] = isTop }
        if let isArchived { bodyObj["isArchived"] = isArchived }
        if let attachments {
            bodyObj["attachments"] = attachments.map {
                [
                    "name": $0.name,
                    "path": $0.path,
                    "size": $0.size,
                    "type": $0.type,
                ]
            }
        }
        let body = try JSONSerialization.data(withJSONObject: bodyObj)
        let req = try makeRequest(
            baseURL: session.serverURL,
            path: "/api/v1/note/upsert",
            method: "POST",
            token: session.token,
            body: body
        )
        let data = try await execute(req)
        return try? JSONDecoder().decode(BlinkoNote.self, from: data)
    }

    func trashNotes(session: BlinkoSession, ids: [Int]) async throws {
        let body = try JSONSerialization.data(withJSONObject: ["ids": ids])
        let req = try makeRequest(
            baseURL: session.serverURL,
            path: "/api/v1/note/batch-trash",
            method: "POST",
            token: session.token,
            body: body
        )
        _ = try await execute(req)
    }

    // MARK: - Tags

    func listTags(session: BlinkoSession) async throws -> [BlinkoTag] {
        let req = try makeRequest(
            baseURL: session.serverURL,
            path: "/api/v1/tags/list",
            method: "GET",
            token: session.token,
            contentType: nil
        )
        let data = try await execute(req)
        do {
            return try JSONDecoder().decode([BlinkoTag].self, from: data)
        } catch {
            throw BlinkoAPIError.decodingFailed
        }
    }

    // MARK: - File Upload

    func uploadImage(session: BlinkoSession, imageData: Data, filename: String = "photo.jpg") async throws -> BlinkoAttachment {
        let safeFilename = filename
            .replacingOccurrences(of: "\"", with: "")
            .replacingOccurrences(of: "\r", with: "")
            .replacingOccurrences(of: "\n", with: "")
        let boundary = "Boundary-\(UUID().uuidString)"
        var body = Data()
        body.append("--\(boundary)\r\n".data(using: .utf8)!)
        body.append("Content-Disposition: form-data; name=\"file\"; filename=\"\(safeFilename.isEmpty ? "photo.jpg" : safeFilename)\"\r\n".data(using: .utf8)!)
        body.append("Content-Type: image/jpeg\r\n\r\n".data(using: .utf8)!)
        body.append(imageData)
        body.append("\r\n--\(boundary)--\r\n".data(using: .utf8)!)

        let req = try makeRequest(
            baseURL: session.serverURL,
            path: "/api/file/upload",
            method: "POST",
            token: session.token,
            body: body,
            contentType: "multipart/form-data; boundary=\(boundary)"
        )
        let data = try await execute(req)
        guard let resp = try? JSONDecoder().decode(BlinkoUploadResponse.self, from: data) else {
            throw BlinkoAPIError.decodingFailed
        }
        return BlinkoAttachment(
            name: resp.fileName,
            path: resp.filePath,
            size: resp.size ?? imageData.count,
            type: resp.type ?? "image/jpeg"
        )
    }

    // MARK: - AI Auto-Tag

    func autoTag(session: BlinkoSession, content: String) async throws -> [String] {
        let body = try JSONSerialization.data(withJSONObject: [
            "json": ["content": content],
        ])
        let req = try makeRequest(
            baseURL: session.serverURL,
            path: "/api/trpc/ai.autoTag",
            method: "POST",
            token: session.token,
            body: body
        )
        let data = try await execute(req)
        guard let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let result = root["result"] as? [String: Any],
              let inner = result["data"] as? [String: Any],
              let arr = inner["json"] as? [String]
        else {
            throw BlinkoAPIError.decodingFailed
        }
        var seen = Set<String>()
        var deduped: [String] = []
        for raw in arr {
            for token in raw.split(whereSeparator: \.isWhitespace).map(String.init) {
                let normalized = token.hasPrefix("#") ? token : "#\(token)"
                guard normalized.count > 1 else { continue }
                let lower = normalized.lowercased()
                if seen.insert(lower).inserted {
                    deduped.append(normalized)
                }
            }
        }
        return deduped
    }
}
