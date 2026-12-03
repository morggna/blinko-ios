import Foundation
import SwiftUI
import UIKit

@MainActor
final class AppStore: ObservableObject {
    @Published var session: BlinkoSession?
    @Published var blinkos: [BlinkoNote] = []
    @Published var diaries: [BlinkoNote] = []
    @Published var tags: [BlinkoTag] = []

    @Published var isLoadingBlinkos = false
    @Published var isLoadingDiaries = false
    @Published var hasMoreBlinkos = true
    @Published var hasMoreDiaries = true

    @Published var toastMessage: String?
    @Published var toastIsError = false

    let api = BlinkoAPIClient()

    private(set) var sessionGeneration: UInt64 = 0
    private var blinkoGen: UInt64 = 0
    private var diaryGen: UInt64 = 0
    private var blinkoPage = 1
    private var diaryPage = 1
    private let pageSize = 25
    private var toastTask: Task<Void, Never>?

    init() {
        session = KeychainStore.load()
    }

    func showToast(_ message: String, isError: Bool = false) {
        toastTask?.cancel()
        toastMessage = message
        toastIsError = isError
        toastTask = Task {
            try? await Task.sleep(nanoseconds: isError ? 3_500_000_000 : 2_200_000_000)
            if !Task.isCancelled {
                withAnimation(.easeOut(duration: 0.2)) {
                    toastMessage = nil
                }
            }
        }
    }

    func handleError(_ error: Error, expectedGeneration: UInt64? = nil, showToastOnRoot: Bool = true) {
        if error is CancellationError { return }
        if let expectedGeneration, expectedGeneration != sessionGeneration { return }
        if case BlinkoAPIError.unauthorized = error {
            signOut(showMessage: "登录已过期，请重新登录")
            return
        }
        if showToastOnRoot {
            showToast(error.localizedDescription, isError: true)
        }
    }

    func signIn(serverURL: String, username: String, password: String) async throws {
        let newSession = try await api.login(baseURL: serverURL, username: username, password: password)
        try KeychainStore.save(newSession)
        sessionGeneration &+= 1
        blinkoGen &+= 1
        diaryGen &+= 1
        await AuthenticatedImageLoader.shared.clearCache()
        blinkos = []
        diaries = []
        tags = []
        blinkoPage = 1
        diaryPage = 1
        hasMoreBlinkos = true
        hasMoreDiaries = true
        isLoadingBlinkos = false
        isLoadingDiaries = false
        session = newSession
    }

    func signOut(showMessage: String? = nil) {
        sessionGeneration &+= 1
        blinkoGen &+= 1
        diaryGen &+= 1
        session = nil
        blinkos = []
        diaries = []
        tags = []
        blinkoPage = 1
        diaryPage = 1
        hasMoreBlinkos = true
        hasMoreDiaries = true
        isLoadingBlinkos = false
        isLoadingDiaries = false

        Task {
            await AuthenticatedImageLoader.shared.clearCache()
        }

        do {
            try KeychainStore.delete()
            if let showMessage {
                showToast(showMessage, isError: true)
            }
        } catch {
            showToast("已退出当前会话，但清除钥匙串失败：\(error.localizedDescription)", isError: true)
        }
    }

    func note(byId id: Int) -> BlinkoNote? {
        blinkos.first { $0.id == id } ?? diaries.first { $0.id == id }
    }

    @discardableResult
    func refreshAll(showErrorToast: Bool = true) async -> Bool {
        async let okBlinko = refreshFeed(.blinko, showErrorToast: showErrorToast)
        async let okDiary = refreshFeed(.note, showErrorToast: showErrorToast)
        async let okTags = refreshTags(showErrorToast: showErrorToast)
        let results = await (okBlinko, okDiary, okTags)
        return results.0 && results.1 && results.2
    }

    @discardableResult
    func refreshFeed(_ kind: BlinkoNoteKind, showErrorToast: Bool = true) async -> Bool {
        guard kind == .blinko || kind == .note else { return true }
        guard let session else { return false }
        let sGen = sessionGeneration
        let fGen: UInt64
        if kind == .blinko {
            blinkoGen &+= 1
            fGen = blinkoGen
            isLoadingBlinkos = true
        } else {
            diaryGen &+= 1
            fGen = diaryGen
            isLoadingDiaries = true
        }

        defer {
            if sGen == sessionGeneration {
                if kind == .blinko, fGen == blinkoGen {
                    isLoadingBlinkos = false
                } else if kind == .note, fGen == diaryGen {
                    isLoadingDiaries = false
                }
            }
        }

        do {
            let items = try await api.listNotes(session: session, type: kind.rawValue, page: 1, size: pageSize)
            guard sGen == sessionGeneration else { return false }
            if kind == .blinko {
                guard fGen == blinkoGen else { return false }
                blinkos = items
                blinkoPage = 1
                hasMoreBlinkos = items.count >= pageSize
            } else {
                guard fGen == diaryGen else { return false }
                diaries = items
                diaryPage = 1
                hasMoreDiaries = items.count >= pageSize
            }
            return true
        } catch {
            handleError(error, expectedGeneration: sGen, showToastOnRoot: showErrorToast)
            return false
        }
    }

