import SwiftUI

struct SignInView: View {
    @EnvironmentObject private var store: AppStore

    @State private var serverURL = ""
    @State private var username = ""
    @State private var password = ""
    @State private var isSubmitting = false
    @State private var errorText: String?

    private var canSubmit: Bool {
        !isSubmitting
            && !serverURL.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !username.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            && !password.isEmpty
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 28) {
                    VStack(alignment: .leading, spacing: 8) {
                        HStack(spacing: 10) {
                            Image(systemName: "note.text")
                                .font(.system(size: 28, weight: .semibold))
                            Text("Blinko")
                                .font(.system(size: 32, weight: .bold, design: .rounded))
                        }
                        Text("原生闪念备忘与私人日记 · 连接你的自托管 Blinko")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .padding(.top, 44)

                    VStack(spacing: 16) {
                        fieldBlock(title: "服务器地址 (HTTPS)") {
                            TextField("https://blinko.example.com", text: $serverURL)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .keyboardType(.URL)
                        }
                        fieldBlock(title: "用户名") {
                            TextField("输入 Blinko 用户名", text: $username)
                                .textInputAutocapitalization(.never)
                                .autocorrectionDisabled()
                                .textContentType(.username)
                        }
                        fieldBlock(title: "密码") {
                            SecureField("输入密码", text: $password)
                                .textContentType(.password)
                                .submitLabel(.go)
                                .onSubmit(submit)
                        }
                    }

                    if let errorText {
                        Text(errorText)
                            .font(.footnote)
                            .foregroundStyle(.red)
                    }

                    Button(action: submit) {
                        HStack {
                            Spacer()
                            if isSubmitting {
                                ProgressView()
                                    .tint(Color(uiColor: .systemBackground))
                            } else {
                                Text("登录")
                                    .font(.headline)
                            }
                            Spacer()
                        }
                        .frame(height: 50)
                        .background(Color.primary, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .foregroundStyle(Color(uiColor: .systemBackground))
                    }
                    .disabled(!canSubmit)
                    .opacity(canSubmit ? 1 : 0.5)

                    Text("凭证仅保存在本机系统钥匙串中；当前支持常规账号密码登录（不含 2FA 两步验证）。")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
            .background(Color(uiColor: .systemGroupedBackground))
        }
    }

    private func fieldBlock<Content: View>(title: String, @ViewBuilder content: () -> Content) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
            content()
                .padding(.horizontal, 14)
                .frame(height: 46)
                .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 11, style: .continuous))
                .overlay(
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .strokeBorder(Color.primary.opacity(0.08), lineWidth: 1)
                )
        }
    }

    private func submit() {
        guard canSubmit else { return }
        errorText = nil
        do {
            _ = try BlinkoAPIClient.normalizeAndValidateBaseURL(serverURL)
        } catch {
            errorText = error.localizedDescription
            return
        }
        isSubmitting = true
        Task {
            defer { isSubmitting = false }
            do {
                try await store.signIn(serverURL: serverURL, username: username, password: password)
            } catch {
                errorText = error.localizedDescription
            }
        }
    }
}
