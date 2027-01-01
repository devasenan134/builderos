import AppKit
import BuilderCore
import Foundation
import Observation
import Security

/// App state: the latest snapshot from the server, refreshed every 20 seconds.
@MainActor @Observable
final class AppModel {
    var state = OrgState()
    /// Who is working right now. Asked for every few seconds, separately from the files.
    var live = LiveReport()
    let map = MapStage()
    var lastLoaded: Date?
    var error: String?
    var loading = false
    var config: ServerConfig

    private var timer: Timer?
    private var liveLoop: Task<Void, Never>?

    init() {
        config = Settings.load()
    }

    var client: APIClient { APIClient(config: config) }
    var today: String { Self.dayFormatter.string(from: Date()) }

    static let dayFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    func start() {
        Task { await refresh() }
        watchLive()
        timer?.invalidate()
        timer = Timer.scheduledTimer(withTimeInterval: 20, repeats: true) { [weak self] _ in
            Task { @MainActor in await self?.refresh() }
        }
    }

    private func watchLive() {
        liveLoop?.cancel()
        liveLoop = Task { [weak self] in
            var misses = 0
            while !Task.isCancelled {
                guard let self else { return }
                if let r = try? await self.client.live() {
                    misses = 0
                    if r != self.live { self.live = r }
                } else {
                    misses += 1
                    // Old lights are worse than none.
                    if misses == 3, !self.live.sessions.isEmpty { self.live = LiveReport() }
                }
                try? await Task.sleep(for: .seconds(NSApp.isActive ? 4 : 20))
            }
        }
    }

    func refresh() async {
        loading = true
        defer { loading = false }
        do {
            state = try await client.state()
            lastLoaded = Date()
            NSApp.dockTile.badgeLabel = (state.needs?.count).flatMap { $0 > 0 ? "\($0)" : nil }
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }

    /// Run a change, then reload so the view shows what's actually on disk.
    func perform(_ work: @escaping (APIClient) async throws -> Void) async -> String? {
        do {
            try await work(client)
            await refresh()
            return nil
        } catch {
            await refresh()
            return error.localizedDescription
        }
    }

    func move(_ taskID: String, to status: TaskStatus) {
        guard let i = state.tasks.firstIndex(where: { $0.id == taskID }), state.tasks[i].status != status else { return }
        state.tasks[i].status = status   // optimistic
        Task { if let e = await perform({ try await $0.setStatus(taskID, status) }) { error = e } }
    }

    func save(config new: ServerConfig) {
        config = new
        Settings.save(new)
        Task { await refresh() }
    }
}

/// Server URL in UserDefaults; the Access service token in the Keychain.
enum Settings {
    static let defaultURL = URL(string: "http://127.0.0.1:8160")!
    private static let service = "cc.craftingtable.builderos"

    static func load() -> ServerConfig {
        let env = ProcessInfo.processInfo.environment
        let url = env["BUILDEROS_URL"].flatMap(URL.init(string:))
            ?? UserDefaults.standard.string(forKey: "serverURL").flatMap(URL.init(string:)) ?? defaultURL
        // Env overrides are for dev runs and the screenshot harness; normal use reads the Keychain.
        return ServerConfig(baseURL: url,
                            accessClientID: env["BUILDEROS_ACCESS_ID"] ?? Keychain.get(service, "accessClientID") ?? "",
                            accessClientSecret: env["BUILDEROS_ACCESS_SECRET"] ?? Keychain.get(service, "accessClientSecret") ?? "")
    }

    static func save(_ c: ServerConfig) {
        UserDefaults.standard.set(c.baseURL.absoluteString, forKey: "serverURL")
        Keychain.set(service, "accessClientID", c.accessClientID)
        Keychain.set(service, "accessClientSecret", c.accessClientSecret)
    }
}

enum Keychain {
    static func get(_ service: String, _ account: String) -> String? {
        var out: AnyObject?
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account, kSecReturnData as String: true]
        guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return nil }
        return String(data: d, encoding: .utf8)
    }

    static func set(_ service: String, _ account: String, _ value: String) {
        let q: [String: Any] = [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: service,
                                kSecAttrAccount as String: account]
        SecItemDelete(q as CFDictionary)
        guard !value.isEmpty else { return }
        var add = q
        add[kSecValueData as String] = Data(value.utf8)
        SecItemAdd(add as CFDictionary, nil)
    }
}