    func loadMore(_ kind: BlinkoNoteKind) async {
        guard kind == .blinko || kind == .note else { return }
        guard let session else { return }
        let sGen = sessionGeneration

        if kind == .blinko {
            guard hasMoreBlinkos, !isLoadingBlinkos else { return }
            blinkoGen &+= 1
            let fGen = blinkoGen
            let nextPage = blinkoPage + 1
            isLoadingBlinkos = true
            defer {
                if sGen == sessionGeneration, fGen == blinkoGen {
                    isLoadingBlinkos = false
                }
            }
            do {
                let items = try await api.listNotes(session: session, type: 0, page: nextPage, size: pageSize)
                guard sGen == sessionGeneration, fGen == blinkoGen else { return }
                blinkoPage = nextPage
                let existing = Set(blinkos.map(\.id))
                blinkos.append(contentsOf: items.filter { !existing.contains($0.id) })
                hasMoreBlinkos = items.count >= pageSize
            } catch {
                handleError(error, expectedGeneration: sGen)
            }
        } else {
            guard hasMoreDiaries, !isLoadingDiaries else { return }
            diaryGen &+= 1
            let fGen = diaryGen
            let nextPage = diaryPage + 1
            isLoadingDiaries = true
            defer {
                if sGen == sessionGeneration, fGen == diaryGen {
                    isLoadingDiaries = false
                }
            }
            do {
                let items = try await api.listNotes(session: session, type: 1, page: nextPage, size: pageSize)
                guard sGen == sessionGeneration, fGen == diaryGen else { return }
                diaryPage = nextPage
                let existing = Set(diaries.map(\.id))
                diaries.append(contentsOf: items.filter { !existing.contains($0.id) })
                hasMoreDiaries = items.count >= pageSize
            } catch {
                handleError(error, expectedGeneration: sGen)
            }
        }
    }

    @discardableResult
    func refreshTags(showErrorToast: Bool = false) async -> Bool {
        guard let session else { return false }
        let sGen = sessionGeneration
        do {
            let loaded = try await api.listTags(session: session)
            guard sGen == sessionGeneration else { return false }
            tags = loaded
            return true
        } catch {
            handleError(error, expectedGeneration: sGen, showToastOnRoot: showErrorToast)
            return false
        }
    }

    func saveNote(
        id: Int?,
        content: String,
        rawType: Int,
        attachments: [BlinkoAttachment]
    ) async throws -> BlinkoNote? {
        guard let session else { throw BlinkoAPIError.unauthorized }
        let sGen = sessionGeneration
        do {
            let returned = try await api.upsertNote(
                session: session,
                id: id,
                content: content,
                type: rawType,
                attachments: attachments
            )
            guard sGen == sessionGeneration else { return nil }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            let kindTitle = BlinkoNoteKind(rawValue: rawType)?.title ?? "记录"
            showToast(id == nil ? "已保存\(kindTitle)" : "已更新")
            _ = await refreshAll(showErrorToast: false)
            return returned
        } catch {
            if case BlinkoAPIError.unauthorized = error, sGen == sessionGeneration {
                signOut(showMessage: "登录已过期，请重新登录")
            }
            throw error
        }
    }

    @discardableResult
    func togglePin(_ note: BlinkoNote) async -> Bool {
        guard let session else { return false }
        let sGen = sessionGeneration
        do {
            _ = try await api.upsertNote(session: session, id: note.id, isTop: !note.isTop)
            guard sGen == sessionGeneration else { return false }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showToast(note.isTop ? "已取消置顶" : "已置顶")
            if note.knownKind == .blinko || note.knownKind == .note {
                _ = await refreshFeed(note.kind, showErrorToast: false)
            }
            return true
        } catch {
            handleError(error, expectedGeneration: sGen)
            return false
        }
    }

    @discardableResult
    func toggleArchive(_ note: BlinkoNote) async -> Bool {
        guard let session else { return false }
        let sGen = sessionGeneration
        do {
            _ = try await api.upsertNote(session: session, id: note.id, isArchived: !note.isArchived)
            guard sGen == sessionGeneration else { return false }
            UIImpactFeedbackGenerator(style: .light).impactOccurred()
            showToast(note.isArchived ? "已取消归档" : "已归档")
            if note.knownKind == .blinko || note.knownKind == .note {
                _ = await refreshFeed(note.kind, showErrorToast: false)
            }
            return true
        } catch {
            handleError(error, expectedGeneration: sGen)
            return false
        }
    }

    @discardableResult
    func trash(_ note: BlinkoNote) async -> Bool {
        guard let session else { return false }
        let sGen = sessionGeneration
        do {
            try await api.trashNotes(session: session, ids: [note.id])
            guard sGen == sessionGeneration else { return false }
            UINotificationFeedbackGenerator().notificationOccurred(.success)
            showToast("已移入回收站")
            blinkos.removeAll { $0.id == note.id }
            diaries.removeAll { $0.id == note.id }
            _ = await refreshTags(showErrorToast: false)
            return true
        } catch {
            handleError(error, expectedGeneration: sGen)
            return false
        }
    }
}
