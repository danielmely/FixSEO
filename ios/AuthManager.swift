import SwiftUI
import AuthenticationServices
import CryptoKit
import Security
import Combine

// MARK: - Keychain (the sign-in session lives here, not in UserDefaults)

enum Keychain {
    private static let service = "com.fixseo.session"

    static func set(_ value: String, for key: String) {
        let data = Data(value.utf8)
        let base: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                   kSecAttrService as String: service,
                                   kSecAttrAccount as String: key]
        SecItemDelete(base as CFDictionary)
        var add = base
        add[kSecValueData as String] = data
        add[kSecAttrAccessible as String] = kSecAttrAccessibleAfterFirstUnlock
        SecItemAdd(add as CFDictionary, nil)
    }

    static func get(_ key: String) -> String? {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key,
                                kSecReturnData as String: true,
                                kSecMatchLimit as String: kSecMatchLimitOne]
        var out: AnyObject?
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func remove(_ key: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword,
                                kSecAttrService as String: service,
                                kSecAttrAccount as String: key]
        SecItemDelete(q as CFDictionary)
    }
}

// MARK: - What gets saved to your account

struct CloudData: Codable {
    var history: [ScanRecord] = []
    var sites: [String] = []
    var hidden: [String] = []
    var alerts: [AlertItem] = []
    var fixes: [String: SavedFix] = [:]
    var platforms: [String: String] = [:]
    var displayName: String = ""
    var language: String = "en"
    var saveHistory: Bool = true
    var autoSave: Bool = false
    var weekly: Bool = true
    var notify: Bool = true
    var night: Bool = false

    init(history: [ScanRecord] = [], sites: [String] = [], hidden: [String] = [], alerts: [AlertItem] = [],
         fixes: [String: SavedFix] = [:], platforms: [String: String] = [:], displayName: String = "",
         language: String = "en", saveHistory: Bool = true, autoSave: Bool = false, weekly: Bool = true,
         notify: Bool = true, night: Bool = false) {
        self.history = history; self.sites = sites; self.hidden = hidden; self.alerts = alerts
        self.fixes = fixes; self.platforms = platforms; self.displayName = displayName
        self.language = language; self.saveHistory = saveHistory; self.autoSave = autoSave
        self.weekly = weekly; self.notify = notify; self.night = night
    }

    // Tolerant decoding: data saved by an older version of the app may be missing newer fields.
    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        history = try c.decodeIfPresent([ScanRecord].self, forKey: .history) ?? []
        sites = try c.decodeIfPresent([String].self, forKey: .sites) ?? []
        hidden = try c.decodeIfPresent([String].self, forKey: .hidden) ?? []
        alerts = try c.decodeIfPresent([AlertItem].self, forKey: .alerts) ?? []
        fixes = try c.decodeIfPresent([String: SavedFix].self, forKey: .fixes) ?? [:]
        platforms = try c.decodeIfPresent([String: String].self, forKey: .platforms) ?? [:]
        displayName = try c.decodeIfPresent(String.self, forKey: .displayName) ?? ""
        language = try c.decodeIfPresent(String.self, forKey: .language) ?? "en"
        saveHistory = try c.decodeIfPresent(Bool.self, forKey: .saveHistory) ?? true
        autoSave = try c.decodeIfPresent(Bool.self, forKey: .autoSave) ?? false
        weekly = try c.decodeIfPresent(Bool.self, forKey: .weekly) ?? true
        notify = try c.decodeIfPresent(Bool.self, forKey: .notify) ?? true
        night = try c.decodeIfPresent(Bool.self, forKey: .night) ?? false
    }
}

private struct SessionResponse: Decodable {
    let session: String
    let hasData: Bool
}
private struct SyncResponse: Decodable {
    let data: CloudData?
    let updatedAt: Double?
}
private struct ErrorBody: Decodable { let error: String }

// MARK: - Sign in with Apple + cloud sync

