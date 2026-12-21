import Foundation

struct ApiError: LocalizedError {
    let status: Int
    let code: String
    let message: String
    var errorDescription: String? { message }
}

enum Api {
    static var base = ""
    static var token = ""

    /// A beírt címből teljes URL: séma nélkül IP-címnél http, egyébként https.
    static func normalize(_ input: String) -> String {
        var s = input.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.hasSuffix("/") { s.removeLast() }
        if s.isEmpty { return s }
        if !s.contains("://") {
            let isIp = s.range(of: #"^\d{1,3}(\.\d{1,3}){3}(:\d+)?(/.*)?$"#, options: .regularExpression) != nil
            s = (isIp ? "http://" : "https://") + s
        }
        return s
    }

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
