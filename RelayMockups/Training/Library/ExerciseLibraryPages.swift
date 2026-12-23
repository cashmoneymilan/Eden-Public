import SwiftUI

struct ExerciseLibraryPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var query = ""
    @State private var muscle = "All"
    @State private var equipment = ""
    private let library = ExerciseLibrary.shared

    var body: some View {
        let personal = store.training.libraryPersonalExercises()
        let matches = library.filter(muscle: muscle, equipment: equipment, query: query)
        let matchedIDs = Set(matches.map(\.id))
        let yours = personal.filter { item in
            if let entry = item.entry { return matchedIDs.contains(entry.id) }
            return muscle == "All" && equipment.isEmpty && (query.isEmpty || item.name.localizedCaseInsensitiveContains(query))
        }
        Page(spacing: 16) {
            DetailHeader(title: "Exercises", subtitle: "\(library.exercises.count) exercises · \(personal.count) you do")
            HStack(spacing: 8) {
                Image(systemName: "magnifyingglass").foregroundStyle(look.mute)
                TextField("Search exercises", text: $query).font(typeScale.body).foregroundStyle(look.ink)
                    .autocorrectionDisabled()
                if !query.isEmpty {
                    Button { query = "" } label: {
                        Image(systemName: "xmark.circle.fill").foregroundStyle(look.mute)
                            .edenTapTarget(width: 20, height: 20)
                    }
                        .accessibilityLabel("Clear search")
                }
            }
            .padding(.horizontal, 12).frame(height: 38)
            .background(look.raise, in: RoundedRectangle(cornerRadius: 12))
            VStack(spacing: 12) {
                ExerciseFilterChips(options: ["All"] + ExerciseMuscles.groups.map(\.name) + ["Mobility"], selection: $muscle)
                ExerciseFilterChips(options: ExerciseMuscles.equipment.map(\.label), selection: $equipment, allowsEmpty: true)
            }
            if let error = library.loadError { Text(error).font(typeScale.secondary).foregroundStyle(look.mute) }
            LazyVStack(alignment: .leading, spacing: 22) {
                if !yours.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Yours", detail: "by last done")
                        LazyVStack(spacing: 0) {
                            ForEach(yours) { item in
                                NavigationLink { ExerciseDetailPage(name: item.name) } label: {
                                    ExerciseLibraryRow(entry: item.entry, name: item.name,
                                        detail: [item.entry?.equipmentLabel ?? item.note, item.best.map { "best \($0.text(unit: store.weightUnit))" }]
                                            .compactMap { $0 }.joined(separator: " · "))
                                }.buttonStyle(.plain)
                                if item.id != yours.last?.id { Rule() }
                            }
                        }.padding(.horizontal, 14).relaySurface()
                    }
                }
                if matches.isEmpty && yours.isEmpty && library.loadError == nil {
                    Text("No exercises match these filters.").font(typeScale.secondary).foregroundStyle(look.mute)
                }
                ForEach(muscle == "Mobility" ? ["Mobility"] : ExerciseMuscles.groups.map(\.name), id: \.self) { group in
                    let rows = matches.filter { e in
                        group == "Mobility" || ExerciseMuscles.groups.first(where: { $0.muscles.contains(e.primaryMuscles.first ?? "") })?.name == group
                    }
                    if !rows.isEmpty {
                        VStack(alignment: .leading, spacing: 8) {
                            SectionHeader(title: group, detail: "\(rows.count)")
                            LazyVStack(spacing: 0) {
                                ForEach(rows) { entry in
                                    NavigationLink { ExerciseDetailPage(name: entry.name) } label: {
                                        ExerciseLibraryRow(entry: entry, name: entry.name, detail: "\(entry.equipmentLabel) · \(entry.level)")
                                    }.buttonStyle(.plain)
                                    if entry.id != rows.last?.id { Rule() }
                                }
                            }.padding(.horizontal, 14).relaySurface()
                        }
                    }
                }
            }.padding(.top, 6)
        }
        .navigationBarTitleDisplayMode(.inline)
    }
}

