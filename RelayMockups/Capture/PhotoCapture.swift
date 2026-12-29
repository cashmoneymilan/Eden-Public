import SwiftUI
import PhotosUI
import UIKit

/// Live label reading or the unchanged Life A sample plate, selected by the variant.
struct PhotoCapture: View {
    @Environment(AppStore.self) private var store
    var body: some View {
        if store.personal { PersonalPlate() }
        else if Variant.current.usesLiveData { LivePhotoCapture() }
        else { SamplePhotoCapture().plusGated("A meal or plate", store: store) }
    }
}

/// F3: photo of a plate → a fixed sample estimate (clearly labelled), per-item ranges with the middle marked,
/// one question (oil or butter), and it logs the middle only after Approve. It never auto-saves and doesn't count
/// toward the trust ladder.
private struct SamplePhotoCapture: View {
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var pick: PhotosPickerItem?
    @State private var image: UIImage?
    @State private var reviewing = false
    @State private var showCamera = false
    @State private var fat: PlateEstimate.Fat?
    @State private var meal: Meal?

    var cameraAvailable: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        Group {
            if reviewing { review } else { chooser }
        }
        .padding(.horizontal, 20).padding(.top, 8)
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let img = UIImage(data: data) { image = img }
                withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { reviewing = true }
            }
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { img in
                showCamera = false
                if let img { image = img; withAnimation { reviewing = true } }
            }
            .ignoresSafeArea()
        }
        .onAppear { if LaunchArgs.value("--photo") == "sample" { reviewing = true } }
        .toolbarBackground(.hidden, for: .navigationBar)
        .background(SheetBackground().ignoresSafeArea())
    }

    // MARK: Choose

    var chooser: some View {
        VStack(alignment: .leading, spacing: 18) {
            DetailHeader(title: "Photo", subtitle: "A plate, then one question")
            VStack(spacing: 10) {
                if cameraAvailable {
                    Button { showCamera = true } label: { big("camera", "Take a photo", primary: true) }.buttonStyle(.plain)
                }
                PhotosPicker(selection: $pick, matching: .images) { BigChoice(symbol: "photo.on.rectangle", title: "Choose from Photos", primary: !UIImagePickerController.isSourceTypeAvailable(.camera)) }
                    .buttonStyle(.plain)
                Button { withAnimation(.spring(response: 0.4, dampingFraction: 0.86)) { reviewing = true } } label: {
                    big("fork.knife", "Use the sample plate", primary: false)
                }
                .buttonStyle(.plain)
            }
            HStack(alignment: .top, spacing: 8) {
                Image(systemName: "info.circle").font(.system(size: 13)).foregroundStyle(look.amber).padding(.top, 1)
                Text("Prototype: the photo isn't read. Every photo gets the same sample estimate (salmon, rice and broccoli) so you can try the flow.")
                    .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
            }
            .padding(.horizontal, 4)
            if !cameraAvailable {
                Text("No camera on this device, so it's Photos or the sample plate.").font(TypeScale.caption).foregroundStyle(look.faint).padding(.horizontal, 4)
            }
            Spacer()
        }
    }

    func big(_ s: String, _ t: String, primary: Bool) -> some View { BigChoice(symbol: s, title: t, primary: primary) }
}

struct BigChoice: View {
    var symbol: String
    var title: String
    var primary: Bool
    @Environment(\.look) var look
    var body: some View {
        let s = symbol, t = title
        return HStack(spacing: 12) {
            Image(systemName: s).font(.system(size: 18)).foregroundStyle(primary ? look.onAccent : look.ink)
                .frame(width: 40, height: 40).background(Circle().fill(primary ? look.accent : look.raise))
            Text(t).font(TypeScale.bodyMedium).foregroundStyle(look.ink)
            Spacer()
            Image(systemName: "chevron.right").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.faint)
        }
        .padding(12)
        .relaySurface(radius: 16)
        .contentShape(Rectangle())
    }
}

private extension SamplePhotoCapture {
    // MARK: Review

