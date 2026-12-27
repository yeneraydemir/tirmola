import SwiftUI

/// Üye olma ve giriş. Tek ekran, büyük alanlar, hatada ne yapılacağını söyleyen tek cümle.
struct MembershipView: View {
    @Environment(AccountModel.self) private var account
    @State var isLogin: Bool
    let onShowIntro: () -> Void

    @State private var name = ""
    @State private var email = ""
    @State private var password = ""
    @State private var showPassword = false
    @State private var problem: String?
    @FocusState private var focus: Field?
    private enum Field { case name, email, password }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Button { onShowIntro() } label: { Label("Tanıtıma dön", systemImage: "chevron.left") }
                    .font(.body.weight(.semibold)).foregroundStyle(.white).frame(minHeight: 48)

                VStack(alignment: .leading, spacing: 6) {
                    Text(isLogin ? "Tekrar hoş geldiniz" : "Üye olun").font(.system(.largeTitle, weight: .bold).width(.condensed))
                        .accessibilityAddTraits(.isHeader)
                    Text(isLogin ? "E-postanızı ve şifrenizi yazın." : "Harita ve yol tarifi üyelere açıktır.")
                        .font(.title3).foregroundStyle(.white.opacity(0.8))
                }

                if let notice = account.notice {
                    Label(notice, systemImage: "info.circle.fill").font(.body.weight(.semibold)).foregroundStyle(Palette.amber)
                }

                if !isLogin {
                    field("Adınız", .name) {
                        TextField("", text: $name).textContentType(.name).focused($focus, equals: .name)
                            .submitLabel(.next).onSubmit { focus = .email }
                            .accessibilityLabel("Adınız")
                    }
                }
                field("E-posta", .email) {
                    TextField("", text: $email).textContentType(.username).keyboardType(.emailAddress)
                        .textInputAutocapitalization(.never).autocorrectionDisabled().focused($focus, equals: .email)
                        .submitLabel(.next).onSubmit { focus = .password }
                        .accessibilityLabel("E-posta")
                }
                VStack(alignment: .leading, spacing: 6) {
                    field("Şifre", .password) {
                        HStack {
                            Group {
                                if showPassword { TextField("", text: $password) } else { SecureField("", text: $password) }
                            }
                            .textContentType(isLogin ? .password : .newPassword)
                            .textInputAutocapitalization(.never).autocorrectionDisabled()
                            .focused($focus, equals: .password).submitLabel(.go).onSubmit(submit)
                            .accessibilityLabel("Şifre")
                            Button(showPassword ? "Gizle" : "Göster") {
                                showPassword.toggle()
                                Task { focus = .password } // alan değiştiği için klavye kapanmasın
                            }
                                .font(.body.weight(.semibold)).foregroundStyle(Palette.amber).frame(minWidth: 60, minHeight: 48)
                        }
                    }
                    if !isLogin {
                        Text("En az \(MemberForm.minPassword) karakter.").font(.body).foregroundStyle(.white.opacity(0.75))
                    }
                }

                if let message = problem ?? account.errorMessage {
                    Label(message, systemImage: "exclamationmark.triangle.fill")
                        .font(.body.weight(.semibold)).foregroundStyle(Color(red: 1, green: 0.62, blue: 0.55))
                }

                Button(action: submit) {
                    if account.isBusy { ProgressView().tint(Palette.night).controlSize(.large) } else { Text(isLogin ? "Giriş yap" : "Üye ol") }
                }
                .buttonStyle(AmberButton()).disabled(account.isBusy)

                Button(isLogin ? "Üye değilim, üye olacağım" : "Zaten üyeyim") {
                    isLogin.toggle(); problem = nil; account.errorMessage = nil; password = ""
                }
                .font(.title3.weight(.semibold)).foregroundStyle(.white).frame(maxWidth: .infinity, minHeight: 52)
                .disabled(account.isBusy)

                if !isLogin {
                    Text("Adınız ve e-postanız yalnızca hesabınız için kullanılır. Hesabınızı Ayarlar'dan istediğiniz zaman silebilirsiniz.")
                        .font(.subheadline).foregroundStyle(.white.opacity(0.75))
                }
            }
            .foregroundStyle(.white)
            .padding(.horizontal, 24).padding(.bottom, 24)
        }
        .scrollDismissesKeyboard(.interactively)
        .background(Palette.night.ignoresSafeArea())
        .preferredColorScheme(.dark)
        .onDisappear { account.errorMessage = nil }
    }

    private func field(_ title: String, _ id: Field, @ViewBuilder content: () -> some View) -> some View {
        let isFocused = focus == id
        return VStack(alignment: .leading, spacing: 6) {
            Text(title).font(.title3.weight(.semibold)).accessibilityHidden(true)
            content()
                .font(.title3).padding(.horizontal, 16).frame(minHeight: 60)
                .background(.white.opacity(0.10), in: RoundedRectangle(cornerRadius: 14))
                .overlay { RoundedRectangle(cornerRadius: 14).strokeBorder(isFocused ? Palette.amber : .white.opacity(0.35), lineWidth: isFocused ? 2 : 1) }
        }
        // Başlık ve kutunun tamamı dokunulabilir; yalnızca yazı satırı değil.
        .contentShape(Rectangle())
        .onTapGesture { focus = id }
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
