import SwiftUI
import VisionKit

struct LiveBarcodeCapture: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var amountText = ""
    @State private var editedName = ""
    @State private var typed = ""
    @State private var code: String?
    @State private var result: BarcodeResult?
    @State private var failure: String?
    @State private var looking = false
    @State private var quantity = 1.0
    @State private var meal: Meal?
    @State private var logged = false
    @State private var showLabel = false
    @State private var lookupTask: Task<Void, Never>?

    private var scannerAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }
    private var mealNow: Meal { meal ?? Meal.at(store.clock.now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailHeader(title: "Scan", subtitle: "Packaged food")
                if looking {
                    HStack { BrailleSpinner(); Text("Looking up barcode…").font(TypeScale.body) }
                } else if let failure {
                    Panel { Text(failure).font(TypeScale.body).foregroundStyle(look.ink) }
                    Button("Try again") { if let code { lookup(code) } }
                        .buttonStyle(RelayButton(kind: .primary, full: true))
                    Button("Photograph the label") { showLabel = true }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                } else if let result {
                    if result.found { product(result) }
                    else {
                        Text("Product not found").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                        Text("It isn't in the food database yet. A photo of its nutrition table works instead, and it's saved to your foods for next time.")
                            .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                        Button("Photograph the label") { showLabel = true }
                            .buttonStyle(RelayButton(kind: .primary, full: true))
                    }
                } else { scanner }
                if code != nil && !looking {
                    Button("Scan another") { code = nil; result = nil; failure = nil; logged = false; editedName = "" }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .toolbarBackground(.hidden, for: .navigationBar)
        .background(SheetBackground().ignoresSafeArea())
        .navigationDestination(isPresented: $showLabel) { LivePhotoCapture(labelOnly: true) }
        .onDisappear { lookupTask?.cancel() }
    }

    private var scanner: some View {
        VStack(alignment: .leading, spacing: 16) {
            if scannerAvailable {
                BarcodeScanner { lookup($0) }.frame(height: 300)
                    .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
            } else {
                Text("Camera scanning isn't available here. Type a barcode to look it up.")
                    .font(TypeScale.label).foregroundStyle(look.mute)
            }
            HStack {
                TextField("Type a barcode", text: $typed).keyboardType(.numberPad)
                    .font(TypeScale.body).foregroundStyle(look.ink)
                Button("Look up") { lookup(typed) }.disabled(typed.isEmpty)
                    .foregroundStyle(look.accentInk)
            }
            .padding(16).relaySurface(radius: 14)
        }
    }

    private func product(_ result: BarcodeResult) -> some View {
        VStack(alignment: .leading, spacing: 16) {
            TextField("", text: $editedName, prompt: Text(result.name).foregroundStyle(look.faint), axis: .vertical)
                .font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                .onAppear { if editedName.isEmpty { editedName = result.name } }
            Text("Tap the name to change it. It's saved to your foods.").font(TypeScale.caption).foregroundStyle(look.faint)
            if !result.brand.isEmpty { Text(result.brand).font(TypeScale.subtitle).foregroundStyle(look.mute) }
            Text("For \(FoodDef.fmt(quantity)) \(result.unit)").font(TypeScale.label).foregroundStyle(look.mute)
            NutrientGrid(kcal: amountNutrient(result, "kcal"), p: amountNutrient(result, "protein_g"),
                         c: amountNutrient(result, "carbs_g"), f: amountNutrient(result, "fat_g"))
            ForEach(["fibre_g", "sodium_mg"], id: \.self) { key in
                HStack {
                    Text(key == "fibre_g" ? "Fibre" : "Sodium")
                    Spacer()
                    Text(amountNutrient(result, key) + (key == "fibre_g" ? " g" : " mg"))
                }.font(TypeScale.label).foregroundStyle(look.mute)
            }
            amountPanel(result)
            Picker("Meal", selection: Binding(get: { mealNow }, set: { meal = $0 })) {
                ForEach(Meal.diaryOrder) { Text($0.title).tag($0) }
            }.tint(look.accentInk)
            Button(logged ? "Logged to \(mealNow.title)" : "Log to \(mealNow.title)") { log(result) }
                .buttonStyle(RelayButton(kind: .primary, full: true))
                .disabled(logged || store.live?.writesEnabled != true)
            Button("Numbers look wrong? Photograph the label") { showLabel = true }
                .buttonStyle(RelayButton(kind: .secondary, full: true))
        }
    }

    /// How much he had, in the food's own unit. Starts at what he had last time, else the whole package
    /// ("355 mL" can), else one listed serving, and only then 100 g/mL.
    private func defaultAmount(_ r: BarcodeResult) -> Double {
        if let last = lastAmount(r) { return last }
        if let package = r.packageAmount { return package }
        if let serving = r.serving { return serving }
        return 100
    }

    private func lastAmount(_ r: BarcodeResult) -> Double? {
        guard let record = LiveCatalog.barcodeRecord(r.code, records: store.live?.records("foods") ?? []),
              let id = LiveCatalog.text(record["id"]) else { return nil }
        return store.food.lastItem(of: "srv:" + id).map(\.qty).flatMap { $0 > 0 ? $0 : nil }
    }

    private func amountPanel(_ r: BarcodeResult) -> some View {
        var picks: [(String, Double)] = []
        if let last = lastAmount(r) { picks.append(("Last time", last)) }
        if let package = r.packageAmount { picks.append(("Whole package", package)) }
        if let serving = r.serving { picks.append(("1 serving", serving)) }
        picks.append(("100 \(r.unit)", 100))
        var seen = Set<Double>()
        picks = picks.filter { seen.insert($0.1).inserted }
        return Panel(padding: 14, radius: 16) {
            VStack(alignment: .leading, spacing: 12) {
                HStack(spacing: 8) {
                    Text("How much").font(TypeScale.secondary).foregroundStyle(look.mute)
                    Spacer()
                    TextField("", text: $amountText).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                        .font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(look.ink).frame(width: 90)
                        .onChange(of: amountText) { _, t in if let n = LabelDraft.number(t), n > 0 { quantity = n } }
                    Text(r.unit).font(TypeScale.secondary).foregroundStyle(look.mute)
                }
                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(picks, id: \.0) { pick in
                            Button { quantity = pick.1; amountText = FoodDef.fmt(pick.1) } label: {
                                Text("\(pick.0) · \(FoodDef.fmt(pick.1)) \(r.unit)").font(TypeScale.label)
                                    .foregroundStyle(quantity == pick.1 ? look.accentInk : look.ink)
                                    .padding(.horizontal, 12).frame(height: 34)
                                    .background(Capsule().fill(quantity == pick.1 ? look.accentSoft : look.raise))
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }
            }
        }
    }

    private func amountNutrient(_ result: BarcodeResult, _ key: String) -> String {
        guard let n = result.nutrient(key, amount: quantity), n.isFinite, n >= 0 else { return "–" }
        return n.formatted(.number.precision(.fractionLength(0...1)))
    }

    private func nutrient(_ result: BarcodeResult, _ key: String) -> String {
        guard let n = result.nutrient(key), n.isFinite, n >= 0 else { return "–" }
        return n.formatted(.number.precision(.fractionLength(0...2)))
    }

    private func lookup(_ value: String) {
        guard !looking else { return }
        code = value; looking = true; result = nil; failure = nil; logged = false
        lookupTask?.cancel()
        lookupTask = Task {
            defer { looking = false }
            do {
                guard let live = store.live else { throw EntryError.invalid("Sign in to Life first.") }
                let answer = try await live.barcode(value)
                try Task.checkCancellation()
                result = answer; quantity = defaultAmount(answer); amountText = FoodDef.fmt(quantity)
            } catch is CancellationError { }
            catch { failure = error.localizedDescription }
        }
    }

    private func log(_ result: BarcodeResult) {
        do {
            // Use the catalog payload too: a saved correction must take precedence over OFF values.
            let previous = store.liveWrites.filter { !$0.reverted }.flatMap { write -> [CapturedFood] in
                if case .food(let entry) = write.content { return entry.items.compactMap(\.capture) }
                return []
            }
            let result = result.renamed(editedName)
            let captured = try CapturedFood.barcode(result, records: store.live?.records("foods") ?? [], previous: previous)
            guard captured.unit == result.unit else {
                throw EntryError.invalid("Your saved food uses a different unit. Open it in My foods or photograph the label.")
            }
            let item = try captured.item(quantity: quantity, source: .barcode)
            logged = store.logFoods([item], meal: mealNow, toast: false) != nil
            if !logged { failure = store.live?.issue ?? "The food could not be queued. Try again." }
        } catch { failure = error.localizedDescription }
    }
}