    var review: some View {
        let parts = PlateEstimate.parts(fat: fat)
        let lo = parts.reduce(0) { $0 + $1.kcal.lowerBound }, hi = parts.reduce(0) { $0 + $1.kcal.upperBound }
        let mid = parts.reduce(0) { $0 + $1.mid.kcal }
        let pLo = parts.reduce(0) { $0 + $1.protein.lowerBound }, pHi = parts.reduce(0) { $0 + $1.protein.upperBound }
        let mealNow = meal ?? Meal.at(store.clock.now)
        return ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 14) {
                    Group {
                        if let image { Image(uiImage: image).resizable().scaledToFill() }
                        else { PlateIllustration().scaleEffect(0.2).frame(width: 74, height: 68).background(Color(hex: 0x241E1A)) }
                    }
                    .frame(width: 74, height: 68)
                    .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    VStack(alignment: .leading, spacing: 4) {
                        Badge(kind: .estimate, text: "Sample estimate")
                        Text("Salmon, rice, broccoli").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                            .lineLimit(2).minimumScaleFactor(0.8)
                    }
                }
                Text("Prototype: sample estimate, not read from your photo.")
                    .font(.system(size: 14, weight: .medium)).foregroundStyle(look.amber)
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text("\(grouped(lo))–\(grouped(hi))").font(TypeScale.serifBig).foregroundStyle(look.ink)
                        Text("kcal").font(TypeScale.secondary).foregroundStyle(look.mute)
                        Spacer()
                        Text("\(grouped(pLo))–\(grouped(pHi)) g protein").font(.system(size: 15, weight: .medium).monospacedDigit()).foregroundStyle(Domain.protein(look))
                    }
                    Text("Photos can't weigh food, so each item is a range. The marked middle is what gets logged.")
                        .font(TypeScale.label).foregroundStyle(look.mute).fixedSize(horizontal: false, vertical: true)
                }
                VStack(spacing: 0) {
                    ForEach(parts.indices, id: \.self) { i in
                        PartRow(part: parts[i], scaleMax: 450)
                        if i < parts.count - 1 { Rule() }
                    }
                }
                .padding(.horizontal, 16).padding(.vertical, 4)
                .relaySurface(radius: 18)

                VStack(alignment: .leading, spacing: 10) {
                    HStack(spacing: 6) {
                        Image(systemName: "questionmark.circle").font(.system(size: 13, weight: .medium))
                        Text("Cooked in oil or butter?").font(.system(size: 16, weight: .medium))
                    }
                    .foregroundStyle(fat == nil ? look.amber : look.ink)
                    Picker("Cooked in", selection: Binding(get: { fat ?? .unanswered }, set: { fat = $0 == .unanswered ? nil : $0 })) {
                        Text("Oil").tag(PlateEstimate.Fat.oil)
                        Text("Butter").tag(PlateEstimate.Fat.butter)
                        Text("Neither").tag(PlateEstimate.Fat.neither)
                    }
                    .pickerStyle(.segmented)
                }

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
                    Button("Discard") { withAnimation { reviewing = false; image = nil; pick = nil; fat = nil } }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                    Button(fat == nil ? "Answer to approve" : "Approve · \(grouped(mid)) kcal") { approve(parts, meal: mealNow) }
                        .buttonStyle(RelayButton(kind: .primary, full: true))
                        .disabled(fat == nil).opacity(fat == nil ? 0.45 : 1)
                }
                Text("Photo estimates always wait for you. They never save on their own.")
                    .font(TypeScale.caption).foregroundStyle(look.faint)
            }
            .padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .protoQAScroll()
    }

    func approve(_ parts: [PlateEstimate.Part], meal: Meal) {
        let items = parts.filter { $0.mid.kcal > 0 }.map(\.mid)
        store.ui.showCaptureSheet = false
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.45) {
            store.logFoods(items, meal: meal, title: "Salmon, rice and broccoli (photo)", trusted: false)
        }
    }
}

/// The fixed sample estimate every photo gets in the prototype. Macros come from the sample library per gram.
enum PlateEstimate {
    enum Fat: Hashable { case unanswered, oil, butter, neither }
    struct Part {
        var name: String
        var grams: ClosedRange<Double>
        var unit = "g"
        var kcal: ClosedRange<Double>
        var protein: ClosedRange<Double>
        var mid: FoodItem
    }

    static func part(_ id: String, _ name: String, _ g: ClosedRange<Double>, unit: String = "g", label: (Double) -> String = { "\(Int($0.rounded())) g" }) -> Part {
        let d = FoodLibrary.food(id)!
        let perG = (kcal: d.kcal / d.grams, p: d.protein / d.grams, c: d.carbs / d.grams, f: d.fat / d.grams)
        let m = (g.lowerBound + g.upperBound) / 2
        let item = FoodItem(name: name, amount: "about \(label(m))", kcal: perG.kcal * m, protein: perG.p * m, carbs: perG.c * m, fat: perG.f * m, source: .photo)
        return Part(name: name, grams: g, unit: unit, kcal: perG.kcal * g.lowerBound ... perG.kcal * g.upperBound,
                    protein: perG.p * g.lowerBound ... perG.p * g.upperBound, mid: item)
    }

