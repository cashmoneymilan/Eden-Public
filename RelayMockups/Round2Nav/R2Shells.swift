import SwiftUI

/// A tab root: own NavigationStack, nav bar hidden on the root page (pushed pages get the native back button).
struct R2TabRoot<C: View>: View {
    @Binding var path: [R2Dest]
    @ViewBuilder var content: C
    init(path: Binding<[R2Dest]> = .constant([]), @ViewBuilder content: () -> C) {
        _path = path
        self.content = content()
    }
    var body: some View {
        NavigationStack(path: $path) {
            content.toolbar(.hidden, for: .navigationBar)
                .navigationDestination(for: R2Dest.self) { d in
                    switch d { case .charts: R2ChartsPage() }
                }
        }
    }
}

// MARK: C: Today · Food · Training · Care + the orb as the search-role circle

/// Option C. The orb lives in the detached circle that iOS 26 gives a `Tab(role: .search)`. Selecting it doesn't switch
/// tabs: it opens Ask as a sheet, carrying the page you were on as a removable "About" chip.
struct R2ShellC: View {
    var frame: R2Frame
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @State private var tab: R2Tab
    @State private var askOpen: Bool
    @State private var detent: PresentationDetent
    @State private var sheetPath: [R2Dest]

    init(frame: R2Frame) {
        self.frame = frame
        let s = frame.screen
        _tab = State(initialValue: s == "ask-sheet" ? .food : (s == "training" ? .training : .today))
        _askOpen = State(initialValue: ["ask-sheet", "ask-home", "charts"].contains(s))
        _detent = State(initialValue: s == "ask-sheet" ? .medium : .large)
        _sheetPath = State(initialValue: s == "charts" ? [.charts] : [])
    }

    var body: some View {
        let selection = Binding<R2Tab>(get: { tab }, set: { new in
            if new == .ask { askOpen = true } else { tab = new }
        })
        TabView(selection: selection) {
            Tab("Today", systemImage: "sun.max", value: R2Tab.today) { R2TabRoot { R2Today(option: .c) } }
            Tab("Food", systemImage: "fork.knife", value: R2Tab.food) { R2TabRoot { FoodTab() } }
            Tab("Training", systemImage: "dumbbell", value: R2Tab.training) { R2TabRoot { TrainingTab() } }
            Tab("Care", systemImage: "heart.text.square", value: R2Tab.care) { R2TabRoot { CareTab() } }
            Tab(value: R2Tab.ask, role: .search) {
                Color.clear
            } label: {
                Label { Text("Ask") } icon: { Image(uiImage: OrbIcon.image(look)) }
            }
        }
        .sheet(isPresented: $askOpen) {
            NavigationStack(path: $sheetPath) {
                R2AskView(mode: .sheet, context: frame.screen == "ask-sheet" ? .food : nil, compact: detent == .medium,
                          onClose: { askOpen = false })
                    .navigationDestination(for: R2Dest.self) { _ in R2ChartsPage() }
            }
            .protoSheet(look, store: store)
            .presentationDetents([.medium, .large], selection: $detent)
            .presentationBackgroundInteraction(.enabled(upThrough: .medium))
        }
    }
}

// MARK: D: Today · Ask · You

struct R2ShellD: View {
    var frame: R2Frame
    @Environment(\.look) var look
    @State private var tab: R2Tab
    @State private var askPath: [R2Dest]

    init(frame: R2Frame) {
        self.frame = frame
        let s = frame.screen
        _tab = State(initialValue: s == "you" ? .you : (s == "ask" || s == "charts" ? .ask : .today))
        _askPath = State(initialValue: s == "charts" ? [.charts] : [])
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max", value: R2Tab.today) { R2TabRoot { R2Today(option: .d) } }
            Tab(value: R2Tab.ask) {
                R2TabRoot(path: $askPath) { R2AskView(mode: .tab, context: .today) }
            } label: {
                Label { Text("Ask") } icon: { Image(uiImage: OrbIcon.image(look, size: 26)) }
            }
            Tab("You", systemImage: "person.crop.circle", value: R2Tab.you) { R2TabRoot { R2YouTab() } }
        }
    }
}

// MARK: E: Today · Food · Ask (centre) · Training · Care

struct R2ShellE: View {
    var frame: R2Frame
    @Environment(\.look) var look
    @State private var tab: R2Tab
    @State private var askPath: [R2Dest]

    init(frame: R2Frame) {
        self.frame = frame
        let s = frame.screen
        _tab = State(initialValue: s == "food" ? .food : (s == "ask" || s == "charts" ? .ask : .today))
        _askPath = State(initialValue: s == "charts" ? [.charts] : [])
    }

    var body: some View {
        TabView(selection: $tab) {
            Tab("Today", systemImage: "sun.max", value: R2Tab.today) { R2TabRoot { R2Today(option: .e) } }
            Tab("Food", systemImage: "fork.knife", value: R2Tab.food) { R2TabRoot { FoodTab() } }
            Tab(value: R2Tab.ask) {
                R2TabRoot(path: $askPath) { R2AskView(mode: .tab, context: .today) }
            } label: {
                Label { Text("Ask") } icon: { Image(uiImage: OrbIcon.image(look, size: 26)) }
            }
            Tab("Training", systemImage: "dumbbell", value: R2Tab.training) { R2TabRoot { TrainingTab() } }
            Tab("Care", systemImage: "heart.text.square", value: R2Tab.care) { R2TabRoot { CareTab() } }
        }
    }
}