/// Filter treatment and sizes from the exercise-library mockup; colors and type use the app's tokens.
private struct ExerciseFilterChips: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var options: [String]
    @Binding var selection: String
    var allowsEmpty = false
    @Environment(\.look) private var look
    var body: some View {
        ScrollView(.horizontal) {
            HStack(spacing: 8) {
                ForEach(options, id: \.self) { option in
                    Button { selection = allowsEmpty && selection == option ? "" : option } label: {
                        Text(option).font(typeScale.secondary)
                            .foregroundStyle(selection == option ? look.onPrimary : look.ink)
                            .padding(.horizontal, 13).padding(.vertical, 7)
                            .background(selection == option ? look.primaryFill : look.track, in: Capsule())
                    }.buttonStyle(.plain)
                        .accessibilityAddTraits(selection == option ? .isSelected : [])
                }
            }
        }.scrollIndicators(.hidden)
    }
}

private struct ExerciseLibraryRow: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var entry: LibraryExercise?
    var name: String
    var detail: String
    var doneBefore = false
    @Environment(\.look) private var look
    var body: some View {
        HStack(spacing: 12) {
            if let entry {
                ExerciseMuscleMap(primary: entry.primaryMuscles, side: ExerciseMuscleMap.thumbnailSide(for: entry))
                    .frame(width: 30, height: 38).frame(width: 44, height: 44)
                    .background(look.raise, in: RoundedRectangle(cornerRadius: 12))
                    .accessibilityHidden(true)
            }
            VStack(alignment: .leading, spacing: 2) {
                Text(name).font(typeScale.body).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                if doneBefore { Text("done before").font(typeScale.caption).foregroundStyle(look.accentInk) }
                Text(detail).font(typeScale.label).foregroundStyle(look.mute)
            }
            Spacer(minLength: 0)
            Image(systemName: "chevron.right").font(typeScale.label).foregroundStyle(look.faint)
        }.padding(.vertical, 10).contentShape(Rectangle())
    }
}

struct ExerciseDetailPage: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var name: String
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    private let library = ExerciseLibrary.shared

    var body: some View {
        let entry = library.match(name)
        let personal = store.training.libraryPersonalExercises()
        let own = personal.first { $0.id == (entry?.id ?? ExerciseLibrary.normalized(name)) }
        let done = Set(personal.filter { $0.last != nil }.map(\.id))
        Page(spacing: 22) {
            DetailHeader(title: name, subtitle: entry.map {
                [$0.equipmentLabel, $0.mechanic, $0.level].compactMap { $0 }.joined(separator: " · ")
            } ?? own?.note)
            if let entry {
                VStack(spacing: 10) {
                    Panel(padding: 16) {
                        HStack(spacing: 18) {
                            Spacer(minLength: 0)
                            ExerciseMuscleMap(primary: entry.primaryMuscles, secondary: entry.secondaryMuscles)
                                .frame(width: 104, height: 216)
                            ExerciseMuscleMap(primary: entry.primaryMuscles, secondary: entry.secondaryMuscles, side: .back)
                                .frame(width: 104, height: 216)
                            Spacer(minLength: 0)
                        }
                    }
                    HStack(alignment: .top, spacing: 14) {
                        legend(entry.primaryMuscles, secondary: false)
                        if !entry.secondaryMuscles.isEmpty { legend(entry.secondaryMuscles, secondary: true) }
                    }.frame(maxWidth: .infinity)
                }
            }
            if let own, let last = own.last {
                HStack(spacing: 8) {
                    stat(own.best?.text(unit: store.weightUnit) ?? "–", label: "best set")
                    stat(own.estimatedMax.map { store.weightUnit.number($0) } ?? "–", label: "est. 1RM, \(store.weightUnit.symbol)")
                    stat(store.clock.relativeDay(last.date), label: "last done")
                }
            }
            if let entry {
                VStack(alignment: .leading, spacing: 8) {
                    SectionHeader(title: "How to")
                    Panel(padding: 14) {
                        ForEach(Array(library.cues(for: entry).enumerated()), id: \.offset) { index, cue in
                            if index > 0 { Rule() }
                            HStack(alignment: .top, spacing: 12) {
                                Text("\(index + 1)").foregroundStyle(look.faint).frame(width: 14)
                                Text(cue).foregroundStyle(look.ink).fixedSize(horizontal: false, vertical: true)
                            }.font(typeScale.secondary).padding(.vertical, 9)
                        }
                    }
                }
                let swaps = Array(library.swaps(for: entry, differentEquipment: true, done: done).prefix(8))
                if !swaps.isEmpty {
                    VStack(alignment: .leading, spacing: 8) {
                        SectionHeader(title: "Swap for")
                        Panel(padding: 14) {
                            ForEach(swaps) { other in
                                let prior = personal.first { $0.id == other.id }
                                NavigationLink { ExerciseDetailPage(name: prior?.name ?? other.name) } label: {
                                    ExerciseLibraryRow(entry: other, name: prior?.name ?? other.name,
                                        detail: other.equipmentLabel, doneBefore: prior?.last != nil)
                                }.buttonStyle(.plain)
                                if other.id != swaps.last?.id { Rule() }
                            }
                        }
                    }
                }
            }
            if !store.training.routines.isEmpty {
                Menu {
                    ForEach(store.training.routines) { routine in
                        Button("Add to \(routine.name)") {
                            store.chat.perform(.addRoutineExercise(routine: routine.id, name: name))
                        }.disabled(routine.exercises.contains {
                            (library.match($0.name)?.id ?? ExerciseLibrary.normalized($0.name)) == (entry?.id ?? ExerciseLibrary.normalized(name))
                        })
                    }
                } label: { Label("Add to routine", systemImage: "plus") }
                    .buttonStyle(RelayButton(kind: .accent, full: true))
            }
            if let own, own.last != nil {
                NavigationLink { ExerciseHistoryPage(name: own.name) } label: {
                    Line(title: "Your history", detail: "Records and sessions", chevron: true)
                }.buttonStyle(.plain)
            }
        }
        .navigationBarTitleDisplayMode(.inline)
    }
    private func legend(_ muscles: [String], secondary: Bool) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            Circle().fill(look.accentInk.opacity(secondary ? 0.42 : 1)).frame(width: 9, height: 9)
            Text(muscles.joined(separator: ", ").capitalized).font(typeScale.caption).foregroundStyle(look.mute)
        }
    }
    private func stat(_ value: String, label: String) -> some View {
        Panel(padding: 12, radius: 16) {
            Text(value).font(typeScale.bodyMedium.monospacedDigit()).foregroundStyle(look.ink)
                .lineLimit(1).minimumScaleFactor(0.7)
            Text(label).font(typeScale.micro).foregroundStyle(look.mute)
        }.frame(maxWidth: .infinity)
    }
}

