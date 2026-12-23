import SwiftUI

/// What a finished workout did, compared only with logged history.
struct WorkoutSummary: Identifiable {
    var id: UUID { workout.id }
    var workout: Workout
    var saved: Bool
    var volume: Double
    var lastVolume: Double?
    var bests: [Best]

    struct Best: Identifiable {
        var id: String { exercise + kind }
        var exercise: String
        var kind: String        // Record category; reps records also include the load.
        var value: String       // "190 lb × 6"
        var detail: String      // "est. 1RM 221 lb · was 216"
    }

    @MainActor
    static func make(_ w: Workout, training: TrainingModel, weightUnit: WeightUnit = .lb) -> WorkoutSummary {
        var bests: [Best] = []
        for e in w.exercises where e.doneCount > 0 {
            let before = training.records(of: e.name, before: w.start)
            // Keep the best result per category/load, using the same strict comparisons as the live badges.
            var found: [String: (set: WorkoutSet, record: SetRecord, score: Double)] = [:]
            for set in e.doneWorking {
                for record in SetRecord.detect(set, before: before) {
                    let key: String
                    let score: Double
                    switch record {
                    case .heaviest: key = "Heaviest"; score = set.weight ?? 0
                    case .reps(let weight, let count): key = "Reps at \(weightUnit.load(weight))"; score = Double(count)
                    case .estimatedOneRM(let value): key = "Est. 1RM"; score = value
                    }
                    if score > (found[key]?.score ?? 0) { found[key] = (set, record, score) }
                }
            }
            for key in found.keys.sorted() {
                guard let best = found[key] else { continue }
                let detail: String
                switch best.record {
                case .heaviest:
                    detail = "heaviest set · was \(weightUnit.load(before.heaviest?.set.weight)) \(weightUnit.symbol)"
                case .reps(let weight, let count):
                    let was = weight.map { before.repsByWeight[$0] } ?? before.bodyweightReps
                    detail = "\(count) reps at \(weightUnit.load(weight)) · was \(was ?? 0)"
                case .estimatedOneRM(let value):
                    detail = "est. 1RM \(weightUnit.load(value)) \(weightUnit.symbol) · was \(weightUnit.load(before.bestE1RM?.value ?? 0))"
                }
                let value = best.set.weight == nil ? best.set.text : "\(weightUnit.load(best.set.weight)) \(weightUnit.symbol) × \(best.set.reps)"
                bests.append(Best(exercise: e.name, kind: key, value: value, detail: detail))
            }
        }
        let last = training.finished.first { $0.name == w.name && $0.start < w.start }
        return WorkoutSummary(workout: w, saved: w.doneSets > 0, volume: w.volume, lastVolume: last?.volume, bests: bests)
    }
}

struct WorkoutSummaryView: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var summary: WorkoutSummary
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let w = summary.workout
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 26) {
                    VStack(alignment: .leading, spacing: 14) {
                        OrbView(state: .idle, size: 56)
                        VStack(alignment: .leading, spacing: 4) {
                            Text(summary.saved ? "\(w.name), done" : "Nothing saved").font(typeScale.serifBig).foregroundStyle(look.ink)
                            Text("\(store.clock.relativeDay(w.start)) · \(Clock.time(w.start)) – \(Clock.time(w.end ?? w.start))")
                                .font(typeScale.subtitle).foregroundStyle(look.mute)
                        }
                    }
                    .appear()

                    if summary.saved {
                        Panel {
                            Grid(alignment: .leading, horizontalSpacing: 20, verticalSpacing: 18) {
                                GridRow {
                                    Stat(label: "Duration", value: "\(w.durationMinutes ?? 0)", unit: "min")
                                    Stat(label: "Working sets", value: "\(w.doneSets)",
                                         note: w.totalSets > w.doneSets ? "\(w.totalSets - w.doneSets) not done" : nil)
                                }
                                GridRow {
                                    Stat(label: "Volume", value: store.weightUnit.number(summary.volume), unit: store.weightUnit.symbol, note: volumeNote, noteColor: volumeGood.map { $0 ? look.good : look.mute })
                                    Stat(label: "Personal bests", value: "\(summary.bests.count)")
                                }
                            }
                        }
                        .appear(0.04)

                        if !summary.bests.isEmpty {
                            VStack(alignment: .leading, spacing: 4) {
                                SectionHeader(title: "New records")
                                VStack(spacing: 0) {
                                    ForEach(Array(summary.bests.enumerated()), id: \.element.id) { i, b in
                                        HStack(spacing: 12) {
                                            Image(systemName: "star.fill").font(.system(size: 12)).foregroundStyle(look.accentInk)
                                            VStack(alignment: .leading, spacing: 2) {
                                                Text(b.exercise).font(typeScale.body).foregroundStyle(look.ink)
                                                Text(b.detail).font(typeScale.label).foregroundStyle(look.mute)
                                            }
                                            Spacer()
                                            Text(b.value).font(.system(size: 15 * fontScale, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                                        }
                                        .padding(.vertical, 11)
                                        if i < summary.bests.count - 1 { Rule() }
                                    }
                                }
                                .padding(.horizontal, 4)
                            }
                        }

                        VStack(alignment: .leading, spacing: 4) {
                            SectionHeader(title: "Exercises")
                            VStack(spacing: 0) {
                                ForEach(Array(w.exercises.filter { $0.doneCount > 0 }.enumerated()), id: \.element.id) { i, e in
                                    HStack {
                                        VStack(alignment: .leading, spacing: 2) {
                                            Text(e.name).font(typeScale.body).foregroundStyle(look.ink)
                                            Text("\(e.doneCount) set\(e.doneCount == 1 ? "" : "s")\(e.topSet.map { " · best \(store.weightUnit.load($0.weight)) × \($0.reps)" } ?? "")")
                                                .font(typeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                                        }
                                        Spacer()
                                        if e.volume > 0 { Text("\(store.weightUnit.show(e.volume))").font(.system(size: 14 * fontScale).monospacedDigit()).foregroundStyle(look.mute) }
                                    }
                                    .padding(.vertical, 10)
                                    if i < w.exercises.filter({ $0.doneCount > 0 }).count - 1 { Rule() }
                                }
                            }
                            .padding(.horizontal, 4)
                            Text("Volume is load × reps for completed working sets. Dumbbell loads are per hand, not doubled.")
                                .font(typeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4).padding(.top, 8)
                        }
                        HStack(spacing: 8) {
                            Image(systemName: "checkmark.circle").foregroundStyle(look.good)
                            Text("Saved to your training history").font(typeScale.label).foregroundStyle(look.mute)
                        }
                        .padding(.horizontal, 4)
                    } else {
                        Text("No sets were marked done, so this workout wasn't added to your history.")
                            .font(typeScale.body).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                    }
                }
                .padding(.horizontal, 20).padding(.bottom, 30)
            }
            .scrollIndicators(.hidden)
            .protoQAScroll()
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() }.fontWeight(.medium) } }
        }
    }

    var volumeGood: Bool? { summary.lastVolume.map { summary.volume >= $0 } }
    var volumeNote: String? {
        guard let last = summary.lastVolume, last > 0 else { return nil }
        let pct = Int(((summary.volume - last) / last * 100).rounded())
        if pct == 0 { return "same as last \(summary.workout.name)" }
        return "\(pct > 0 ? "▲" : "▼") \(abs(pct))% vs last \(summary.workout.name)"
    }
}
