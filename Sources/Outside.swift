import Foundation
import Security
import SwiftUI

/// 玩家自己的接口：发出去的只有那一句描述。
/// 网址存在设置里，密钥存在钥匙串里，只发给那个网址，不跟着跳转走。
enum Outside {
    enum Got { case picture(Data), material(Data) }
    enum Trouble: LocalizedError {
        case none, address, refused(Int), answer
        var errorDescription: String? {
            switch self {
            case .none: "先填好网址"
            case .address: "网址要以 https:// 开头"
            case .refused(let n): n == 401 || n == 403 ? "接口不认这个密钥" : "接口回了一个错误（\(n)）"
            case .answer: "接口回的东西里没有图，也没有材质"
            }
        }
    }

    static var address: String {
        get { UserDefaults.standard.string(forKey: "outsideAddress") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "outsideAddress") }
    }
    static var model: String {
        get { UserDefaults.standard.string(forKey: "outsideModel") ?? "" }
        set { UserDefaults.standard.set(newValue, forKey: "outsideModel") }
    }
    static var site: String? { url(address)?.host() }

    static func url(_ s: String) -> URL? {
        guard let u = URL(string: s.trimmingCharacters(in: .whitespacesAndNewlines)), u.scheme?.lowercased() == "https", u.host()?.isEmpty == false, u.user() == nil else { return nil }
        return u
    }

    /// 发出去的东西就这几样
    static func request(_ words: String, to u: URL, model: String, key: String) throws -> URLRequest {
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

    static func fetch(_ words: String) async throws -> Got {
        guard !address.isEmpty else { throw Trouble.none }
        guard let u = url(address) else { throw Trouble.address }
        let d = try await load(request(words, to: u, model: model, key: Vault.key))
        switch try read(d) {
        case .here(let g): return g
        case .there(let next): return try await .picture(load(URLRequest(url: next, timeoutInterval: 120)))      // 图在另一个网址上：去拿，不带密钥
        }
    }

    enum Answer { case here(Got), there(URL) }
    /// 三种回答都认：一张图；一份材质；常见的画图接口那种 {data: [{b64_json 或 url}]}
    static func read(_ d: Data) throws -> Answer {
        guard let j = try? JSONSerialization.jsonObject(with: d) as? [String: Any] else {
            guard (try? Maker.read(d)) != nil else { throw Trouble.answer }
            return .here(.picture(d))
        }
        if j["format"] as? String == "word-material" { return .here(.material(d)) }
        let one = (j["data"] as? [[String: Any]])?.first ?? (j["images"] as? [[String: Any]])?.first ?? j
        for k in ["b64_json", "image", "base64"] {
            guard var s = one[k] as? String else { continue }
            if s.hasPrefix("data:"), let i = s.firstIndex(of: ",") { s = String(s[s.index(after: i)...]) }
            if let b = Data(base64Encoded: s, options: .ignoreUnknownCharacters), (try? Maker.read(b)) != nil { return .here(.picture(b)) }
        }
        if let u = (one["url"] as? String).flatMap(url) { return .there(u) }
        throw Trouble.answer
    }

    private static func load(_ r: URLRequest) async throws -> Data {
        let c = URLSessionConfiguration.ephemeral
        c.httpCookieStorage = nil; c.urlCache = nil
        let s = URLSession(configuration: c, delegate: Stay(), delegateQueue: nil)
        defer { s.finishTasksAndInvalidate() }
        let (bytes, res) = try await s.bytes(for: r)
        let code = (res as? HTTPURLResponse)?.statusCode ?? 0
        guard (200..<300).contains(code) else { throw Trouble.refused(code) }
        guard res.expectedContentLength <= Int64(Parcel.limit) else { throw Parcel.Trouble.big }
        var d = Data()
        for try await b in bytes { d.append(b); if d.count > Parcel.limit { throw Parcel.Trouble.big } }
        return d
    }

    /// 带着密钥的请求不跟着跳到别的网站去
    private final class Stay: NSObject, URLSessionTaskDelegate {
        func urlSession(_ s: URLSession, task: URLSessionTask, willPerformHTTPRedirection r: HTTPURLResponse, newRequest: URLRequest) async -> URLRequest? {
            let old = task.originalRequest
            let held = old?.value(forHTTPHeaderField: "Authorization") != nil
            return newRequest.url?.scheme == "https" && (!held || newRequest.url?.host() == old?.url?.host()) ? newRequest : nil
        }
    }
}

