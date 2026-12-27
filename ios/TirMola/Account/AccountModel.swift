import Foundation
import Observation
import Security

struct Member: Codable, Equatable, Sendable { let id: String; let name: String; let email: String }

/// Üyelik formunun kontrolü. Mesajlar ne yapılacağını söyler.
enum MemberForm {
    static let minPassword = 10

    static func problem(name: String?, email: String, password: String) -> String? {
        if let name, name.trimmingCharacters(in: .whitespacesAndNewlines).count < 2 { return "Adınızı yazın." }
        let mail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        if mail.isEmpty { return "E-posta adresinizi yazın." }
        if mail.wholeMatch(of: /[^\s@]+@[^\s@]+\.[^\s@]{2,}/) == nil { return "E-posta adresi hatalı görünüyor. Kontrol edin." }
        if password.isEmpty { return "Şifrenizi yazın." }
        if name != nil, password.count < minPassword { return "Şifre en az \(minPassword) karakter olmalı." }
        return nil
    }
}

@Observable @MainActor
final class AccountModel {
    private(set) var member: Member?
    private(set) var isBusy = false
    var errorMessage: String?

    /// Üyelik yalnızca bu nedenlerle istenir; hepsi hesap olmadan çalışamayacak işler.
    enum Prompt: Identifiable, Equatable {
        case save(MapFacility), openSaved, account, sessionExpired

        var id: String { title }
        var symbol: String { self == .account || self == .sessionExpired ? "person.crop.circle" : "bookmark.fill" }
        var title: String {
            switch self {
            case .save: "Durağı kaydetmek için üye olun"
            case .openSaved: "Duraklarınızı kaydedin"
            case .account: "Hesap oluşturun"
            case .sessionExpired: "Yeniden giriş yapın"
            }
        }
        var text: String {
            switch self {
            case .sessionExpired: "Oturumunuzun süresi doldu. Harita ve rota girişsiz de çalışır."
            default: "Kaydettiğiniz duraklar hesabınızda tutulur, telefon değiştirseniz de kaybolmaz. Harita ve rota için üyelik gerekmez."
            }
        }
    }
    var prompt: Prompt? {
        didSet { if let prompt { asked = prompt } }
    }
    var saveError: String?
    private(set) var saved: [MapFacility] = []
    @ObservationIgnored private var asked: Prompt?
    @ObservationIgnored private var openSavedAfterLogin = false

    @ObservationIgnored private(set) var token: String?
    @ObservationIgnored private let base: URL
    private static let memberKey = "member"

    init(base: URL) {
        self.base = base
        let defaults = UserDefaults.standard
        // Anahtar Zinciri uygulama silinse de kalır. Yeni kurulum temiz başlasın.
        if !defaults.bool(forKey: "installed") {
            TokenStore.delete()
            defaults.set(true, forKey: "installed")
        }
        if let saved = TokenStore.read(),
           let data = defaults.data(forKey: Self.memberKey),
           let member = try? JSONDecoder().decode(Member.self, from: data) {
            token = saved
            self.member = member
            self.saved = defaults.data(forKey: "saved").flatMap { try? JSONDecoder().decode([MapFacility].self, from: $0) } ?? []
        }
    }

    func register(name: String, email: String, password: String) async {
        await open(path: "register", body: ["name": name, "email": email, "password": password])
    }

    func login(email: String, password: String) async {
        await open(path: "login", body: ["email": email, "password": password])
    }

    /// Açılışta oturumu doğrular. İnternet yoksa üye içeride kalır; yalnızca sunucu reddederse çıkarılır.
    func refresh() async {
        guard let asked = token else { return }
        switch await send("GET", "v1/saved") {
        case .success(let data):
            guard token == asked, let list = try? JSONDecoder().decode([MapFacility].self, from: data) else { return }
            setSaved(list)
        case .failure(let error):
            if error.status == 401, token == asked { clear() } // misafir olarak devam eder
        }
    }

    // MARK: Kaydedilen duraklar

    /// Üye değilse nedenini anlatan üyelik ekranını açar ve false döner.
    func requireMember(for reason: Prompt) -> Bool {
        if member != nil { return true }
        prompt = reason
        return false
    }

    /// Başka bir sayfa kapanırken açılacaksa kısa süre bekler; iki sayfa aynı anda sunulamaz.
    func askLater(_ reason: Prompt) {
        Task { try? await Task.sleep(for: .milliseconds(600)); prompt = reason }
    }

    func takeOpenSavedRequest() -> Bool { defer { openSavedAfterLogin = false }; return openSavedAfterLogin }

