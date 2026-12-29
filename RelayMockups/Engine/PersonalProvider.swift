import SwiftUI
import Security

enum EdenService: String, CaseIterable, Codable {
    case standard = "ChatGPT or Apple", claude = "Claude", gemini = "Gemini", custom = "Custom"
    var base: String {
        switch self {
        case .claude: "https://api.anthropic.com/v1"
        case .gemini: "https://generativelanguage.googleapis.com/v1beta/openai"
        default: ""
        }
    }
}

struct ProviderConfig: Codable {
    var service: EdenService = .standard
    var base = ""
    var model = ""
    var allowed = false
    var images = false
    var endpoint: URL? {
        guard let url = URL(string: service == .custom ? base : service.base),
              url.scheme == "https", url.host != nil, url.user == nil, url.password == nil,
              url.query == nil, url.fragment == nil else { return nil }
        return url.appendingPathComponent("chat/completions")
    }
    static func load() -> Self {
        guard let data = UserDefaults.standard.data(forKey: "eden.ai.config"),
              let c = try? JSONDecoder().decode(Self.self, from: data) else { return Self() }
        return c
    }
    func save(key: String) throws {
        guard service == .standard || (endpoint != nil && (!allowed || (!model.isEmpty && (!key.isEmpty || service == .custom || endpoint.flatMap(ProviderCredential.get) != nil)))) else { throw URLError(.badURL) }
        let encoded = try JSONEncoder().encode(self)
        if allowed { try ProviderCredential.set(key, for: endpoint) }
        UserDefaults.standard.set(encoded, forKey: "eden.ai.config")
    }
}

enum ProviderCredential {
    static func query(_ url: URL) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword, kSecAttrService as String: "Eden.personal.provider", kSecAttrAccount as String: url.absoluteString]
    }
    static func set(_ value: String, for url: URL?) throws {
        guard let url, !value.isEmpty else { return }
        let match = query(url)
        let fields: [String:Any] = [kSecValueData as String: Data(value.utf8), kSecAttrAccessible as String: kSecAttrAccessibleWhenUnlockedThisDeviceOnly]
        var status = SecItemUpdate(match as CFDictionary, fields as CFDictionary)
        if status == errSecItemNotFound { status = SecItemAdd(match.merging(fields) { _, b in b } as CFDictionary, nil) }
        guard status == errSecSuccess else { throw URLError(.userAuthenticationRequired) }
    }
    static func get(_ url: URL) -> String? {
        var q = query(url)
        q[kSecReturnData as String] = true
        var value: CFTypeRef?
        guard SecItemCopyMatching(q as CFDictionary, &value) == errSecSuccess, let data = value as? Data else { return nil }
        return String(data: data, encoding: .utf8)
    }
}

final class EdenRejectRedirects: NSObject, URLSessionTaskDelegate {
    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse, newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void) { completionHandler(nil) }
}

