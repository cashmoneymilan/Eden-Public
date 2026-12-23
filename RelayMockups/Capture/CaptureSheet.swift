import SwiftUI

/// The one capture sheet: Life A's + tab and Life B's capture row both open it (`store.ui.openCapture(_:)`).
/// Speak and Type hand off to the capture overlay; Photo, Scan and Search push their own pages
/// (Capture/PhotoCapture.swift, ScanCapture.swift, SearchCapture.swift, owned by the Food agent).
struct CaptureSheet: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @Environment(\.dismiss) private var dismiss
    @State private var path: [CaptureSheetMode] = []

    var body: some View {
        NavigationStack(path: $path) {
            home
                .toolbar(.hidden, for: .navigationBar)
                .containerBackground(for: .navigation) { SheetBackground() }
                .navigationDestination(for: CaptureSheetMode.self) { mode in
                    Group {
                        switch mode {
                        case .photo: PhotoCapture()
                        case .scan: ScanCapture()
                        case .search: SearchCapture()
                        case .home, .type: EmptyView()
                        }
                    }
                    .navigationBarTitleDisplayMode(.inline)
                    .containerBackground(for: .navigation) { SheetBackground() }
                }
        }
        .onAppear {
            switch store.ui.captureMode {
            case .photo, .scan, .search: path = [store.ui.captureMode]
            case .type: handOff { store.capture.beginTyping(source: .sheet) }
            case .home: break
            }
        }
    }

    var home: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                HStack {
                    Text("Log").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark").font(.system(size: 15, weight: .semibold)).foregroundStyle(look.ink)
                            .frame(width: 40, height: 40)
                    }
                    .buttonStyle(.plain)
                    .glassEffect(.regular.interactive(), in: .circle)
                    .accessibilityLabel("Close")
                }

                Button { handOff { store.capture.beginTyping(source: .sheet) } } label: {
                    HStack(spacing: 10) {
                        Image(systemName: "character.cursor.ibeam").font(.system(size: 15)).foregroundStyle(look.mute)
                        Text("Type what you had, a set, how you feel").font(TypeScale.body).foregroundStyle(look.faint)
                        Spacer()
                    }
                    .padding(.horizontal, 16).frame(height: 50)
                    .glassEffect(.regular.interactive(), in: .capsule)
                }
                .buttonStyle(.plain)

                Grid(horizontalSpacing: 12, verticalSpacing: 12) {
                    GridRow {
                        tile("mic.fill", "Speak", "Tap, talk, tap Done", hero: true) {
                            handOff { store.capture.beginListening(source: .sheet) }
                        }
                        tile("camera", "Photo", "Plate or label") { path.append(.photo) }
                    }
                    GridRow {
                        tile("barcode.viewfinder", "Scan", "Barcode") { path.append(.scan) }
                        tile("magnifyingglass", "Search", "Sample food library") { path.append(.search) }
                    }
                }

                VStack(alignment: .leading, spacing: 2) {
                    Text("Again").font(TypeScale.label).foregroundStyle(look.mute).padding(.horizontal, 4)
                    VStack(spacing: 0) {
                        let recents = store.food.recents(limit: 2)
                        ForEach(recents) { e in
                            Button { again(e) } label: {
                                quick(e.meal.symbol, e.displayTitle, "\(Int(e.macros.kcal.rounded())) kcal · \(Int(e.macros.protein.rounded())) g protein")
                            }
                            .buttonStyle(.plain)
                            Rule(inset: 34)
                        }
                        Button { handOff { store.capture.beginTyping(prefill: "Weighed ", source: .sheet) } } label: {
                            let last = store.body.weights.last
                            quick("scalemass", "Weigh-in", last.map { "Last " + store.weightUnit.show($0.value) } ?? "Morning weight")
                        }
                        .buttonStyle(.plain)
                        if store.training.active == nil, let r = store.training.nextRoutine {
                            Rule(inset: 34)
                            Button {
                                guard store.chat.perform(.workout(.init(action: .start, routine: r.name, percent: 0))) != nil else { return }
                                dismiss()
                                DispatchQueue.main.asyncAfter(deadline: .now() + 0.4) { store.ui.showWorkout = true }
                            } label: {
                                quick("dumbbell", "Start \(r.name)", "Next in your rotation · \(r.totalSets) sets")
                            }
                            .buttonStyle(.plain)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
            .padding(.horizontal, 20).padding(.top, 22).padding(.bottom, 20)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
    }

    /// Closes the sheet, then starts the capture overlay once the sheet is out of the way.
    func handOff(_ start: @escaping () -> Void) {
        dismiss()
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { start() }
    }

    func again(_ e: FoodEntry) {
        var d = CaptureDraft(heard: "", meal: Meal.at(store.clock.now), mealTime: store.clock.now)
        d.foods = e.items.map { var i = $0; i.id = UUID(); return i }
        d.usualName = e.title
        handOff { store.capture.present(d) }
    }

    func tile(_ s: String, _ t: String, _ d: String, hero: Bool = false, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(alignment: .leading, spacing: 0) {
                Image(systemName: s).font(.system(size: 22, weight: .regular))
                    .foregroundStyle(hero ? look.onAccent : look.ink)
                    .frame(width: 46, height: 46)
                    .background(Circle().fill(hero ? look.accent : look.raise))
                Spacer(minLength: 16)
                Text(t).font(.system(size: 17, weight: .medium)).foregroundStyle(look.ink)
                Text(d).font(TypeScale.caption).foregroundStyle(look.mute).lineLimit(1)
            }
            .padding(16)
            .frame(maxWidth: .infinity, minHeight: 132, alignment: .topLeading)
            .relaySurface(radius: 20)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    func quick(_ s: String, _ t: String, _ d: String) -> some View {
        Line(symbol: s, title: t, detail: d) {
            Image(systemName: "plus.circle.fill").font(.system(size: 24)).foregroundStyle(look.accentInk)
        }
    }
}
