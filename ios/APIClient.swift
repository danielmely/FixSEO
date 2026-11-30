import Foundation

enum APIError: LocalizedError {
    case server(String)
    var errorDescription: String? {
        switch self { case .server(let m): return m }
    }
}

struct APIClient {
    static let baseURL = URL(string: "https://fixseo-production.up.railway.app")!

    private struct ErrorBody: Decodable { let error: String }

    private static func post<T: Decodable>(_ path: String, body: [String: String], timeout: TimeInterval = 90) async throws -> T {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        req.timeoutInterval = timeout

        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "Something went wrong (\(code))"
            throw APIError.server(msg)
        }
        return try JSONDecoder().decode(T.self, from: data)
    }

    static func analyze(url: String) async throws -> ScanResult {
        try await post("analyze", body: ["url": url])
    }

    static func compare(urlA: String, urlB: String) async throws -> CompareResponse {
        try await post("compare", body: ["urlA": urlA, "urlB": urlB])
    }

    static func top() async throws -> TopResponse {
        let (data, response) = try await URLSession.shared.data(from: baseURL.appendingPathComponent("top"))
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw APIError.server("Couldn't load the ranking") }
        return try JSONDecoder().decode(TopResponse.self, from: data)
    }

    /// Starts the fix in the background; poll `fixStatus` for real progress.
    static func startFix(scanId: String, checkId: String, platform: String) async throws -> String {
        let lang = UserDefaults.standard.string(forKey: "appLanguage") ?? "en"
        let job: FixJob = try await post("fix/start", body: ["scanId": scanId, "checkId": checkId, "lang": lang, "platform": platform.isEmpty ? "other" : platform])
        return job.jobId
    }

    static func fixStatus(jobId: String) async throws -> FixStatus {
        var req = URLRequest(url: baseURL.appendingPathComponent("fix/status/\(jobId)"))
        req.timeoutInterval = 20
        let (data, response) = try await URLSession.shared.data(for: req)
        let code = (response as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else {
            let msg = (try? JSONDecoder().decode(ErrorBody.self, from: data))?.error ?? "Something went wrong (\(code))"
            throw APIError.server(msg)
        }
        return try JSONDecoder().decode(FixStatus.self, from: data)
    }

    static func fix(scanId: String, checkId: String) async throws -> FixResult {
        try await post("fix", body: ["scanId": scanId, "checkId": checkId], timeout: 150)
    }
}