/// 钥匙串里的一把钥匙，只在这部手机上，不进备份
enum Vault {
    private static let base: [CFString: Any] = [kSecClass: kSecClassGenericPassword, kSecAttrService: "com.alicelikeeat.word.outside", kSecAttrAccount: "key"]
    static var key: String {
        get {
            var out: CFTypeRef?
            let q = base.merging([kSecReturnData: true, kSecMatchLimit: kSecMatchLimitOne]) { $1 }
            guard SecItemCopyMatching(q as CFDictionary, &out) == errSecSuccess, let d = out as? Data else { return "" }
            return String(decoding: d, as: UTF8.self)
        }
        set {
            SecItemDelete(base as CFDictionary)
            guard !newValue.isEmpty else { return }
            SecItemAdd(base.merging([kSecValueData: Data(newValue.utf8), kSecAttrAccessible: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]) { $1 } as CFDictionary, nil)
        }
    }
}

struct OutsideForm: View {
    let shop: Workshop
    @Binding var words: String
    @State private var address = Outside.address
    @State private var model = Outside.model
    @State private var key = ""
    @State private var held = !Vault.key.isEmpty

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            field("网址，以 https:// 开头", $address).keyboardType(.URL).accessibilityIdentifier("接口网址")
            SecureField("", text: $key, prompt: prompt(held ? "密钥已存好，要换就填新的" : "密钥，没有就空着")).modifier(Line()).accessibilityIdentifier("接口密钥")
            field("模型名，没有就空着", $model).accessibilityIdentifier("接口模型")
            field("想要什么材质，比如：泛黄的竹纸", $words).accessibilityIdentifier("接口描述")
            HStack {
                if held { Button { Vault.key = ""; held = false } label: { Text("删掉密钥").font(Kit.font(16)).frame(height: 44).contentShape(.rect) }.buttonStyle(Press()) }
                Spacer()
                Button {
                    save()
                    shop.ask(words)
                } label: { Text("去拿").font(Kit.font(20)).foregroundStyle(Kit.red).padding(.horizontal, 16).frame(height: 44).contentShape(.rect) }
                    .buttonStyle(Press()).disabled(words.trimmingCharacters(in: .whitespaces).isEmpty).accessibilityIdentifier("去拿")
            }
            Text("只会发出上面这句描述。密钥存在系统钥匙串里，你写的文章不会发出去。").font(Kit.font(13)).foregroundStyle(Kit.ink.opacity(0.68))
        }
        .onDisappear(perform: save)
    }

    private func save() {
        Outside.address = address.trimmingCharacters(in: .whitespacesAndNewlines); Outside.model = model.trimmingCharacters(in: .whitespacesAndNewlines)
        let k = key.trimmingCharacters(in: .whitespacesAndNewlines)
        if !k.isEmpty { Vault.key = k; key = ""; held = true }
    }
    private func prompt(_ t: String) -> Text { Text(t).foregroundStyle(Kit.ink.opacity(0.55)) }
    private func field(_ t: String, _ b: Binding<String>) -> some View {
        TextField("", text: b, prompt: prompt(t)).modifier(Line())
    }
    struct Line: ViewModifier {
        func body(content: Content) -> some View {
            content.font(Kit.font(18)).textInputAutocapitalization(.never).autocorrectionDisabled()
                .padding(.vertical, 8).overlay(alignment: .bottom) { Rectangle().fill(Kit.ink.opacity(0.3)).frame(height: 0.5) }
        }
    }
}
