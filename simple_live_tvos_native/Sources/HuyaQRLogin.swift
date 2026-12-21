import CryptoKit
import Foundation

/// Isolated cookie jar for the Huya UDB QR flow.
actor HuyaQRLogin {
    private var cookies: [String: String] = [:]
    private let host = "https://udblgn.huya.com"
    private let behavior = "%7B%22user_action%22%3A%5B%5D%2C%22enterTime%22%3A0%7D"
    private let session = URLSession(configuration: .ephemeral, delegate: HuyaQRRedirectGuard(), delegateQueue: nil)

    func start() async throws -> LoginChallenge {
        cookies.removeAll()
        let payload = try await post("/qrLgn/getQrId", uri: "70001", data: ["behavior": behavior, "type": "", "domainList": "", "page": "https://www.huya.com/"])
        let id = payload.text("qrId")
        guard !id.isEmpty else { throw LiveProviderError.invalidResponse }
        var url = URLComponents(string: host + "/qrLgn/getQrImg")!
        url.queryItems = [URLQueryItem(name: "k", value: id), URLQueryItem(name: "appId", value: "5002")]
        let (data, _) = try await request(URLRequest(url: url.url!))
        guard data.starts(with: [0x89, 0x50, 0x4e, 0x47]) else { throw LiveProviderError.invalidResponse }
        return LoginChallenge(url: url.url!, key: id, expiration: Date().addingTimeInterval(180), imageData: data)
    }

    func poll(_ challenge: LoginChallenge) async throws -> LoginResult {
        guard challenge.expiration > Date() else { throw LiveProviderError.authenticationRequired }
        let data = try await post("/qrLgn/tryQrLogin", uri: "70003", data: ["qrId": challenge.key, "remember": 1, "domainList": "", "behavior": behavior, "page": "https://www.huya.com/"])
        switch data.integer("stage") {
        case 0, 4: return .waiting
        case 1, 10: return .scanned
        case 2, 3:
            var url = URLComponents(string: "https://l.huya.com/udb_web/udbport2.php")!
            url.queryItems = [URLQueryItem(name: "m", value: "HuyaLogin"), URLQueryItem(name: "do", value: "huyaCallback"), URLQueryItem(name: "loginTime", value: data.text("loginTime")), URLQueryItem(name: "sign", value: data.text("sign"))]
            var current = url.url!
            for _ in 0..<6 {
                let (_, response) = try await request(URLRequest(url: current))
                guard (200..<400).contains(response.statusCode) else { throw LiveProviderError.authenticationRequired }
                guard (300..<400).contains(response.statusCode), let location = response.value(forHTTPHeaderField: "Location"), let next = URL(string: location, relativeTo: current)?.absoluteURL else { break }
                guard next.scheme == "https", let host = next.host?.lowercased(), host == "huya.com" || host.hasSuffix(".huya.com") else { throw LiveProviderError.invalidResponse }
                current = next
            }
            guard ["udb_uid", "udb_biztoken", "udb_cred", "yyuid", "udb_passport"].contains(where: { cookies[$0] != nil }) else { throw LiveProviderError.authenticationRequired }
            return .authorized(cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
        default: throw LiveProviderError.authenticationRequired
        }
    }

    private func post(_ path: String, uri: String, data: [String: Any]) async throws -> JSONObject {
        let guid = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let requestID = UUID().uuidString.replacingOccurrences(of: "-", with: "").lowercased()
        let context = "\(uri)-\(guid)--\(guid)"
        let signature = Insecure.MD5.hash(data: Data("5002_2.6_bfd434f70d40433c6b57a781dbcee91a".utf8)).map { String(format: "%02x", $0) }.joined()
        var req = URLRequest(url: URL(string: host + path)!)
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        for (key, value) in ["lcid": "2052", "uri": uri, "reqid": requestID, "context": context] { req.setValue(value, forHTTPHeaderField: key) }
        req.httpBody = try JSONSerialization.data(withJSONObject: ["url": host + path, "method": "post", "uri": uri, "version": "2.6", "context": context, "appId": "5002", "appSign": signature, "authId": "", "sdid": "", "lcid": 2052, "byPass": 3, "requestId": requestID, "data": data])
        let (bytes, response) = try await request(req)
        guard response.statusCode == 200 else { throw LiveProviderError.invalidResponse }
        let json = try JSONObject.decode(bytes)
        guard json.integer("returnCode") == 0 else { throw LiveProviderError.invalidResponse }
        return json["data"]
    }

    private func request(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var req = request
        req.setValue("https://www.huya.com/", forHTTPHeaderField: "Referer")
        req.setValue("Mozilla/5.0", forHTTPHeaderField: "User-Agent")
        req.setValue(cookies.map { "\($0.key)=\($0.value)" }.joined(separator: "; "), forHTTPHeaderField: "Cookie")
        let (data, raw) = try await session.data(for: req)
        guard let response = raw as? HTTPURLResponse, let url = response.url else { throw LiveProviderError.invalidResponse }
        let headers = response.allHeaderFields.reduce(into: [String: String]()) { result, pair in
            if let key = pair.key as? String, let value = pair.value as? String { result[key] = value }
        }
        for cookie in HTTPCookie.cookies(withResponseHeaderFields: headers, for: url) where !cookie.value.isEmpty { cookies[cookie.name] = cookie.value }
        return (data, response)
    }
}

private final class HuyaQRRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
