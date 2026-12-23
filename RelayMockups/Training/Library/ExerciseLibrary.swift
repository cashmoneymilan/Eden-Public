import Foundation

struct LibraryExercise: Decodable, Identifiable, Hashable {
    let id: String
    let name: String
    let force: String?
    let level: String
    let mechanic: String?
    let equipment: String?
    let primaryMuscles: [String]
    let secondaryMuscles: [String]
    let category: String
    let instructions: [String]

    var equipmentLabel: String { equipment == "body only" ? "No equipment" : (equipment?.capitalized ?? "Other") }
    var isMobility: Bool { category == "stretching" || category == "cardio" }
    // Conservative: a bench mentioned anywhere in setup excludes this from the No bench filter.
    var needsBench: Bool { ([name] + instructions).contains { $0.localizedCaseInsensitiveContains("bench") } }
}

enum ExerciseMuscles {
    /// Dataset names → SVG classes. All visual remapping lives here.
    static let shapes: [String: String] = [
        "quadriceps": "quadriceps", "shoulders": "shoulders", "abdominals": "abdominals",
        "chest": "chest", "hamstrings": "hamstrings", "triceps": "triceps", "biceps": "biceps",
        "lats": "lats", "middle back": "middle-back", "calves": "calves", "lower back": "lower-back",
        "forearms": "forearms", "glutes": "glutes", "traps": "traps", "adductors": "adductors",
        "neck": "traps", "abductors": "adductors"
    ]
    static let groups: [(name: String, muscles: Set<String>)] = [
        ("Chest", ["chest"]), ("Back", ["lats", "middle back", "lower back", "traps", "neck"]),
        ("Shoulders", ["shoulders"]), ("Arms", ["biceps", "triceps", "forearms"]),
        ("Legs", ["quadriceps", "hamstrings", "glutes", "calves", "adductors", "abductors"]),
        ("Core", ["abdominals"])
    ]
    static let equipment: [(label: String, value: String)] = [
        ("Barbell", "barbell"), ("Dumbbell", "dumbbell"), ("Machine", "machine"), ("Cable", "cable"),
        ("Kettlebell", "kettlebells"), ("Bands", "bands"), ("No equipment", "body only")
    ]
}

/// Static initialization is lazy and happens once. Search text and name lookups are indexed at load time.
final class ExerciseLibrary {
    static let shared = ExerciseLibrary()
    let exercises: [LibraryExercise]
    let writtenCues: [String: [String]]
    let loadError: String?
    private let names: [String: LibraryExercise]
    private let searchText: [String: String]

