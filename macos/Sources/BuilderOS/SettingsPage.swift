import AppKit
import BuilderCore
import SwiftUI

/// Checks GitHub Releases, and installs a newer build over this one when asked.
@MainActor @Observable
final class Updater {
    enum Phase: Equatable { case idle, checking, upToDate, available, downloading, failed(String) }
    var phase: Phase = .idle
    var release: GitHubRelease?
    var lastChecked: Date?

    let current = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "dev"
    var hasUpdate: Bool { phase == .available || phase == .downloading }

    func check() async {
        guard phase != .checking, phase != .downloading else { return }
        phase = .checking
        do {
            let r = try await Updates.latest()
            release = r
            lastChecked = Date()
            phase = Updates.isNewer(r.version, than: current) ? .available : .upToDate
        } catch { phase = .failed(error.localizedDescription) }
    }

    func install() async {
        guard let release, phase != .downloading else { return }
        phase = .downloading
        do {
            guard let asset = release.macAsset else { throw Updates.Failure.noMacBuild }
            let (data, resp) = try await URLSession.shared.data(from: asset.url)
            let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else { throw Updates.Failure.badResponse(code) }
            try Updates.verify(data, digest: asset.digest)
            let target = Bundle.main.bundleURL
            try await Task.detached { try Self.replace(target, withZip: data, version: release.version) }.value
            try Self.relaunch(target)
            NSApp.terminate(nil)
        } catch { phase = .failed(error.localizedDescription) }
    }

    struct InstallError: LocalizedError { let errorDescription: String? }

    /// Unpack, check it's the app and version we asked for, then swap it in. The old app stays until the new one is ready.
    nonisolated static func replace(_ target: URL, withZip data: Data, version: String) throws {
        guard target.pathExtension == "app" else { throw InstallError(errorDescription: "Updates work in the installed app, not in a development run.") }
        let fm = FileManager.default
        let dir = try fm.url(for: .itemReplacementDirectory, in: .userDomainMask, appropriateFor: target, create: true)
        defer { try? fm.removeItem(at: dir) }
        let zip = dir.appending(path: "update.zip"), app = dir.appending(path: "BuilderOS.app")
        try data.write(to: zip)
        try run("/usr/bin/ditto", "-x", "-k", zip.path, dir.path)
        try run("/usr/bin/codesign", "--verify", "--deep", "--strict", app.path)
        let info = NSDictionary(contentsOf: app.appending(path: "Contents/Info.plist"))
        guard info?["CFBundleIdentifier"] as? String == "cc.craftingtable.builderos",
              info?["CFBundleShortVersionString"] as? String == version else {
            throw InstallError(errorDescription: "The download isn't BuilderOS \(version), so it wasn't installed.")
        }
        _ = try fm.replaceItemAt(target, withItemAt: app)
    }

    private nonisolated static func run(_ tool: String, _ args: String...) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: tool)
        p.arguments = args
        p.standardError = FileHandle.nullDevice
        try p.run()
        p.waitUntilExit()
        guard p.terminationStatus == 0 else { throw InstallError(errorDescription: "The update couldn't be unpacked or its signature is broken.") }
    }

    private static func relaunch(_ app: URL) throws {
        let p = Process()
        p.executableURL = URL(fileURLWithPath: "/bin/sh")
        // The path is passed as an argument, never pasted into the script.
        p.arguments = ["-c", "while kill -0 \"$1\" 2>/dev/null; do sleep 0.2; done; /usr/bin/open \"$2\"", "sh", "\(getpid())", app.path]
        try p.run()
    }
}

struct SettingsPage: View {
    @Environment(AppModel.self) private var model
    @Environment(Updater.self) private var updater
    @State private var url = ""
    @State private var clientID = ""
    @State private var secret = ""
    @State private var saved = false

    var body: some View {
        VStack(alignment: .leading, spacing: 20) {
            PageTitle(title: "Settings")
            updates
            server
        }
        .frame(maxWidth: 680, alignment: .leading)
        .onAppear {
            url = model.config.baseURL.absoluteString
            clientID = model.config.accessClientID
            secret = model.config.accessClientSecret
        }
    }

    private var updates: some View {
        Card {
            CardHeader(title: "Updates", subtitle: "Version \(updater.current)")
            HStack(spacing: 12) {
                updateStatus
                Spacer()
                if updater.hasUpdate {
                    Button(updater.phase == .downloading ? "Installing…" : "Install and relaunch") { Task { await updater.install() } }
                        .buttonStyle(PrimaryButtonStyle()).disabled(updater.phase == .downloading)
                } else {
                    Button(updater.phase == .checking ? "Checking…" : "Check for updates") { Task { await updater.check() } }
                        .buttonStyle(GhostButtonStyle()).disabled(updater.phase == .checking)
                }
            }
            if updater.hasUpdate, let notes = updater.release?.notes, !notes.isEmpty {
                Text(notes).font(.system(size: 12)).foregroundStyle(Theme.muted).textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true).padding(.top, 14)
            }
            Link("Releases on GitHub", destination: URL(string: "https://github.com/\(Updates.repo)/releases")!)
                .font(.system(size: 12)).foregroundStyle(Theme.accent).padding(.top, 14)
        }
    }

    @ViewBuilder private var updateStatus: some View {
        switch updater.phase {
        case .idle: Text("Not checked yet").foregroundStyle(Theme.muted)
        case .checking: Text("Asking GitHub").foregroundStyle(Theme.muted)
        case .upToDate: Label("You have the latest version", systemImage: "checkmark.circle.fill").foregroundStyle(Theme.green)
        case .available, .downloading: Label("Version \(updater.release?.version ?? "") is available", systemImage: "arrow.down.circle.fill").foregroundStyle(Theme.accent)
        case .failed(let why): Label(why, systemImage: "exclamationmark.triangle.fill").foregroundStyle(Theme.amber)
        }
    }

    private var server: some View {
        Card {
            CardHeader(title: "Server", subtitle: model.error == nil ? "Connected" : "Not connected")
            VStack(alignment: .leading, spacing: 14) {
                Field("Address") { TextField("", text: $url).textFieldStyle(.plain).modifier(InputBox()) }
                Field("Access client ID") { TextField("", text: $clientID).textFieldStyle(.plain).modifier(InputBox()) }
                Field("Access client secret") { SecureField("", text: $secret).textFieldStyle(.plain).modifier(InputBox()) }
                HStack {
                    Text("The secret is kept in your Keychain.").font(.system(size: 12)).foregroundStyle(Theme.muted)
                    Spacer()
                    if saved { Text("Saved").font(.system(size: 12)).foregroundStyle(Theme.green) }
                    Button("Save", action: save).buttonStyle(PrimaryButtonStyle())
                }
            }
        }
    }

    private func save() {
        let clean = { (s: String) in s.trimmingCharacters(in: .whitespacesAndNewlines) }
        guard let u = URL(string: clean(url)), u.scheme != nil else { return }
        model.save(config: ServerConfig(baseURL: u, accessClientID: clean(clientID), accessClientSecret: clean(secret)))
        saved = true
    }
}
