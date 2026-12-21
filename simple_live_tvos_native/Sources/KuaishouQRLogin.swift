import Foundation

actor KuaishouQRLogin {
    private let sid = "kuaishou.live.web"
    private let host = "https://id.kuaishou.com"
    private var token = ""
    private var signature = ""
    private var scanned = false
    private var cookies: [String: String] = [:]
    private let session = URLSession(configuration: .ephemeral, delegate: KuaishouQRRedirectGuard(), delegateQueue: nil)

    func start() async throws -> LoginChallenge {
        cookies.removeAll()
        scanned = false
        let (data, _) = try await form(host + "/rest/c/infra/ks/qr/start", fields: ["sid": sid])
        guard data.integer("result") == 1 else { throw LiveProviderError.invalidResponse }
        token = data.text("qrLoginToken")
        signature = data.text("qrLoginSignature")
        let raw = data.text("imageData").components(separatedBy: ",").last ?? ""
        guard !token.isEmpty, !signature.isEmpty, let image = Data(base64Encoded: raw), !image.isEmpty,
              let url = URL(string: host) else { throw LiveProviderError.invalidResponse }
        return LoginChallenge(url: url, key: token, expiration: Date().addingTimeInterval(180), imageData: image)
    }

    func poll(_ challenge: LoginChallenge) async throws -> LoginResult {
        guard challenge.key == token, challenge.expiration > Date() else { throw LiveProviderError.authenticationRequired }
        let path = scanned ? "acceptResult" : "scanResult"
        let (data, _) = try await form(host + "/rest/c/infra/ks/qr/" + path, fields: ["sid": sid, "qrLoginToken": token, "qrLoginSignature": signature], timeout: 75)
        guard data.integer("result") == 1 else { throw LiveProviderError.authenticationRequired }
        if !scanned { scanned = true; return .scanned }
        let qrToken = data.text("qrToken")
        guard !qrToken.isEmpty else { throw LiveProviderError.invalidResponse }
        let (callback, _) = try await form(host + "/pass/kuaishou/login/qr/callback", fields: ["qrToken": qrToken, "sid": sid])
        if cookies["passToken"] == nil, !callback.text("passToken").isEmpty { cookies["passToken"] = callback.text("passToken") }
        guard cookies["passToken"] != nil else { throw LiveProviderError.authenticationRequired }
        _ = try await request(URLRequest(url: URL(string: "https://live.kuaishou.com/")!))
        let (credentials, _) = try await form(host + "/pass/kuaishou/login/passToken", fields: ["sid": sid])
        guard credentials.integer("result") == 1 else { throw LiveProviderError.authenticationRequired }
        let auth = [credentials.text("authToken"), credentials.text(sid + ".at")].first { !$0.isEmpty } ?? ""
        let address = credentials.text("stsUrl").isEmpty ? "https://live.kuaishou.com/rest/infra/sts" : credentials.text("stsUrl")
        guard !auth.isEmpty, var url = URLComponents(string: address), url.scheme == "https", url.host == "live.kuaishou.com" else { throw LiveProviderError.invalidResponse }
        url.queryItems = (url.queryItems ?? []) + [URLQueryItem(name: "authToken", value: auth), URLQueryItem(name: "sid", value: sid)]
        let (sts, _) = try await form(url.url!.absoluteString, fields: [:])
        let name = sid + "_st"
        if cookies[name] == nil, !sts.text(name).isEmpty { cookies[name] = sts.text(name) }
        guard cookies[name] != nil else { throw LiveProviderError.authenticationRequired }
        return .authorized(cookies.sorted { $0.key < $1.key }.map { "\($0.key)=\($0.value)" }.joined(separator: "; "))
    }

    private func form(_ address: String, fields: [String: String], timeout: TimeInterval = 15) async throws -> (JSONObject, HTTPURLResponse) {
        guard let url = URL(string: address) else { throw LiveProviderError.invalidResponse }
        var req = URLRequest(url: url, timeoutInterval: timeout)
        req.httpMethod = "POST"
        req.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var components = URLComponents()
        components.queryItems = fields.map { URLQueryItem(name: $0.key, value: $0.value) }
        req.httpBody = Data((components.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").utf8)
        let (bytes, response) = try await request(req)
        guard response.statusCode == 200 else { throw LiveProviderError.invalidResponse }
        return (try JSONObject.decode(bytes), response)
    }

    private func request(_ request: URLRequest) async throws -> (Data, HTTPURLResponse) {
        var req = request
        req.setValue("https://live.kuaishou.com/", forHTTPHeaderField: "Referer")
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

private final class KuaishouQRRedirectGuard: NSObject, URLSessionTaskDelegate {
    func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping (URLRequest?) -> Void) { completionHandler(nil) }
}