    static let aliases: [String: String] = [
        "Bench Press": "Barbell Bench Press - Medium Grip", "Back Squat": "Barbell Squat",
        "RDL": "Romanian Deadlift", "Lat Pulldown": "Wide-Grip Lat Pulldown",
        "OHP": "Standing Military Press", "Overhead Press": "Standing Military Press",
        "Deadlift": "Barbell Deadlift", "Front Squat": "Front Barbell Squat",
        "Incline Bench Press": "Barbell Incline Bench Press - Medium Grip",
        "Chest-Supported Row": "Leverage Iso Row", "Seated Cable Row": "Seated Cable Rows",
        "Lateral Raise": "Side Lateral Raise", "Dumbbell Curl": "Dumbbell Bicep Curl",
        "Leg Curl": "Lying Leg Curls", "Leg Extension": "Leg Extensions",
        "Calf Raise": "Standing Calf Raises", "Walking Lunge": "Dumbbell Lunges",
        "Overhead Triceps Extension": "Cable Rope Overhead Triceps Extension",
        "Hip Thrust": "Barbell Hip Thrust", "Pull-up": "Pullups", "Push-up": "Pushups",
        "Dip": "Dips - Chest Version", "Hammer Curl": "Hammer Curls",
        "Bulgarian Split Squat": "Split Squat with Dumbbells", "Machine Chest Press": "Machine Bench Press",
        "Chest Fly": "Butterfly", "Pec Deck": "Butterfly", "Machine Fly": "Butterfly", "Dumbbell Fly": "Dumbbell Flyes",
        "Cable Fly": "Cable Crossover", "Shrug": "Barbell Shrug", "Seated Leg Curl": "Seated Leg Curl",
        "Chest Press": "Leverage Chest Press", "Shoulder Press": "Machine Shoulder (Military) Press"
    ]
    static func normalized(_ text: String) -> String {
        text.folding(options: [.diacriticInsensitive, .caseInsensitive], locale: Locale(identifier: "en_US_POSIX"))
            .unicodeScalars.filter { CharacterSet.alphanumerics.contains($0) }.map(String.init).joined()
    }
    init(bundle: Bundle = .main) {
        var loaded: [LibraryExercise] = []
        var cues: [String: [String]] = [:]
        var loadingError: String?
        do {
            guard let url = bundle.url(forResource: "exercises", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            loaded = try JSONDecoder().decode([LibraryExercise].self, from: Data(contentsOf: url))
            guard let cueURL = bundle.url(forResource: "cues", withExtension: "json") else {
                throw CocoaError(.fileNoSuchFile)
            }
            cues = try JSONDecoder().decode([String: [String]].self, from: Data(contentsOf: cueURL))
        } catch { loadingError = "The exercise library could not be loaded." }
        exercises = loaded.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        writtenCues = cues
        loadError = loadingError
        names = Dictionary(loaded.map { (Self.normalized($0.name), $0) }, uniquingKeysWith: { first, _ in first })
        searchText = Dictionary(uniqueKeysWithValues: loaded.map {
            ($0.id, Self.normalized(([$0.name, $0.equipmentLabel] + $0.primaryMuscles).joined(separator: " ")))
        })
    }
    func match(_ name: String) -> LibraryExercise? {
        if let hit = exactOrAlias(name) { return hit }
        // Strong/Hevy style: "Incline Bench Press (Dumbbell)", "Triceps Pushdown (Cable - Straight Bar)".
        var base = name, hint = ""
        if let open = name.firstIndex(of: "("), let close = name[open...].firstIndex(of: ")") {
            base = String(name[..<open]).trimmingCharacters(in: .whitespaces)
            hint = String(name[name.index(after: open)..<close]).lowercased()
        }
        let equipment = Self.equipment(fromHint: hint)
        if let equipment {
            for candidate in ["\(equipment.prefix) \(base)", "\(base) \(equipment.prefix)"] {
                if let hit = exactOrAlias(candidate), equipment.matches(hit) { return hit }
            }
        }
        if hint.isEmpty == false, let hit = exactOrAlias(base), equipment?.matches(hit) ?? true { return hit }
        // Every word of the base name (singularised) must appear; prefer the right equipment, then the shortest name.
        let words = Self.words(base)
        guard !words.isEmpty else { return nil }
        let candidates = exercises.filter { e in
            let have = Self.words(e.name)
            return words.allSatisfy { have.contains($0) } && (equipment?.matches(e) ?? true)
        }
        return candidates.min { a, b in
            (a.category == "strength" ? 0 : 1, a.name.count) < (b.category == "strength" ? 0 : 1, b.name.count)
        } ?? (hint.isEmpty ? nil : exactOrAlias(base))
    }

    private func exactOrAlias(_ name: String) -> LibraryExercise? {
        let key = Self.normalized(name)
        if let exact = names[key] { return exact }
        guard let alias = Self.aliases.first(where: { Self.normalized($0.key) == key })?.value else { return nil }
        return names[Self.normalized(alias)]
    }

    struct EquipmentHint {
        var prefix: String
        var values: Set<String>
        func matches(_ e: LibraryExercise) -> Bool { values.contains((e.equipment ?? "").lowercased()) }
    }

    static func equipment(fromHint hint: String) -> EquipmentHint? {
        let h = hint.lowercased()
        if h.contains("smith") { return EquipmentHint(prefix: "Smith Machine", values: ["machine"]) }
        if h.contains("dumbbell") { return EquipmentHint(prefix: "Dumbbell", values: ["dumbbell"]) }
        if h.contains("barbell") { return EquipmentHint(prefix: "Barbell", values: ["barbell", "e-z curl bar"]) }
        if h.contains("ez") { return EquipmentHint(prefix: "EZ-Bar", values: ["e-z curl bar", "barbell"]) }
        if h.contains("cable") { return EquipmentHint(prefix: "Cable", values: ["cable"]) }
        if h.contains("machine") || h.contains("lever") { return EquipmentHint(prefix: "Machine", values: ["machine"]) }
        if h.contains("kettlebell") { return EquipmentHint(prefix: "Kettlebell", values: ["kettlebells"]) }
        if h.contains("band") { return EquipmentHint(prefix: "Band", values: ["bands"]) }
        if h.contains("bodyweight") || h.contains("body weight") || h.contains("assisted") {
            return EquipmentHint(prefix: "", values: ["body only", "other", "machine"])
        }
        return nil
    }

    /// Lowercased words with a trailing plural "s" dropped ("curls" ≈ "curl"), filler words removed.
    static func words(_ text: String) -> Set<String> {
        let filler: Set<String> = ["the", "with", "on", "a", "and", "medium", "grip"]
        return Set(text.lowercased().split { !$0.isLetter }.map { w -> String in
            var s = String(w)
            if s.count > 3, s.hasSuffix("s"), !s.hasSuffix("ss") { s.removeLast() }
            if s == "tricep" { s = "tricep" } else if s == "bicep" { s = "bicep" }
            return s
        }.filter { !filler.contains($0) })
    }
    func filter(muscle: String? = nil, equipment: String? = nil, query: String = "") -> [LibraryExercise] {
        let muscleKey = Self.normalized(muscle ?? "")
        let group = ExerciseMuscles.groups.first { Self.normalized($0.name) == muscleKey }?.muscles
        let equipmentKey = Self.normalized(equipment ?? "")
        let equipmentValue = ExerciseMuscles.equipment.first {
            Self.normalized($0.label) == equipmentKey || Self.normalized($0.value) == equipmentKey
        }?.value ?? equipment
        return search(query).filter { e in
            let muscleMatches = muscleKey.isEmpty || muscleKey == "all" || muscleKey == "mobility"
                || e.primaryMuscles.contains { group?.contains($0) ?? (Self.normalized($0) == muscleKey) }
            return (muscleKey == "mobility" ? e.isMobility : !e.isMobility) && muscleMatches
                && (equipmentKey.isEmpty || e.equipment == equipmentValue)
        }
    }

    /// Search every category, including stretches and cardio.
    func search(_ query: String) -> [LibraryExercise] {
        let words = query.split(whereSeparator: \.isWhitespace).map { Self.normalized(String($0)) }
        guard !words.isEmpty else { return exercises }
        let aliasID = match(query)?.id
        return exercises.filter { exercise in
            exercise.id == aliasID || words.allSatisfy { searchText[exercise.id, default: ""].contains($0) }
        }
    }
    enum SwapFilter: String, CaseIterable { case any = "Any", dumbbells = "Dumbbells only", noBench = "No bench" }
    func swaps(for exercise: LibraryExercise, filter: SwapFilter = .any, differentEquipment: Bool = false,
               done: Set<String> = []) -> [LibraryExercise] {
        exercises.filter { e in
            e.id != exercise.id && !e.isMobility && !Set(e.primaryMuscles).isDisjoint(with: exercise.primaryMuscles)
                && (!differentEquipment || e.equipment != exercise.equipment)
                && (filter != .dumbbells || e.equipment == "dumbbell")
                && (filter != .noBench || !e.needsBench)
        }.sorted { a, b in
            if done.contains(a.id) != done.contains(b.id) { return done.contains(a.id) }
            return a.name.localizedStandardCompare(b.name) == .orderedAscending
        }
    }
    func cues(for exercise: LibraryExercise) -> [String] {
        Array((writtenCues[exercise.id] ?? Self.deriveCues(exercise.instructions)).prefix(3))
    }
    static func deriveCues(_ instructions: [String]) -> [String] {
        let boilerplate = ["This will be your starting position.", "Repeat for the recommended amount of repetitions."]
        return instructions.prefix(3).compactMap { step in
            var cleaned = step
            for phrase in boilerplate { cleaned = cleaned.replacingOccurrences(of: phrase, with: "", options: .caseInsensitive) }
            guard let sentence = cleaned.split(whereSeparator: { ".!?".contains($0) }).first else { return nil }
            let words = sentence.split(whereSeparator: { $0.isWhitespace })
            guard !words.isEmpty else { return nil }
            return words.prefix(18).joined(separator: " ") + "."
        }
    }
}