@MainActor final class PersonalProvider: ChatTransport {
    let config: ProviderConfig
    init(_ config: ProviderConfig) { self.config = config }
    var model: String? { config.model }
    var label: String { config.service.rawValue + " · " + config.model }
    typealias Object = [String: Any]
    func payload(_ body: Data) throws -> Data {
        guard config.allowed, let source = try JSONSerialization.jsonObject(with: body) as? Object,
              let input = source["input"] as? [Object] else { throw URLError(.badURL) }
        var messages: [Object] = []
        if let instruction = source["instructions"] as? String { messages.append(["role":"system", "content":instruction]) }
        for row in input {
            if let id = row["call_id"] as? String {
                if let output = row["output"] as? String {
                    messages.append(["role":"tool","tool_call_id":id,"content":output])
                } else if let name = row["name"] as? String, let args = row["arguments"] as? String {
                    let call: Object = ["type":"function","id":id,"function":["name":name,"arguments":args]]
                    if let last = messages.last, var calls = last["tool_calls"] as? [Object] {
                        calls.append(call); messages[messages.count-1]["tool_calls"] = calls
                    } else { messages.append(["role":"assistant","tool_calls":[call]]) }
                }
                continue
            }
            guard let role = row["role"] as? String else { continue }
            var content: [Object] = []
            for part in row["content"] as? [Object] ?? [] {
                if let text = part["text"] as? String { content.append(["type":"text","text":text]) }
                if let image = part["image_url"] as? String {
                    guard config.images else { throw URLError(.noPermissionsToReadFile) }
                    content.append(["type":"image_url","image_url":["url":image]])
                }
            }
            if !content.isEmpty { messages.append(["role":role == "developer" ? "system" : role,"content":content]) }
        }
        var result: Object = ["model":config.model,"messages":messages]
        let tools = (source["tools"] as? [Object] ?? []).compactMap { spec -> Object? in
            guard let name = spec["name"] as? String, let schema = spec["parameters"] else { return nil }
            let function: Object = ["name":name,"parameters":schema,"description":spec["description"] as? String ?? ""]
            return ["type":"function","function":function]
        }
        if !tools.isEmpty { result["tools"] = tools }
        return try JSONSerialization.data(withJSONObject: result)
    }
    func runTurn(_ body: Data, onDelta: @escaping @MainActor (String) -> Void) async throws -> ResponseTurn {
        guard let url = config.endpoint, config.allowed else { throw URLError(.badURL) }
        var req = URLRequest(url: url, timeoutInterval: 45)
        req.httpMethod = "POST"
        req.httpBody = try payload(body)
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let key = ProviderCredential.get(url) { req.setValue("Bearer " + key, forHTTPHeaderField: "Authorization") }
        let session = URLSession(configuration: .ephemeral, delegate: EdenRejectRedirects(), delegateQueue: nil)
        defer { session.finishTasksAndInvalidate() }
        let (data, response) = try await session.data(for: req)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let object = try JSONSerialization.jsonObject(with: data) as? Object,
              let message = (object["choices"] as? [Object])?.first?["message"] as? Object else { throw URLError(.badServerResponse) }
        var turn = ResponseTurn()
        turn.text = message["content"] as? String ?? ""
        for call in message["tool_calls"] as? [Object] ?? [] {
            guard let id = call["id"] as? String, let f = call["function"] as? Object,
                  let name = f["name"] as? String, let args = f["arguments"] as? String else { throw URLError(.cannotParseResponse) }
            turn.functionCalls.append(.init(callId: id, name: name, namespace: nil, arguments: args))
            turn.outputItems.append(try JSONSerialization.data(withJSONObject: ["type":"function_call","name":name,"arguments":args,"call_id":id]))
        }
        turn.completed = true
        onDelta(turn.text)
        return turn
    }
}

struct ProviderPage: View {
    @State private var draft = ProviderConfig.load()
    @State private var key = ""
    @State private var status = ""
    var body: some View {
        Form {
            Picker("Provider", selection: $draft.service) {
                ForEach(EdenService.allCases, id: \.self) { Text($0.rawValue).tag($0) }
            }.onChange(of: draft.service) { _, choice in draft = ProviderConfig(service: choice); key = ""; status = "" }
            if draft.service != .standard {
                if draft.service == .custom {
                    TextField("HTTPS base URL including version", text: $draft.base)
                        .onChange(of: draft.base) { _, _ in key = ""; draft.allowed = false; draft.images = false }
                }
                TextField("Model ID", text: $draft.model)
                SecureField("API key", text: $key)
                Toggle("Share relevant diary data with " + draft.service.rawValue, isOn: $draft.allowed)
            } else { Text("Uses the coach selected in Eden settings. Only ChatGPT can receive photos in this mode.") }
            Toggle("Allow sending photos to this provider", isOn: $draft.images)
            Button("Save") {
                do { try draft.save(key: key); key = ""; status = "Saved" }
                catch { status = "Check the provider, model, permissions and key." }
            }
            if !status.isEmpty { Text(status) }
        }.navigationTitle("AI provider").textInputAutocapitalization(.never).autocorrectionDisabled()
    }
}
