import Foundation

struct ApiError: LocalizedError {
    let status: Int
    let code: String
    let message: String
    var errorDescription: String? { message }
}

enum Api {
    static let base = "https://szerver.vtmk.hu"
    static var token = ""

    @discardableResult
    static func call(_ method: String, _ path: String, body: [String: Any]? = nil, auth: Bool = true) async throws -> Data {
        guard let url = URL(string: base + path) else { throw ApiError(status: 0, code: "bad_url", message: "Invalid address") }
        var req = URLRequest(url: url, timeoutInterval: 30)
        req.httpMethod = method
        if auth && !token.isEmpty { req.setValue("Bearer \(token)", forHTTPHeaderField: "Authorization") }
        if let body = body {
            req.httpBody = try JSONSerialization.data(withJSONObject: body)
            req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        } else if method != "GET" {
            req.httpBody = Data()
        }
        let (data, resp) = try await URLSession.shared.data(for: req)
        let status = (resp as? HTTPURLResponse)?.statusCode ?? 0
        if status < 200 || status >= 300 {
            let obj = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any]
            throw ApiError(status: status, code: obj?["error"] as? String ?? "", message: obj?["message"] as? String ?? "HTTP \(status)")
        }
        return data
    }

    static func fileURL(_ id: String) -> URL? { URL(string: "\(base)/api/files/\(id)?token=\(token)") }
}
