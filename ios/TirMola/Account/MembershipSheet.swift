import SwiftUI

/// Üyelik yalnızca hesap gerektiren bir özellik kullanılınca açılır ve nedenini söyler. Her zaman kapatılabilir.
struct MembershipSheet: View {
    @Environment(AccountModel.self) private var account
    @Environment(\.dismiss) private var dismiss
    let reason: AccountModel.Prompt

    @State private var isLogin = false
    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var problem: String?
    @FocusState private var focus: Field?
    private enum Field { case name, email, password }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 24) {
                    VStack(alignment: .leading, spacing: 8) {
                        Image(systemName: reason.symbol).font(.system(size: 30, weight: .semibold)).foregroundStyle(Color.accentColor)
                            .padding(.bottom, 4).accessibilityHidden(true)
                        Text(isLogin ? "Giriş yapın" : reason.title).font(.title.weight(.bold)).accessibilityAddTraits(.isHeader)
                        Text(reason.text).font(.body).foregroundStyle(.secondary)
                    }

                    VStack(spacing: 0) {
                        if !isLogin {
                            row(.name) {
                                TextField("Adınız", text: $name).textContentType(.name).submitLabel(.next)
                                    .focused($focus, equals: .name).onSubmit { focus = .email }
                            }
                            Divider().padding(.leading, 18)
                        }
                        row(.email) {
                            TextField("E-posta", text: $email).textContentType(.username).keyboardType(.emailAddress)
                                .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.next)
                                .focused($focus, equals: .email).onSubmit { focus = .password }
                        }
                        Divider().padding(.leading, 18)
                        row(.password) {
                            Group {
                                if showPassword { TextField("Şifre", text: $password) } else { SecureField("Şifre", text: $password) }
                            }
                            .textContentType(isLogin ? .password : .newPassword)
                            .textInputAutocapitalization(.never).autocorrectionDisabled().submitLabel(.go)
                            .focused($focus, equals: .password).onSubmit(submit)
                            Button {
                                showPassword.toggle()
                                Task { focus = .password } // alan değiştiği için klavye kapanmasın
                            } label: {
                                Image(systemName: showPassword ? "eye.slash" : "eye").foregroundStyle(Color(uiColor: .secondaryLabel)).frame(width: 44, height: 44)
                            }
                            .accessibilityLabel(showPassword ? "Şifreyi gizle" : "Şifreyi göster")
                        }
                    }
                    .background(Color(uiColor: .secondarySystemGroupedBackground), in: RoundedRectangle(cornerRadius: 18, style: .continuous))

                    if let message = problem ?? account.errorMessage {
                        Label(message, systemImage: "exclamationmark.circle.fill").font(.callout.weight(.medium)).foregroundStyle(.red)
                    } else if !isLogin {
                        Text("Şifre en az \(MemberForm.minPassword) karakter olmalı.").font(.footnote).foregroundStyle(.secondary)
                    }

                    VStack(spacing: 10) {
                        Button(action: submit) {
                            if account.isBusy { ProgressView().tint(.white) } else { Text(isLogin ? "E-posta ile giriş yap" : "E-posta ile üye ol") }
                        }
                        .buttonStyle(PrimaryButton()).disabled(account.isBusy)
                        Button(isLogin ? "Hesabım yok, üye ol" : "Zaten üyeyim, giriş yap") {
                            withAnimation { isLogin.toggle() }
                            problem = nil; account.errorMessage = nil; password = ""
                        }
                        .font(.body.weight(.medium)).frame(maxWidth: .infinity, minHeight: 48).disabled(account.isBusy)
                    }

                    if !isLogin {
                        Text("Adınız ve e-postanız yalnızca hesabınız için kullanılır. Hesabınızı Ayarlar'dan silebilirsiniz.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                }
                .padding(.horizontal, 24).padding(.bottom, 24)
            }
            .scrollDismissesKeyboard(.interactively)
            .background(Color(uiColor: .systemGroupedBackground))
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button("Şimdi değil") { dismiss() } } }
        }
        .onChange(of: account.member) { _, member in if member != nil { dismiss() } }
        .onDisappear { account.errorMessage = nil }
    }

    private func row(_ id: Field, @ViewBuilder content: () -> some View) -> some View {
        HStack { content() }
            .font(.body).padding(.leading, 18).padding(.trailing, 8).frame(minHeight: 56)
            .contentShape(Rectangle()).onTapGesture { focus = id }
    }

    private func submit() {
        account.errorMessage = nil
        problem = MemberForm.problem(name: isLogin ? nil : name, email: email, password: password)
        guard problem == nil else { return }
        focus = nil
        Task {
            if isLogin { await account.login(email: email, password: password) }
            else { await account.register(name: name, email: email, password: password) }
        }
    }
}

/// Üyenin kaydettiği duraklar.
struct SavedStopsView: View {
    @Environment(AppModel.self) private var model
    @Environment(AccountModel.self) private var account
    @Environment(\.dismiss) private var dismiss
    let onSelect: (MapFacility) -> Void

    var body: some View {
        NavigationStack {
            Group {
                if account.saved.isEmpty {
                    ContentUnavailableView("Henüz kayıtlı durak yok", systemImage: "bookmark",
                                           description: Text("Haritada bir durağa dokunup Kaydet'e basın."))
                } else {
                    List {
                        ForEach(account.saved) { f in
                            Button { dismiss(); onSelect(f) } label: {
                                HStack(spacing: 14) {
                                    CategoryIcon(category: f.category)
                                    VStack(alignment: .leading, spacing: 2) {
                                        Text(f.title).font(.headline).foregroundStyle(Color(uiColor: .label))
                                        if let d = model.detail(of: f, at: f.coordinate) { Text(d).font(.subheadline).foregroundStyle(Color(uiColor: .secondaryLabel)) }
                                    }
                                }
                                .frame(minHeight: 52)
                            }
                        }
                        .onDelete { offsets in
                            for f in offsets.map({ account.saved[$0] }) { account.toggleSaved(f) }
                        }
                    }
                }
            }
            .navigationTitle("Kaydettiklerim").navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Bitti") { dismiss() } } }
        }
    }
}
