import SwiftUI
import AuthenticationServices

struct PersonalWhoop: View {
    @Environment(AppStore.self) private var store
    @Environment(\.webAuthenticationSession) private var session
    @State private var busy = false
    @State private var message = ""
    var body: some View {
        if let client = Bundle.main.object(forInfoDictionaryKey: "EdenWhoopClient") as? String, !client.isEmpty,
           let raw = Bundle.main.object(forInfoDictionaryKey: "EdenWhoopBroker") as? String,
           let broker = URL(string: raw), broker.scheme == "https", broker.host != nil {
            Button("Import WHOOP recovery") {
                busy = true
                Task {
                    defer { busy = false }
                    do { try await connect(client, broker) }
                    catch { message = "WHOOP import didn’t finish. Check access and retry." }
                }
            }.disabled(busy)
            if !message.isEmpty { Text(message) }
        }
    }
    func connect(_ client: String, _ broker: URL) async throws {
        let state = UUID().uuidString
        var url = URLComponents(string: "https://api.prod.whoop.com/oauth/oauth2/auth")!
        url.queryItems = ["response_type":"code","client_id":client,"scope":"read:recovery read:sleep",
                          "redirect_uri":"edenwhoop://oauth/callback","state":state].map { URLQueryItem(name: $0.key,value: $0.value) }
        let callback = try await session.authenticate(using: url.url!, callbackURLScheme: "edenwhoop")
        guard callback.host == "oauth", callback.path == "/callback",
              let items = URLComponents(url: callback, resolvingAgainstBaseURL: false)?.queryItems,
              items.first(where: { $0.name == "state" })?.value == state,
              let code = items.first(where: { $0.name == "code" })?.value else { throw URLError(.badServerResponse) }
        let net = URLSession(configuration: .ephemeral, delegate: EdenRejectRedirects(), delegateQueue: nil)
        defer { net.finishTasksAndInvalidate() }
        var req = URLRequest(url: broker.appendingPathComponent("exchange"))
        req.httpMethod = "POST"
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        req.httpBody = try JSONSerialization.data(withJSONObject: ["code":code])
        let (data, response) = try await net.data(for: req)
        let token = try JSONDecoder().decode(JSONValue.self, from: data)["access_token"].string
        guard (response as? HTTPURLResponse)?.statusCode == 200, !token.isEmpty else { throw URLError(.badServerResponse) }
        func records(_ route: String) async throws -> [JSONValue] {
            var request = URLRequest(url: URL(string:"https://api.prod.whoop.com/developer/v2/" + route + "?limit=25")!)
            request.setValue("Bearer " + token, forHTTPHeaderField:"Authorization")
            let (d, r) = try await net.data(for: request)
            guard (r as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
            return try JSONDecoder().decode(JSONValue.self, from: d)["records"].array
        }
        let sleeps = try await records("activity/sleep")
        let recoveries = try await records("recovery")
        let scores = Self.matched(sleeps, recoveries)
        guard !scores.isEmpty else { message = "No scored nights available."; return }
        store.whoopScores.merge(scores) { _, new in new }
        store.save()
        message = "Imported \(scores.count) recovery scores"
    }
    static func matched(_ sleeps: [JSONValue], _ records: [JSONValue]) -> [String:Double] {
        var scores: [String:Double] = [:]
        for row in records {
            let id = row["sleep_id"].string
            guard !id.isEmpty, row["score_state"].string == "SCORED",
                  let v = row["score"]["recovery_score"].number, (0...100).contains(v),
                  let sleep = sleeps.first(where: { $0["id"].string == id && !$0["nap"].bool }),
                  let end = LiveMapper.date(sleep["end"].string) else { continue }
            scores[PersonZone.day(end)] = v
        }
        return scores
    }
}