@MainActor
final class AuthManager: ObservableObject {
    static let shared = AuthManager()

    @Published private(set) var isSignedIn: Bool
    @Published var status: String?
    @Published var busy = false

    private var rawNonce = ""
    private var syncReady = false
    private var uploadTask: Task<Void, Never>?
    private var observer: AnyCancellable?
    private let defaults = UserDefaults.standard

    private var session: String? { Keychain.get("session") }

    private static let encoder: JSONEncoder = {
        let e = JSONEncoder(); e.dateEncodingStrategy = .iso8601; return e
    }()
    private static let decoder: JSONDecoder = {
        let d = JSONDecoder(); d.dateDecodingStrategy = .iso8601; return d
    }()

    init() {
        isSignedIn = Keychain.get("session") != nil
        // Any saved change (history, settings, fixes) schedules an upload a few seconds later.
        observer = NotificationCenter.default.publisher(for: UserDefaults.didChangeNotification)
            .debounce(for: .seconds(4), scheduler: DispatchQueue.main)
            .sink { [weak self] _ in self?.scheduleUpload() }
        if isSignedIn { Task { await pullAndMerge() } }
    }

    // MARK: Sign in

    func prepare(_ request: ASAuthorizationAppleIDRequest) {
        rawNonce = Self.randomNonce()
        request.requestedScopes = [.email]
        request.nonce = Self.sha256(rawNonce)
    }

    func handle(_ result: Result<ASAuthorization, Error>) async {
        switch result {
        case .failure(let error):
            if (error as? ASAuthorizationError)?.code != .canceled {
                status = "Sign in didn't work. Please try again."
            }
        case .success(let auth):
            guard let cred = auth.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = cred.identityToken,
                  let token = String(data: tokenData, encoding: .utf8) else {
                status = "Sign in didn't work. Please try again."
                return
            }
            busy = true
            defer { busy = false }
            do {
                let body = try JSONSerialization.data(withJSONObject: ["identityToken": token, "nonce": rawNonce])
                let (data, code) = try await request("auth/apple", method: "POST", body: body, authorized: false)
                guard (200..<300).contains(code) else { throw APIError.server(Self.message(data, code)) }
                let s = try JSONDecoder().decode(SessionResponse.self, from: data)
                Keychain.set(s.session, for: "session")
                isSignedIn = true
                status = nil
                await pullAndMerge()
            } catch {
                status = error.localizedDescription
            }
        }
    }

    func signOut() {
        Keychain.remove("session")
        isSignedIn = false
        syncReady = false
        uploadTask?.cancel()
        status = nil
    }

    /// Deletes the account and its cloud copy. Data on this device stays.
    func deleteAccount() async {
        busy = true
        defer { busy = false }
        do {
            let (data, code) = try await request("account", method: "DELETE", body: nil, authorized: true)
            guard (200..<300).contains(code) else { throw APIError.server(Self.message(data, code)) }
            signOut()
            status = "Your account and cloud data were deleted. Data on this device was kept."
        } catch {
            status = error.localizedDescription
        }
    }

    // MARK: Sync

    /// Downloads your saved data, merges it with this device, then uploads the combined result.
    func pullAndMerge() async {
        guard isSignedIn else { return }
        do {
            let (data, code) = try await request("sync", method: "GET", body: nil, authorized: true)
            if code == 401 || code == 404 { signOut(); status = "Please sign in again."; return }
            guard (200..<300).contains(code) else { throw APIError.server(Self.message(data, code)) }
            let r = try Self.decoder.decode(SyncResponse.self, from: data)
            if let remote = r.data { merge(remote) }
            syncReady = true
            await upload()
        } catch {
            status = "Couldn't sync right now. We'll try again later."
        }
    }

    private func scheduleUpload() {
        guard isSignedIn, syncReady else { return }
        uploadTask?.cancel()
        uploadTask = Task { await upload() }
    }

