import SwiftUI

struct SettingsView: View {
    @EnvironmentObject private var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var showSignOutConfirm = false
    @State private var isSyncing = false
    @State private var statusBanner: (message: String, isError: Bool)?

    private var appVersion: String {
        let short = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "1.0.0"
        let build = Bundle.main.infoDictionary?["CFBundleVersion"] as? String ?? "1"
        return "\(short) (\(build))"
    }

    var body: some View {
        NavigationStack {
            List {
                if let banner = statusBanner {
                    Section {
                        HStack(spacing: 8) {
                            Image(systemName: banner.isError ? "exclamationmark.circle.fill" : "checkmark.circle.fill")
                                .foregroundStyle(banner.isError ? Color.red : Color.green)
                            Text(banner.message)
                                .font(.footnote)
                        }
                    }
                }

                if let session = store.session {
                    Section("账户与服务器") {
                        HStack {
                            Text("账号")
                            Spacer()
                            Text(session.nickname == session.username ? session.username : "\(session.nickname) (@\(session.username))")
                                .foregroundStyle(.secondary)
                        }
                        HStack {
                            Text("服务器")
                            Spacer()
                            Text(session.serverURL)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                }

                Section("缓存与同步") {
                    Button {
                        Task {
                            isSyncing = true
                            statusBanner = nil
                            let ok = await store.refreshAll(showErrorToast: false)
                            isSyncing = false
                            if ok {
                                statusBanner = ("全部闪念、日记与标签已同步", false)
                            } else {
                                statusBanner = ("同步未完全成功，请检查网络或服务器状态", true)
                            }
                        }
                    } label: {
                        HStack {
                            Label("立即同步全部内容", systemImage: "arrow.clockwise")
                            Spacer()
                            if isSyncing {
                                ProgressView()
                            }
                        }
                    }
                    .disabled(isSyncing)

                    Button {
                        Task {
                            await AuthenticatedImageLoader.shared.clearCache()
                            statusBanner = ("已清除本地图片缓存", false)
                        }
                    } label: {
                        Label("清除图片缓存", systemImage: "trash")
                    }
                }

                Section("关于") {
                    HStack {
                        Text("版本")
                        Spacer()
                        Text(appVersion)
                            .foregroundStyle(.secondary)
                    }
                    HStack {
                        Text("后端兼容")
                        Spacer()
                        Text("Blinko v1.8+ REST / tRPC")
                            .foregroundStyle(.secondary)
                    }
                }

                Section {
                    Button(role: .destructive) {
                        showSignOutConfirm = true
                    } label: {
                        HStack {
                            Spacer()
                            Text("退出登录")
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle("设置")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("完成") {
                        dismiss()
                    }
                }
            }
            .confirmationDialog("确定退出当前账号？", isPresented: $showSignOutConfirm, titleVisibility: .visible) {
                Button("退出登录", role: .destructive) {
                    store.signOut()
                    dismiss()
                }
                Button("取消", role: .cancel) {}
            } message: {
                Text("本地保存的登录凭证与图片缓存将被清除，服务器上的数据不受影响。")
            }
        }
    }
}
