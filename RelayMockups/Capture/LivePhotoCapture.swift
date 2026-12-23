import SwiftUI
import PhotosUI

struct LivePhotoCapture: View {
    var labelOnly = false
    var prefilledName: String? = nil
    var halfSavedID: String? = nil
    @Environment(AppStore.self) private var store
    @Environment(\.look) private var look
    @State private var labelMode = true
    @State private var choosing = false
    @State private var pick: PhotosPickerItem?
    @State private var showCamera = false
    @State private var image: UIImage?
    @State private var reading = false
    @State private var draft: LabelDraft?
    @State private var meal: Meal?
    @State private var message: String?
    @State private var error: String?
    @State private var saving = false
    @State private var queued = false
    @State private var showMore = false
    @State private var frontPick: PhotosPickerItem?
    @State private var showFrontCamera = false
    @State private var front: UIImage?
    @State private var readingFront = false
    @State private var frontNote: String?
    @FocusState private var nameFocused: Bool
    @State private var requestID = "lifeproto-label-" + UUID().uuidString.lowercased()

    private var mealNow: Meal { meal ?? Meal.at(store.clock.now) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                DetailHeader(title: draft == nil ? "Photo" : "Confirm the label",
                             subtitle: draft == nil ? "Choose what to capture" : "Name it, check the numbers, save")
                if let image, draft == nil {
                    Image(uiImage: image).resizable().scaledToFit().frame(maxHeight: 180)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                }
                if reading {
                    HStack { BrailleSpinner(); Text("Reading the label…").font(TypeScale.body) }
                } else if draft != nil {
                    confirmation
                } else if choosing || labelOnly {
                    photoSource
                } else {
                    Button { labelMode = true; choosing = true } label: {
                        BigChoice(symbol: "text.viewfinder", title: "Nutrition label", primary: true)
                    }.buttonStyle(.plain)
                    Button { labelMode = false; choosing = true } label: {
                        BigChoice(symbol: "fork.knife", title: "A meal or plate", primary: false)
                    }.buttonStyle(.plain)
                    .plusGated("A meal or plate", store: store)
                }
                if let error { Text(error).font(TypeScale.label).foregroundStyle(look.amber) }
                if let message { Text(message).font(TypeScale.label).foregroundStyle(look.mute) }
                if draft == nil && !reading && image != nil && labelMode {
                    Button("Enter label values manually") { draft = LabelDraft(LabelReading()); if let prefilledName { draft?.name = prefilledName } }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                }
            }
            .padding(.horizontal, 20).padding(.top, 8).padding(.bottom, 30)
        }
        .scrollIndicators(.hidden)
        .toolbarBackground(.hidden, for: .navigationBar)
        .background(SheetBackground().ignoresSafeArea())
        .onChange(of: pick) { _, item in
            guard let item else { return }
            Task {
                do {
                    guard let data = try await item.loadTransferable(type: Data.self), let photo = UIImage(data: data) else {
                        throw EntryError.invalid("This photo couldn't be opened. Choose another photo.")
                    }
                    await receive(photo)
                } catch { self.error = error.localizedDescription }
            }
        }
        .task {
            #if DEBUG
            // Review only: `--label-image <path>` feeds a photo in as if picked from Photos.
            if let path = LaunchArgs.value("--label-image"), let photo = UIImage(contentsOfFile: path) {
                labelMode = true; choosing = true
                await receive(photo)
            }
            #endif
        }
        .onChange(of: frontPick) { _, item in
            guard let item else { return }
            Task {
                if let data = try? await item.loadTransferable(type: Data.self), let photo = UIImage(data: data) { await readFront(photo) }
                frontPick = nil
            }
        }
        .fullScreenCover(isPresented: $showFrontCamera) {
            CameraPicker { photo in
                showFrontCamera = false
                if let photo { Task { await readFront(photo) } }
            }.ignoresSafeArea()
        }
        .fullScreenCover(isPresented: $showCamera) {
            CameraPicker { photo in
                showCamera = false
                if let photo { Task { await receive(photo) } }
            }.ignoresSafeArea()
        }
    }

    private var photoSource: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(labelMode ? "Nutrition label" : "A meal or plate").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
            if UIImagePickerController.isSourceTypeAvailable(.camera) {
                Button("Take a photo") { showCamera = true }.buttonStyle(RelayButton(kind: .primary, full: true))
            }
            PhotosPicker(selection: $pick, matching: .images) {
                BigChoice(symbol: "photo.on.rectangle", title: "Choose from Photos", primary: false)
            }.buttonStyle(.plain)
            if !labelOnly {
                Button("Back") { choosing = false; image = nil; message = nil; error = nil; pick = nil }
                    .buttonStyle(RelayButton(kind: .secondary, full: true))
            }
        }
    }

    private var confirmation: some View {
        let toCheck = LabelDraft.Field.allCases.filter { draft?.uncertain.contains($0) == true && $0.required }.count
        return VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                if let image {
                    Image(uiImage: image).resizable().scaledToFill().frame(width: 76, height: 96)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(RoundedRectangle(cornerRadius: 12, style: .continuous).strokeBorder(look.hairline))
                }
                VStack(alignment: .leading, spacing: 4) {
                    if let text = draft?.servingText, !text.isEmpty {
                        Text(text).font(TypeScale.secondary).foregroundStyle(look.ink)
                    }
                    Text(toCheck == 0 ? "All the main values were read clearly." : "\(toCheck) value\(toCheck == 1 ? "" : "s") to check.")
                        .font(TypeScale.label).foregroundStyle(toCheck == 0 ? look.mute : look.amber)
                }
                Spacer(minLength: 0)
            }
            frontRow
            Panel(padding: 16) {
                VStack(spacing: 0) {
                    TextField("", text: binding(\.name), prompt: Text("Food name, e.g. Oat cereal").foregroundStyle(look.amber.opacity(0.8)))
                        .font(TypeScale.body).foregroundStyle(look.ink).padding(.vertical, 10)
                        .focused($nameFocused)
                    Rule()
                    TextField("", text: binding(\.brand), prompt: Text("Brand (optional)").foregroundStyle(look.faint))
                        .font(TypeScale.body).foregroundStyle(look.ink).padding(.vertical, 10)
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "Per serving")
                Panel(padding: 16) {
                    VStack(spacing: 0) {
                        servingRow
                        ForEach([LabelDraft.Field.kcal, .protein, .carbs, .fat], id: \.self) { f in Rule(); labelField(f) }
                        DisclosureGroup(isExpanded: $showMore) {
                            VStack(spacing: 0) {
                                ForEach([LabelDraft.Field.saturatedFat, .fibre, .sugars, .sodium], id: \.self) { f in Rule(); labelField(f) }
                            }
                        } label: {
                            Text("Fibre, sugars, sodium").font(TypeScale.secondary).foregroundStyle(look.mute)
                        }
                        .tint(look.mute).padding(.top, 10)
                    }
                }
            }
            VStack(alignment: .leading, spacing: 6) {
                SectionHeader(title: "How much you had")
                Panel(padding: 16) {
                    VStack(spacing: 12) {
                        HStack(spacing: 12) {
                            TextField("", text: binding(\.amount), prompt: Text("1").foregroundStyle(look.faint))
                                .keyboardType(.decimalPad).font(.system(size: 20, weight: .medium).monospacedDigit())
                                .foregroundStyle(look.ink).frame(width: 70)
                            Picker("Amount unit", selection: binding(\.inServings)) {
                                Text("Servings").tag(true); Text(draft?.unit ?? "g").tag(false)
                            }.pickerStyle(.segmented)
                        }
                        Rule()
                        HStack {
                            Text("Log to").font(TypeScale.secondary).foregroundStyle(look.mute)
                            Spacer()
                            Menu {
                                ForEach(Meal.diaryOrder) { m in Button(m.title) { meal = m } }
                            } label: {
                                HStack(spacing: 4) { Text(mealNow.title); Image(systemName: "chevron.up.chevron.down").font(.system(size: 10, weight: .semibold)) }
                                    .font(.system(size: 15, weight: .medium)).foregroundStyle(look.accentInk)
                            }
                        }
                    }
                }
            }
            if saving { HStack { BrailleSpinner(); Text("Saving…").font(TypeScale.label).foregroundStyle(look.mute) } }
            if let why = saveBlocker { Text(why).font(TypeScale.label).foregroundStyle(look.amber) }
            Button(queued ? "Saved" : "Save and log to \(mealNow.title)") { save(log: true) }
                .buttonStyle(RelayButton(kind: .primary, full: true))
                .disabled(!canSave)
            HStack(spacing: 10) {
                Button("Save to my foods only") { save(log: false) }
                    .buttonStyle(RelayButton(kind: .secondary, full: true))
                    .disabled(!canSave)
                if !queued {
                    Button("Retake") { draft = nil; image = nil; pick = nil; error = nil; message = nil }
                        .buttonStyle(RelayButton(kind: .secondary, full: true))
                }
            }
            Text("The photo is kept with the food so you can check it later.")
                .font(TypeScale.caption).foregroundStyle(look.faint)
        }
        .disabled(saving || queued)
    }

    /// Second photo: the front of the package names the food (and, with ChatGPT, double-checks the table).
    @ViewBuilder private var frontRow: some View {
        if readingFront {
            HStack(spacing: 8) { BrailleSpinner(); Text("Reading the front…").font(TypeScale.label).foregroundStyle(look.mute) }
        } else if let front {
            HStack(spacing: 12) {
                Image(uiImage: front).resizable().scaledToFill().frame(width: 44, height: 56)
                    .clipShape(RoundedRectangle(cornerRadius: 8, style: .continuous))
                Text(frontNote ?? "Front added.").font(TypeScale.label).foregroundStyle(look.mute)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
            }
        } else {
            VStack(alignment: .leading, spacing: 8) {
                // The label can't say what the food is called; the front of the package can.
                if UIImagePickerController.isSourceTypeAvailable(.camera) {
                    Button { showFrontCamera = true } label: {
                        Label("Photograph the front for the name", systemImage: "camera").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(RelayButton(kind: .secondary, full: true))
                } else {
                    PhotosPicker(selection: $frontPick, matching: .images) {
                        Label("Add a photo of the front for the name", systemImage: "photo.on.rectangle").frame(maxWidth: .infinity)
                    }
                    .buttonStyle(RelayButton(kind: .secondary, full: true))
                }
                Text("Or type the name below.").font(TypeScale.caption).foregroundStyle(look.faint)
            }
        }
    }

    private func readFront(_ photo: UIImage) async {
        guard let current = draft else { return }
        front = photo; readingFront = true; defer { readingFront = false }
        let transport = store.chat.connection.isConnected ? store.chat.connection as ChatTransport : store.chat.demoTransport
        let r = await LabelFrontReader.read(front: photo, table: image, draft: current, transport: transport)
        if let name = r.name, !name.isEmpty, draft?.name.trimmingCharacters(in: .whitespaces).isEmpty ?? false { draft?.name = name }
        if let brand = r.brand, !brand.isEmpty, draft?.brand.trimmingCharacters(in: .whitespaces).isEmpty ?? false { draft?.brand = brand }
        for field in r.disagreements.keys { draft?.uncertain.insert(field) }
        var parts: [String] = []
        parts.append(r.name == nil ? "Couldn't read a name; type it below." : "Name filled in from the front.")
        if !r.disagreements.isEmpty {
            let list = r.disagreements.sorted { $0.key.rawValue < $1.key.rawValue }
                .map { "\($0.key.name.lowercased()) \(FoodDef.fmt($0.value))" }.joined(separator: ", ")
            parts.append("ChatGPT read \(list) differently: check those against the photo.")
        } else if r.source == .chatgpt { parts.append("ChatGPT's reading of the table matches.") }
        frontNote = parts.joined(separator: " ")
        if draft?.name.trimmingCharacters(in: .whitespaces).isEmpty == false { nameFocused = false }
    }

    private var servingRow: some View {
        HStack(spacing: 10) {
            rowTitle(.serving)
            Spacer()
            numberField(.serving)
            Menu {
                Button("g") { draft?.unit = "g" }; Button("mL") { draft?.unit = "mL" }
            } label: {
                HStack(spacing: 3) { Text(draft?.unit ?? "g"); Image(systemName: "chevron.up.chevron.down").font(.system(size: 9, weight: .semibold)) }
                    .font(TypeScale.secondary).foregroundStyle(look.accentInk).frame(width: 44, alignment: .leading)
            }
        }
        .padding(.vertical, 10)
    }

    /// Why Save is greyed out, said plainly (a silent disabled button looked like it was broken).
    private var saveBlocker: String? {
        guard !queued, !saving else { return nil }
        if store.live?.writesEnabled != true { return "Sign in to Life to save foods." }
        if draft?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true { return "Add a name above to save this food." }
        return nil
    }

    private var canSave: Bool {
        !saving && !queued && store.live?.writesEnabled == true && !(draft?.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty ?? true)
    }

    private func binding<T>(_ key: WritableKeyPath<LabelDraft, T>) -> Binding<T> {
        Binding(get: { (draft ?? LabelDraft(LabelReading()))[keyPath: key] }, set: { draft?[keyPath: key] = $0 })
    }

    private func labelField(_ field: LabelDraft.Field) -> some View {
        HStack(spacing: 10) {
            rowTitle(field)
            Spacer()
            numberField(field)
            Text(field.unit).font(TypeScale.secondary).foregroundStyle(look.mute).frame(width: 44, alignment: .leading)
        }
        .padding(.vertical, 10)
    }

    private func rowTitle(_ field: LabelDraft.Field) -> some View {
        let uncertain = draft?.uncertain.contains(field) == true
        return HStack(spacing: 6) {
            Text(field.name).font(TypeScale.body).foregroundStyle(look.ink)
            if uncertain { Text("check").font(TypeScale.caption).foregroundStyle(look.amber) }
        }
    }

    private func numberField(_ field: LabelDraft.Field) -> some View {
        let uncertain = draft?.uncertain.contains(field) == true
        return TextField("", text: Binding(get: { draft?.values[field] ?? "" },
                                           set: { draft?.values[field] = $0; draft?.uncertain.remove(field) }),
                         prompt: Text(field.required ? "needed" : "–").foregroundStyle(field.required ? look.amber : look.faint))
            .keyboardType(.decimalPad).multilineTextAlignment(.trailing)
            .font(.system(size: 17, weight: .medium).monospacedDigit())
            .foregroundStyle(uncertain ? look.amber : look.ink)
            .frame(width: 84)
            .padding(.vertical, 6).padding(.horizontal, 10)
            .background(RoundedRectangle(cornerRadius: 10, style: .continuous).fill(uncertain ? look.amber.opacity(0.12) : look.ink.opacity(0.05)))
    }

    private func receive(_ photo: UIImage) async {
        image = photo; error = nil; message = nil; pick = nil
        guard labelMode else { onPlatePhoto(photo); return }
        reading = true; defer { reading = false }
        do {
            let lines = try await LabelOCR.recognize(photo)
            draft = LabelDraft(NutritionLabelParser.parse(lines))
            if let prefilledName { draft?.name = prefilledName }
            if lines.isEmpty { message = "No text was readable. Enter the label values or choose a clearer photo." }
        } catch { self.error = error.localizedDescription }
    }

    /// A plate goes to Coach (ChatGPT can see the photo); Coach answers in today's stream and proposes the log,
    /// which waits for Approve. Nothing is saved from the photo alone.
    private func onPlatePhoto(_ image: UIImage) {
        guard store.chat.connection.isConnected || store.chat.demoTransport != nil else {
            error = "Eden needs your ChatGPT sign-in to read a plate. Connect it in Settings → ChatGPT, or log the food by name."
            return
        }
        guard !store.chat.busy else { error = "Eden is still answering. Try again in a moment."; return }
        guard let jpeg = Self.jpeg(image, maxSide: 1600, quality: 0.75) else { error = "This photo couldn't be prepared."; return }
        let thumb = Self.jpeg(image, maxSide: 360, quality: 0.6)
        store.chat.ltOpenDay(store.todayKey)
        // MacroFactor-style: name each food, match it to a real database entry with find_food and use that candidate's
        // numbers; only fall back to an Estimate when nothing matches. Photo apps undercount ~33% (NIH 2026), mostly
        // hidden fat, so ask about oil, butter or dressing when it matters.
        guard store.chat.send("Here's a photo of what I'm eating (\(mealNow.title.lowercased())). Identify each food and estimate "
                        + "its portion in grams. For each food call find_food and log the matching candidate with your grams; "
                        + "use an Estimate only when nothing matches. If cooking oil, butter, sauce or dressing could change "
                        + "the calories a lot, ask me one short question about it first. Then propose the log so I can fix "
                        + "the amounts and approve.",
                        photo: jpeg, thumb: thumb) else { return }
        store.ui.showCaptureSheet = false
    }

    private static func jpeg(_ image: UIImage, maxSide: CGFloat, quality: CGFloat) -> Data? {
        let scale = min(1, maxSide / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        return UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
            .jpegData(compressionQuality: quality)
    }

    private func save(log: Bool) {
        guard canSave, let draft, let image, let live = store.live, let writer = store.liveWriter else { return }
        saving = true; error = nil; message = nil
        Task {
            defer { saving = false }
            do {
                _ = try draft.payload(photo: nil) // Validate before retaining an image.
                let quantity = log ? try draft.quantity() : nil
                var reference: String?
                var photoFailure: String?
                do { reference = try await live.retainEvidence(jpeg: labelJPEG(image)) }
                catch { photoFailure = "Photo upload failed; queued without the photo. " + error.localizedDescription }
                let captured = try CapturedFood(requestID: requestID, payload: draft.payload(photo: reference))
                if let quantity {
                    let item = try captured.item(quantity: quantity, source: .label)
                    guard store.logFoods([item], meal: mealNow, trusted: false, toast: false) != nil else {
                        throw EntryError.invalid(live.issue ?? "The label could not be queued. Try again.")
                    }
                } else { writer.submit([captured.saveOnly]) }
                if let halfSavedID {
                    store.pendingLabelResolutions[requestID] = halfSavedID
                    store.save()
                    store.resolveSavedLabels()
                }
                queued = true
                message = photoFailure ?? (log ? "Saved and logged to \(mealNow.title)." : "Saved to your foods.")
            } catch { self.error = error.localizedDescription }
        }
    }

    private func labelJPEG(_ image: UIImage) throws -> Data {
        let scale = min(1, 2400 / max(image.size.width, image.size.height))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat(); format.scale = 1
        let upright = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        for quality in [0.9, 0.7, 0.5] {
            if let data = upright.jpegData(compressionQuality: quality), data.count <= 5_000_000 { return data }
        }
        throw EntryError.invalid("The photo could not be reduced to 5 MB.")
    }
}
