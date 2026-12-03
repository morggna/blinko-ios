import UIKit

final class SameOriginRedirectDelegate: NSObject, URLSessionTaskDelegate {
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest,
        completionHandler: @escaping (URLRequest?) -> Void
    ) {
        guard let originalURL = task.originalRequest?.url,
              let nextURL = request.url,
              let origScheme = originalURL.scheme?.lowercased(),
              let nextScheme = nextURL.scheme?.lowercased(),
              let origHost = originalURL.host?.lowercased(),
              let nextHost = nextURL.host?.lowercased()
        else {
            completionHandler(nil)
            return
        }

        // Reject protocol downgrade or cross-origin redirect to prevent credential/body replay
        let sameOrigin = origScheme == nextScheme
            && origHost == nextHost
            && originalURL.port == nextURL.port
        completionHandler(sameOrigin ? request : nil)
    }
}

actor AuthenticatedImageLoader {
    static let shared = AuthenticatedImageLoader()

    private let cache = NSCache<NSString, UIImage>()
    private var session: URLSession
    private let redirectDelegate = SameOriginRedirectDelegate()
    private var generation: UInt64 = 0

    private init() {
        cache.countLimit = 120
        cache.totalCostLimit = 80 * 1024 * 1024
        session = Self.makeSession(delegate: redirectDelegate)
    }

    private static func makeSession(delegate: URLSessionTaskDelegate) -> URLSession {
        let cfg = URLSessionConfiguration.default
        cfg.urlCache = URLCache(memoryCapacity: 30 * 1024 * 1024, diskCapacity: 120 * 1024 * 1024)
        return URLSession(configuration: cfg, delegate: delegate, delegateQueue: nil)
    }

    func clearCache() {
        generation &+= 1
        cache.removeAllObjects()
        session.configuration.urlCache?.removeAllCachedResponses()
        session.invalidateAndCancel()
        session = Self.makeSession(delegate: redirectDelegate)
    }

    func load(path: String, baseURL: String, token: String) async -> UIImage? {
        let currentGen = generation
        let lowerPath = path.lowercased()
        let fullURLString: String
        if lowerPath.hasPrefix("http://") || lowerPath.hasPrefix("https://") {
            fullURLString = path
        } else if path.hasPrefix("/") {
            fullURLString = "\(baseURL)\(path)"
        } else {
            fullURLString = "\(baseURL)/\(path)"
        }

        let cacheKey = "\(currentGen)|\(fullURLString)" as NSString
        if let cached = cache.object(forKey: cacheKey) {
            return cached
        }
        guard let url = URL(string: fullURLString) else { return nil }
        var req = URLRequest(url: url)
        if let base = URL(string: baseURL),
           url.scheme?.lowercased() == base.scheme?.lowercased(),
           url.host?.lowercased() == base.host?.lowercased(),
           url.port == base.port {
            req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization")
        }

        let activeSession = session
        do {
            let (data, resp) = try await activeSession.data(for: req)
            guard !Task.isCancelled, currentGen == generation else { return nil }
            guard let http = resp as? HTTPURLResponse, (200 ..< 300).contains(http.statusCode) else {
                return nil
            }
            guard let img = UIImage(data: data) else { return nil }
            cache.setObject(img, forKey: cacheKey, cost: data.count)
            return img
        } catch {
            return nil
        }
    }
}
