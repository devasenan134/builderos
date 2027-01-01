import CryptoKit
import Foundation

/// A GitHub release, as returned by /repos/{owner}/{repo}/releases/latest.
public struct GitHubRelease: Decodable, Equatable, Sendable {
    public struct Asset: Decodable, Equatable, Sendable {
        public let name: String
        public let url: URL
        /// "sha256:<hex>", computed by GitHub.
        public let digest: String?
        enum CodingKeys: String, CodingKey { case name, digest, url = "browser_download_url" }
    }

    public let tag: String
    public let notes: String?
    public let page: URL
    public let assets: [Asset]
    enum CodingKeys: String, CodingKey { case assets, tag = "tag_name", notes = "body", page = "html_url" }

    public var version: String { tag.hasPrefix("v") ? String(tag.dropFirst()) : tag }
    public var macAsset: Asset? { assets.first { $0.name.hasSuffix("-mac.zip") } }
}

public enum Updates {
    public static let repo = "devasenan134/builderos"

    public enum Failure: LocalizedError, Equatable {
        case noRelease, badResponse(Int), noMacBuild, checksum
        public var errorDescription: String? {
            switch self {
            case .noRelease: "No release has been published on GitHub yet."
            case .badResponse(let code): "GitHub answered with an error (\(code)). Try again later."
            case .noMacBuild: "This release has no Mac build."
            case .checksum: "The download doesn't match GitHub's checksum, so it wasn't installed."
            }
        }
    }

    public static func latest(session: URLSession = .shared) async throws -> GitHubRelease {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases/latest")!, timeoutInterval: 20)
        req.cachePolicy = .reloadIgnoringLocalCacheData
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        let (data, resp) = try await session.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if code == 404 { throw Failure.noRelease }
        guard code == 200 else { throw Failure.badResponse(code) }
        return try JSONDecoder().decode(GitHubRelease.self, from: data)
    }

    /// Compares dotted versions by number: 0.10.0 is newer than 0.9.1.
    public static func isNewer(_ a: String, than b: String) -> Bool {
        let x = a.split(separator: ".").map { Int($0) ?? 0 }, y = b.split(separator: ".").map { Int($0) ?? 0 }
        for i in 0..<max(x.count, y.count) {
            let l = i < x.count ? x[i] : 0, r = i < y.count ? y[i] : 0
            if l != r { return l > r }
        }
        return false
    }

    /// A missing digest is a failure: nothing unverified gets installed.
    public static func verify(_ data: Data, digest: String?) throws {
        let hex = SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
        guard digest?.lowercased() == "sha256:\(hex)" else { throw Failure.checksum }
    }
}