    static func parts(fat: Fat?) -> [Part] {
        var out = [part("salmon", "Salmon", 140...180), part("rice", "White rice", 150...220), part("broccoli", "Broccoli", 80...110)]
        switch fat {
        case .oil?: out.append(part("oliveoil", "Olive oil", 0...14, unit: "tbsp", label: { String(format: "%.1g tbsp", $0 / 14) }))
        case .butter?: out.append(part("butter", "Butter", 0...14, unit: "tbsp", label: { String(format: "%.1g tbsp", $0 / 14) }))
        default: break
        }
        return out
    }
}

/// One range: amount and kcal range, an amber bar for the range and an ink dot at the middle.
struct PartRow: View {
    var part: PlateEstimate.Part
    var scaleMax: Double
    @Environment(\.look) var look
    var body: some View {
        let lo = part.kcal.lowerBound / scaleMax, hi = part.kcal.upperBound / scaleMax
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(part.name).font(TypeScale.body).foregroundStyle(look.ink)
                Text(part.unit == "g" ? "\(Int(part.grams.lowerBound))–\(Int(part.grams.upperBound)) g" : "0–1 tbsp")
                    .font(TypeScale.label.monospacedDigit()).foregroundStyle(look.mute)
                Spacer()
                Text("\(grouped(part.kcal.lowerBound))–\(grouped(part.kcal.upperBound))").font(.system(size: 14).monospacedDigit()).foregroundStyle(look.ink)
                + Text(" kcal").font(TypeScale.caption).foregroundStyle(look.mute)
            }
            GeometryReader { g in
                ZStack(alignment: .leading) {
                    Capsule().fill(look.track).frame(height: 6)
                    Capsule().fill(look.amber.opacity(0.55)).frame(width: max(8, g.size.width * (hi - lo)), height: 6).offset(x: g.size.width * lo)
                    Circle().fill(look.ink).frame(width: 11, height: 11).offset(x: g.size.width * (lo + hi) / 2 - 5.5)
                }
            }
            .frame(height: 11)
            Text("Middle: \(part.mid.amount.replacingOccurrences(of: "about ", with: "")) · \(grouped(part.mid.kcal)) kcal · \(grouped(part.mid.protein)) g protein")
                .font(TypeScale.caption.monospacedDigit()).foregroundStyle(look.faint)
        }
        .padding(.vertical, 12)
    }
}

/// UIImagePickerController for the camera.
struct CameraPicker: UIViewControllerRepresentable {
    var done: (UIImage?) -> Void
    func makeUIViewController(context: Context) -> UIImagePickerController {
        let c = UIImagePickerController()
        c.sourceType = .camera
        c.delegate = context.coordinator
        return c
    }
    func updateUIViewController(_ c: UIImagePickerController, context: Context) {}
    func makeCoordinator() -> Coordinator { Coordinator(done: done) }
    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }
        func imagePickerController(_ p: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }
        func imagePickerControllerDidCancel(_ p: UIImagePickerController) { done(nil) }
    }
}

/// Shared look for placeholder pages (kept for anything still pointing at it).
struct CapturePlaceholder: View {
    var symbol: String
    var title: String
    var text: String
    @Environment(\.look) var look
    var body: some View {
        VStack(alignment: .leading, spacing: 18) {
            DetailHeader(title: title, subtitle: "Coming in the next prototype build")
            Panel {
                Image(systemName: symbol).font(.system(size: 26)).foregroundStyle(look.mute)
                Text(text).font(TypeScale.body).foregroundStyle(look.ink).padding(.top, 12)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer()
        }
        .padding(.horizontal, 20).padding(.top, 8)
    }
}

private struct PersonalPlate: View {
    @Environment(AppStore.self) private var store
    @State private var selection: PhotosPickerItem?
    @State private var error = ""
    var body: some View {
        Form {
            PhotosPicker("Choose a meal or label photo", selection: $selection, matching: .images)
                .task(id: selection) {
                    guard let selection else { return }
                    guard store.chat.photoProvider != nil else { error = "Allow photos under Settings → AI provider."; return }
                    guard let bytes = try? await selection.loadTransferable(type: Data.self),
                          let image = UIImage(data: bytes), let jpeg = image.jpegData(compressionQuality: 0.75),
                          !Task.isCancelled, store.chat.send("Read this meal or label. Use printed values if available. Ask about missing portions before proposing a log. Mark estimates.", photo: jpeg, thumb: nil)
                    else { error = "Couldn’t send this photo. Check the connection or log manually."; return }
                    store.ui.showCaptureSheet = false
                    store.ui.showCoach = true
                }
            if !error.isEmpty { Text(error) }
        }.navigationTitle("Food photo")
    }
}
