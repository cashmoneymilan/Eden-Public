import UIKit

/// The second label photo: the front of the package gives the name and brand (a nutrition table never does).
/// With ChatGPT connected, the model reads the front, and also re-reads the nutrition table so the phone's numbers
/// get a second opinion; without it, the biggest text on the front is offered as the name.
/// The model never decides the numbers: it only flags where its reading differs from the phone's.
@MainActor
enum LabelFrontReader {
    struct Reading: Equatable {
        var name: String?
        var brand: String?
        /// Nutrient fields where ChatGPT's reading of the table differs from the phone's (to check by eye).
        var disagreements: [LabelDraft.Field: Double] = [:]
        var source: Source
        enum Source: Equatable { case chatgpt, phone }
    }

    static func read(front: UIImage, table: UIImage?, draft: LabelDraft, transport: ChatTransport?) async -> Reading {
        if let transport, let model = transport.model,
           let reading = try? await askChatGPT(front: front, table: table, draft: draft, transport: transport, model: model) {
            return reading
        }
        let lines = (try? await LabelOCR.recognize(front)) ?? []
        return Reading(name: phoneName(lines), brand: nil, source: .phone)
    }

    /// The longest of the first few lines that reads like words (not a weight, not a claim like "NEW!").
    nonisolated static func phoneName(_ lines: [String]) -> String? {
        let candidates = lines.prefix(6).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { line in
            let letters = line.filter(\.isLetter).count
            return letters >= 3 && Double(letters) / Double(max(line.count, 1)) > 0.6
                && line.range(of: #"\b\d+\s*(g|ml|mL|oz|kg|L)\b"#, options: .regularExpression) == nil
        }
        guard let best = candidates.max(by: { $0.count < $1.count }) else { return nil }
        return BarcodeResult.tidy(best)
    }

    private static func askChatGPT(front: UIImage, table: UIImage?, draft: LabelDraft,
                                   transport: ChatTransport, model: String) async throws -> Reading? {
        guard let frontJPEG = jpeg(front) else { return nil }
        var content: [[String: Any]] = [[
            "type": "input_text",
            "text": """
            Photo 1 is the front of a food package\(table == nil ? "" : "; photo 2 is its nutrition facts table").
            Reply with JSON only: {"name": product name in English as a shopper would say it (no brand), "brand": brand or null\
            \(table == nil ? "" : ", \"per_serving\": {\"serving\": number, \"unit\": \"g\" or \"mL\", \"kcal\": number, \"protein_g\": number, \"carbs_g\": number, \"fat_g\": number}")}.
            Use null for anything you can't read. Don't guess.
            """,
        ], ["type": "input_image", "image_url": "data:image/jpeg;base64," + frontJPEG.base64EncodedString(), "detail": "low"]]
        if let table, let tableJPEG = jpeg(table) {
            content.append(["type": "input_image", "image_url": "data:image/jpeg;base64," + tableJPEG.base64EncodedString(), "detail": "high"])
        }
        let body = ResponsesRequest.body(model: model, input: [["type": "message", "role": "user", "content": content]],
                                         instructions: "You read food packaging for a nutrition app. Output a single JSON object and nothing else.")
        let turn = try await transport.runTurn(body, onDelta: { _ in })
        guard let start = turn.text.firstIndex(of: "{"), let end = turn.text.lastIndex(of: "}"),
              let object = (try? JSONSerialization.jsonObject(with: Data(turn.text[start...end].utf8))) as? [String: Any] else { return nil }
        var reading = Reading(name: (object["name"] as? String).map(BarcodeResult.tidy), brand: object["brand"] as? String,
                              source: .chatgpt)
        if let per = object["per_serving"] as? [String: Any] {
            reading.disagreements = disagreements(per, draft: draft)
        }
        return reading
    }

    /// A second reading only matters where it differs meaningfully (rounding on labels is ±1).
    static func disagreements(_ per: [String: Any], draft: LabelDraft) -> [LabelDraft.Field: Double] {
        var out: [LabelDraft.Field: Double] = [:]
        for (field, key) in [(LabelDraft.Field.serving, "serving"), (.kcal, "kcal"), (.protein, "protein_g"),
                             (.carbs, "carbs_g"), (.fat, "fat_g")] {
            guard let theirs = (per[key] as? NSNumber)?.doubleValue, theirs.isFinite,
                  let ours = LabelDraft.number(draft.values[field] ?? "") else { continue }
            let tolerance = field == .kcal ? 5.0 : 1.0
            if abs(theirs - ours) > tolerance { out[field] = theirs }
        }
        return out
    }

    private static func jpeg(_ image: UIImage) -> Data? {
        let scale = min(1, 1600 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: 0.75)
    }
}