    private func upload() async {
        guard isSignedIn, syncReady else { return }
        do {
            let body = try Self.encoder.encode(["data": snapshot()])
            let (data, code) = try await request("sync", method: "PUT", body: body, authorized: true)
            if code == 401 { signOut(); status = "Please sign in again." }
            else if !(200..<300).contains(code) { status = Self.message(data, code) }
        } catch { /* offline: the next change will try again */ }
    }

    private func snapshot() -> CloudData {
        let h = HistoryStore.shared
        return CloudData(history: h.history, sites: h.sites, hidden: h.hiddenFromRecent, alerts: h.alerts,
                         fixes: FixStore.exportAll(), platforms: h.platforms,
                         displayName: defaults.string(forKey: "displayName") ?? "",
                         language: defaults.string(forKey: "appLanguage") ?? "en",
                         saveHistory: defaults.object(forKey: "saveHistory") as? Bool ?? true,
                         autoSave: defaults.bool(forKey: "autoSave"),
                         weekly: defaults.object(forKey: "weeklyCheckups") as? Bool ?? true,
                         notify: defaults.object(forKey: "notifyChanges") as? Bool ?? true,
                         night: defaults.bool(forKey: "isNightMode"))
    }

    /// Combines cloud data with this device: nothing is lost on either side.
    private func merge(_ remote: CloudData) {
        let h = HistoryStore.shared
        var seen = Set(h.history.map { $0.id })
        var all = h.history
        for r in remote.history where !seen.contains(r.id) { all.append(r); seen.insert(r.id) }
        h.history = Array(all.sorted { $0.date > $1.date }.prefix(200))
        for s in remote.sites where !h.sites.contains(s) { h.sites.append(s) }
        for s in remote.hidden where !h.hiddenFromRecent.contains(s) { h.hiddenFromRecent.append(s) }
        var ids = Set(h.alerts.map { $0.id })
        var al = h.alerts
        for a in remote.alerts where !ids.contains(a.id) { al.append(a); ids.insert(a.id) }
        h.alerts = Array(al.sorted { $0.date > $1.date }.prefix(50))
        FixStore.merge(remote.fixes)
        for (k, v) in remote.platforms where h.platforms[k] == nil { h.platforms[k] = v }
        // Settings: the account's saved settings win, so a new device looks like your old one.
        defaults.set(remote.displayName, forKey: "displayName")
        defaults.set(remote.language, forKey: "appLanguage")
        defaults.set(remote.saveHistory, forKey: "saveHistory")
        defaults.set(remote.autoSave, forKey: "autoSave")
        defaults.set(remote.weekly, forKey: "weeklyCheckups")
        defaults.set(remote.notify, forKey: "notifyChanges")
        defaults.set(remote.night, forKey: "isNightMode")
    }

    // MARK: Networking helpers

    private func request(_ path: String, method: String, body: Data?, authorized: Bool) async throws -> (Data, Int) {
        var req = URLRequest(url: APIClient.baseURL.appendingPathComponent(path))
        req.httpMethod = method
        req.timeoutInterval = 30
        if let body { req.httpBody = body; req.setValue("application/json", forHTTPHeaderField: "Content-Type") }
        if authorized, let s = session { req.setValue("Bearer \(s)", forHTTPHeaderField: "Authorization") }
        let (data, response) = try await URLSession.shared.data(for: req)
        return (data, (response as? HTTPURLResponse)?.statusCode ?? 0)
    }

    private static func message(_ data: Data, _ code: Int) -> String {
        (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "Something went wrong (\(code))"
    }

    private static func randomNonce() -> String {
        var bytes = [UInt8](repeating: 0, count: 32)
        _ = SecRandomCopyBytes(kSecRandomDefault, bytes.count, &bytes)
        return bytes.map { String(format: "%02x", $0) }.joined()
    }

    private static func sha256(_ s: String) -> String {
        SHA256.hash(data: Data(s.utf8)).map { String(format: "%02x", $0) }.joined()
    }
}
