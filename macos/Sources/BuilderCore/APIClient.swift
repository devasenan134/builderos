import Foundation

public struct ServerConfig: Equatable, Sendable {
    public var baseURL: URL
    /// Cloudflare Access service token. Sent as CF-Access-Client-Id / -Secret so the app
    /// gets through Access without a browser sign-in. Empty for a local dev server.
    public var accessClientID: String
    public var accessClientSecret: String

    public init(baseURL: URL, accessClientID: String = "", accessClientSecret: String = "") {
        self.baseURL = baseURL
        self.accessClientID = accessClientID
        self.accessClientSecret = accessClientSecret
    }
}

public enum APIError: LocalizedError, Sendable {
    case http(Int, String)
    case accessLogin
    case transport(String)

    public var errorDescription: String? {
        switch self {
        case .http(let code, let msg): "\(msg) (\(code))"
        case .accessLogin: "Cloudflare Access wants a sign-in. Add the service token in Settings."
        case .transport(let msg): msg
        }
    }
}

public final class APIClient: Sendable {
    public let config: ServerConfig
    private let session: URLSession

    public init(config: ServerConfig, session: URLSession = .shared) {
        self.config = config
        self.session = session
    }

    public func state() async throws -> OrgState {
        try await request("GET", "api/state", body: Optional<TaskDraft>.none)
    }

    public func live() async throws -> LiveReport {
        try await request("GET", "api/live", body: Optional<TaskDraft>.none)
    }

    @discardableResult
    public func createTask(_ d: TaskDraft) async throws -> TaskItem { try await request("POST", "api/tasks", body: d) }

    @discardableResult
    public func updateTask(_ id: String, _ d: TaskDraft) async throws -> TaskItem {
        try await request("PATCH", "api/tasks/\(id)", body: d)
    }

    @discardableResult
    public func setStatus(_ id: String, _ status: TaskStatus) async throws -> TaskItem {
        try await request("PATCH", "api/tasks/\(id)", body: ["status": status.rawValue])
    }

    /// The owner's answer: added to the task's notes, and a blocked task can go on.
    public func reply(_ id: String, _ text: String) async throws { try await send("POST", "api/tasks/\(id)/reply", body: JSONEncoder().encode(["text": text])) }

    public func snooze(_ id: String, until day: String) async throws {
        try await send("PATCH", "api/tasks/\(id)", body: JSONEncoder().encode(["snoozed": day]))
    }

    public func archiveTask(_ id: String) async throws { try await send("DELETE", "api/tasks/\(id)", body: nil) }

    @discardableResult
    public func createGoal(_ d: GoalDraft) async throws -> Goal { try await request("POST", "api/goals", body: d) }

    @discardableResult
    public func updateGoal(_ id: String, _ d: GoalDraft) async throws -> Goal {
        try await request("PATCH", "api/goals/\(id)", body: d)
    }

    public func archiveGoal(_ id: String) async throws { try await send("DELETE", "api/goals/\(id)", body: nil) }

    // MARK: - plumbing

    private func request<B: Encodable, T: Decodable>(_ method: String, _ path: String, body: B?) async throws -> T {
        let data = try await send(method, path, body: try body.map { try JSONEncoder().encode($0) })
        return try JSONDecoder().decode(T.self, from: data)
    }

    @discardableResult
    private func send(_ method: String, _ path: String, body: Data?) async throws -> Data {
        var req = URLRequest(url: config.baseURL.appending(path: path), timeoutInterval: 20)
        req.httpMethod = method
        req.setValue("application/json", forHTTPHeaderField: "Accept")
        if let body {
            req.httpBody = body
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        }
        if !config.accessClientID.isEmpty {
            req.setValue(config.accessClientID, forHTTPHeaderField: "CF-Access-Client-Id")
            req.setValue(config.accessClientSecret, forHTTPHeaderField: "CF-Access-Client-Secret")
        }
        let (data, resp): (Data, URLResponse)
        do {
            (data, resp) = try await session.data(for: req)
        } catch {
            throw APIError.transport(error.localizedDescription)
        }
        guard let http = resp as? HTTPURLResponse else { throw APIError.transport("No HTTP response") }
        // Access answers an unauthenticated request with its login page (HTML), sometimes with 200.
        if http.url?.host?.hasSuffix("cloudflareaccess.com") == true
            || (http.value(forHTTPHeaderField: "Content-Type")?.contains("text/html") == true && path.hasPrefix("api/")) {
            throw APIError.accessLogin
        }
        guard (200..<300).contains(http.statusCode) else {
            let detail = (try? JSONSerialization.jsonObject(with: data) as? [String: Any])?["detail"]
            throw APIError.http(http.statusCode, (detail as? String) ?? HTTPURLResponse.localizedString(forStatusCode: http.statusCode))
        }
        return data
    }
}
