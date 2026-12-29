import SwiftUI
import VisionKit

/// Live lookup or the unchanged Life A sample scanner, selected once by the variant.
struct ScanCapture: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if store.personal { PersonalBarcode() } else if Variant.current.usesLiveData { LiveBarcodeCapture() }
        else { SampleScanCapture() }
    }
}

/// Barcode scan: VisionKit's DataScannerViewController when this device supports it, looked up in the small sample
/// barcode table (`FoodLibrary.food(barcode:)`). Unknown codes say "Not in the sample library".
/// Without a scanner (simulator), "Use sample barcode" and a typed code stand in.
private struct SampleScanCapture: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var code: String?
    @State private var typed = ""
    @State private var qty = 1.0
    @State private var sampleIndex = 0
    @State private var meal: Meal?
    @State private var added: [FoodEntry] = []

    var scannerAvailable: Bool { DataScannerViewController.isSupported && DataScannerViewController.isAvailable }
    var match: FoodDef? { code.flatMap(FoodLibrary.food(barcode:)) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                DetailHeader(title: "Scan", subtitle: "Sample barcode table · \(FoodLibrary.barcoded.count) products")
                if code == nil { scanner } else if let f = match { product(f) } else { unknown }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
        .animation(.spring(response: 0.4, dampingFraction: 0.86), value: code)
        .onAppear { if let c = LaunchArgs.value("--scan-code") { found(c) } }
        .toolbarBackground(.hidden, for: .navigationBar)
        .background(SheetBackground().ignoresSafeArea())
    }

    // MARK: Scanner

    @ViewBuilder
    var scanner: some View {
        if scannerAvailable {
            BarcodeScanner { found($0) }
                .frame(height: 300)
                .clipShape(RoundedRectangle(cornerRadius: 20, style: .continuous))
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.hairline))
            Text("Point at a barcode. Matches use the prototype's fixed sample table.")
                .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
        } else {
            Panel {
                Image(systemName: "barcode.viewfinder").font(.system(size: 30)).foregroundStyle(look.mute)
                Text("Camera scanning isn't available here").font(TypeScale.bodyMedium).foregroundStyle(look.ink).padding(.top, 12)
                Text("On an iPhone this opens the camera. Here, use a sample barcode or type one.")
                    .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 4).fixedSize(horizontal: false, vertical: true)
            }
        }
        let samples = FoodLibrary.barcoded
        Button {
            let f = samples[sampleIndex % samples.count]
            sampleIndex += 1
            found(f.barcode!)
        } label: {
            Label("Use sample barcode", systemImage: "barcode").frame(maxWidth: .infinity)
        }
        .buttonStyle(RelayButton(kind: scannerAvailable ? .secondary : .primary, full: true))
        HStack(spacing: 8) {
            Image(systemName: "number").foregroundStyle(look.mute)
            TextField("", text: $typed, prompt: Text("Type a barcode number").foregroundStyle(look.faint))
                .keyboardType(.numberPad).font(TypeScale.body.monospacedDigit()).foregroundStyle(look.ink)
            if !typed.isEmpty {
                Button("Look up") { found(typed) }.font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
            }
        }
        .padding(.horizontal, 16).frame(height: 48)
        .glassEffect(.regular, in: .capsule)
        Text("Sample codes start with 200. Only codes in the prototype's fixed sample table can match.")
            .font(TypeScale.caption).foregroundStyle(look.faint).fixedSize(horizontal: false, vertical: true)
    }

    func found(_ c: String) {
        let def = FoodLibrary.food(barcode: c)
        qty = def.flatMap { d in store.food.lastItem(of: d.id)?.qty } ?? def?.defaultQty ?? 1
        code = c
    }

    // MARK: Result

    func product(_ f: FoodDef) -> some View {
        let item = FoodItem(f, qty: qty, source: .barcode)
        let mealNow = meal ?? Meal.at(store.clock.now)
        let today = store.totalsSoFar(store.todayKey)
        let t = store.todayTargets
        return VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 8) {
                    Badge(kind: .barcode, text: "Barcode")
                    Text("Sample code \(code ?? "")").font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
                }
                Text(f.name).font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                if let b = f.brand { Text(b).font(TypeScale.subtitle).foregroundStyle(look.mute) }
            }
            Panel(padding: 14, radius: 16) {
                HStack(spacing: 12) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("Servings").font(TypeScale.label).foregroundStyle(look.mute)
                        Text(item.amount).font(.system(size: 20, weight: .medium).monospacedDigit()).foregroundStyle(look.ink)
                    }
                    Spacer()
                    PortionStepper(def: f, qty: $qty)
                }
            }
            NutrientGrid(kcal: grouped(item.kcal), p: grouped(item.protein), c: grouped(item.carbs), f: grouped(item.fat))
            Text("Protein after this: \(grouped(today.protein + item.protein)) / \(grouped(t.protein)) g")
                .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
            HStack(spacing: 10) {
                Text("Log to").font(TypeScale.label).foregroundStyle(look.mute)
                Menu {
                    ForEach(Meal.diaryOrder) { m in Button(m.title) { meal = m } }
                } label: {
                    HStack(spacing: 4) { Text(mealNow.title); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)) }
                        .font(.system(size: 14, weight: .medium)).foregroundStyle(look.accentInk)
                }
                Spacer()
            }
            HStack(spacing: 10) {
                Button("Scan another") { code = nil; typed = "" }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Log to \(mealNow.title)") {
                    if let entry = store.logFoods([item], meal: mealNow, toast: false) { added.append(entry) }
                    store.ui.showCaptureSheet = false
                    let a = added
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) { store.toastLogged(a) }
                }
                .buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }
    }

    var unknown: some View {
        VStack(alignment: .leading, spacing: 16) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 8) {
                    Circle().fill(look.amber).frame(width: 7, height: 7)
                    Text("Nothing logged").font(TypeScale.label).foregroundStyle(look.amber)
                }
                Text("Not in the sample library").font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 10)
                Text("Code \(code ?? ""). This code isn't among the prototype's \(FoodLibrary.barcoded.count) sample products. Search the library or say what it is.")
                    .font(TypeScale.secondary).foregroundStyle(look.mute).padding(.top, 6).fixedSize(horizontal: false, vertical: true)
            }
            .padding(18)
            .relaySurface(radius: 22)
            .overlay(RoundedRectangle(cornerRadius: 22, style: .continuous).strokeBorder(look.amber.opacity(0.55), lineWidth: 1))
            HStack(spacing: 10) {
                Button("Scan another") { code = nil; typed = "" }.buttonStyle(RelayButton(kind: .secondary, full: true))
                Button("Search instead") { store.ui.showCaptureSheet = false; DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { store.ui.openCapture(.search) } }
                    .buttonStyle(RelayButton(kind: .primary, full: true))
            }
        }
    }
}

