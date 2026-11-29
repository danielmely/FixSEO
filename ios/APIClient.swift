import Foundation

enum APIError: LocalizedError {
    case server(String)
    var errorDescription: String? {
        switch self { case .server(let m): return m }
    }
}

struct APIClient {
    // TODO: replace with your Railway URL after deploying the server
    static let baseURL = URL(string: "https://YOUR-APP.up.railway.app")!

    private struct ErrorBody: Decodable { let error: String }

    private static func post<T: Decodable>(_ path: String, body: [String: String]) async throws -> T {
        var req = URLRequest(url: baseURL.appendingPathComponent(path))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONEncoder().encode(body)
        req.timeoutInterval = 60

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

    static func fix(scanId: String, checkId: String) async throws -> FixResult {
        try await post("fix", body: ["scanId": scanId, "checkId": checkId])
    }
}