struct ExerciseSwapSheet: View {
    @EdenTypography private var fontScale
    private var typeScale: TypeScale { TypeScale(factor: fontScale) }
    var exercise: WorkoutExercise
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @Environment(\.dismiss) private var dismiss
    @State private var filter = ExerciseLibrary.SwapFilter.any.rawValue
    private let library = ExerciseLibrary.shared

    var body: some View {
        let personal = store.training.libraryPersonalExercises()
        let done = Set(personal.filter { $0.last != nil }.map(\.id))
        NavigationStack {
            Page(spacing: 14) {
                VStack(alignment: .leading, spacing: 6) {
                    Text("Swap \(exercise.name)").font(typeScale.sheetTitle).foregroundStyle(look.ink)
                    Text("Same muscles. Your sets so far stay logged.").font(typeScale.subtitle).foregroundStyle(look.mute)
                }
                ExerciseFilterChips(options: ExerciseLibrary.SwapFilter.allCases.map(\.rawValue), selection: $filter)
                if let entry = library.match(exercise.name) {
                    let candidates = library.swaps(for: entry, filter: .init(rawValue: filter) ?? .any, done: done)
                    if candidates.isEmpty { Text("No exercises match this filter.").font(typeScale.secondary).foregroundStyle(look.mute) }
                    LazyVStack(spacing: 0) {
                        ForEach(candidates) { candidate in
                            let prior = personal.first { $0.id == candidate.id }
                            Button {
                                if store.chat.perform(.swapExercise(exercise: exercise.id, replacement: candidate.id)) != nil { dismiss() }
                            } label: {
                                ExerciseLibraryRow(entry: candidate, name: prior?.name ?? candidate.name,
                                    detail: candidate.equipmentLabel + (prior?.last?.exercise.topSet.map { " · last \($0.text(unit: store.weightUnit))" } ?? " · \(candidate.level)"),
                                    doneBefore: prior?.last != nil)
                            }.buttonStyle(.plain)
                            if candidate.id != candidates.last?.id { Rule() }
                        }
                    }.padding(.horizontal, 14).relaySurface()
                } else {
                    Text("This exercise is not in the library, so Eden cannot match its muscles yet.")
                        .font(typeScale.secondary).foregroundStyle(look.mute)
                }
                Text("Ask Eden: “bench is taken, what else?”").font(typeScale.subtitle).foregroundStyle(look.mute)
            }
            .toolbar { ToolbarItem(placement: .cancellationAction) { Button(role: .close) { dismiss() } } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.medium, .large]).presentationDragIndicator(.visible)
    }
}