/// VisionKit barcode scanner. Calls `found` once with the first barcode it reads.
struct BarcodeScanner: UIViewControllerRepresentable {
    var found: (String) -> Void
    func makeUIViewController(context: Context) -> DataScannerViewController {
        let vc = DataScannerViewController(recognizedDataTypes: [.barcode()], qualityLevel: .balanced,
                                           recognizesMultipleItems: false, isHighFrameRateTrackingEnabled: false,
                                           isHighlightingEnabled: true)
        vc.delegate = context.coordinator
        try? vc.startScanning()
        return vc
    }
    func updateUIViewController(_ vc: DataScannerViewController, context: Context) {
        if !vc.isScanning { try? vc.startScanning() }
    }
    static func dismantleUIViewController(_ vc: DataScannerViewController, coordinator: Coordinator) { vc.stopScanning() }
    func makeCoordinator() -> Coordinator { Coordinator(found: found) }
    final class Coordinator: NSObject, DataScannerViewControllerDelegate {
        let found: (String) -> Void
        var done = false
        init(found: @escaping (String) -> Void) { self.found = found }
        func dataScanner(_ s: DataScannerViewController, didAdd items: [RecognizedItem], allItems: [RecognizedItem]) {
            guard !done else { return }
            for item in items {
                if case .barcode(let b) = item, let v = b.payloadStringValue {
                    done = true
                    UINotificationFeedbackGenerator().notificationOccurred(.success)
                    found(v)
                    return
                }
            }
        }
    }
}

private struct PersonalBarcode: View {
    @Environment(AppStore.self) private var store
    @State private var code = ""
    @State private var name = ""
    @State private var serving = ""
    @State private var values = ["","","",""]
    var body: some View {
        Form {
            if code.isEmpty && DataScannerViewController.isSupported && DataScannerViewController.isAvailable {
                BarcodeScanner { code = $0 }.frame(height: 300)
            }
            TextField("Barcode", text: $code).keyboardType(.numberPad)
                .onChange(of: code) { _, newCode in
                    let item = store.localBarcodes[newCode]
                    name = item?.name ?? ""; serving = item?.amount ?? ""
                    values = item.map { [$0.kcal,$0.protein,$0.carbs,$0.fat].map { $0.formatted(.number.grouping(.never)) } } ?? ["","","",""]
                }
            if (8...14).contains(code.count), code.allSatisfy(\.isNumber) {
                Section(store.localBarcodes[code] == nil ? "New product · enter the label once" : "Saved on this iPhone") {
                    TextField("Product name", text: $name)
                    TextField("One serving", text: $serving)
                    ForEach(0..<4, id: \.self) { i in
                        LabeledContent(["Calories","Protein (g)","Carbs (g)","Fat (g)"][i]) {
                            TextField("Required", text: $values[i]).keyboardType(.decimalPad)
                        }
                    }
                    let n = values.compactMap { try? Double($0, format: .number) }
                    if n.count == 4 && n.allSatisfy({ $0.isFinite && $0 >= 0 }) && !name.isEmpty && !serving.isEmpty {
                        Button("Save and log one serving") {
                            let item = FoodItem(name: name, amount: serving, kcal: n[0], protein: n[1], carbs: n[2], fat: n[3], source: .barcode)
                            store.localBarcodes[code] = item
                            store.food.add(FoodEntry(day: store.todayKey, meal: .at(store.now), time: store.now, items: [item]))
                            store.save()
                            store.ui.showCaptureSheet = false
                        }
                    }
                }
            }
        }.navigationTitle("Scan")
    }
}