    func isSaved(_ f: MapFacility) -> Bool { saved.contains { $0.id == f.id } }

    /// Ekran hemen değişir; sunucu kabul etmezse geri alınır.
    func toggleSaved(_ f: MapFacility) {
        let removing = isSaved(f), before = saved
        setSaved(removing ? saved.filter { $0.id != f.id } : [f] + saved)
        Task {
            guard case .failure(let error) = await send(removing ? "DELETE" : "PUT", "v1/saved/\(f.id)") else { return }
            if error.status == 401 { clear(); prompt = .sessionExpired; return }
            setSaved(before)
            saveError = error.message
        }
    }

    private func setSaved(_ list: [MapFacility]) {
        saved = list
        UserDefaults.standard.set(try? JSONEncoder().encode(list), forKey: "saved") // internetsiz de görünsün
    }

    private func finishPrompt() async {
        let reason = asked
        asked = nil
        await refresh()
        switch reason {
        case .save(let f): if !isSaved(f) { toggleSaved(f) }
        case .openSaved: openSavedAfterLogin = true
        default: break
        }
    }

    func logout() {
        let request = makeRequest("POST", "v1/auth/logout")
        clear()
        Task { _ = try? await URLSession.shared.data(for: request) }
    }

    func deleteAccount() async -> Bool {
        isBusy = true; errorMessage = nil
        defer { isBusy = false }
        switch await send("DELETE", "v1/me") {
        case .success: clear(); return true
        case .failure(let error): errorMessage = error.message; return false
        }
    }

    // MARK: -

    private struct Failure: Error { let status: Int; let message: String }

    private func open(path: String, body: [String: String]) async {
        guard !isBusy else { return }
        isBusy = true; errorMessage = nil
        defer { isBusy = false }
        struct Session: Decodable { let token: String; let user: Member }
        switch await send("POST", "v1/auth/\(path)", body: body) {
        case .failure(let error): errorMessage = error.message
        case .success(let data):
            guard let session = try? JSONDecoder().decode(Session.self, from: data), TokenStore.save(session.token) else {
                errorMessage = "Giriş tamamlanamadı. Tekrar deneyin."
                return
            }
            UserDefaults.standard.set(try? JSONEncoder().encode(session.user), forKey: Self.memberKey)
            token = session.token
            await finishPrompt()
            member = session.user // sayfa bununla kapanır
        }
    }

    private func makeRequest(_ method: String, _ path: String) -> URLRequest {
        var request = URLRequest(url: base.appendingPathComponent(path), timeoutInterval: 15)
        request.httpMethod = method
        if let token { request.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        return request
    }

    private func send(_ method: String, _ path: String, body: [String: String]? = nil) async -> Result<Data, Failure> {
        var request = makeRequest(method, path)
        if let body {
            request.httpBody = try? JSONEncoder().encode(body)
            request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            let status = (response as? HTTPURLResponse)?.statusCode ?? 0
            if (200..<300).contains(status) { return .success(data) }
            struct Problem: Decodable { let detail: String? }
            let detail = (try? JSONDecoder().decode(Problem.self, from: data))?.detail
            return .failure(Failure(status: status, message: detail ?? "Bir sorun oluştu. Tekrar deneyin."))
        } catch {
            return .failure(Failure(status: 0, message: "Sunucuya ulaşılamadı. İnternet bağlantınızı kontrol edip tekrar deneyin."))
        }
    }

    private func clear() {
        TokenStore.delete()
        UserDefaults.standard.removeObject(forKey: Self.memberKey)
        token = nil; member = nil; saved = []
        UserDefaults.standard.removeObject(forKey: "saved")
    }
}

/// Oturum anahtarı Anahtar Zinciri'nde, yalnızca bu cihazda.
private enum TokenStore {
    private static var query: [CFString: Any] {
        [kSecClass: kSecClassGenericPassword, kSecAttrService: "tirmola.session", kSecAttrAccount: "token"]
    }

    static func save(_ token: String) -> Bool {
        delete()
        var item = query
        item[kSecValueData] = Data(token.utf8)
        item[kSecAttrAccessible] = kSecAttrAccessibleAfterFirstUnlockThisDeviceOnly
        return SecItemAdd(item as CFDictionary, nil) == errSecSuccess
    }

    static func read() -> String? {
        var item = query
        item[kSecReturnData] = true
        var result: CFTypeRef?
        guard SecItemCopyMatching(item as CFDictionary, &result) == errSecSuccess, let data = result as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func delete() { SecItemDelete(query as CFDictionary) }
}
