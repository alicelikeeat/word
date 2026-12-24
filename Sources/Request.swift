import Foundation
#if canImport(FoundationNetworking)
import FoundationNetworking
#endif

/// 发给玩家接口的那一封：认网址，写信。不碰界面，在哪儿都能测
enum Request {
    static func url(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme?.lowercased() == "https", u.host()?.isEmpty == false, u.user() == nil else { return nil }
        return u
    }

    /// 发出去的东西就这几样
    static func write(_ words: String, to u: URL, model: String, key: String) throws -> URLRequest {
        var r = URLRequest(url: u, timeoutInterval: 180)
        r.httpMethod = "POST"
        r.setValue("application/json", forHTTPHeaderField: "Content-Type")
        r.setValue("image/*, application/json", forHTTPHeaderField: "Accept")
        if !key.isEmpty { r.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        var body: [String: Any] = ["prompt": words]
        if !model.isEmpty { body["model"] = model }
        r.httpBody = try JSONSerialization.data(withJSONObject: body)
        return r
    }
}
