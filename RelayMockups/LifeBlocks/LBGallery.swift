import SwiftUI

// DEBUG review gallery for the shared Life blocks.
//
//   --lb-gallery [1|2|3]   every block (or one page of them) on the live store, in the current look
//                          (combine with --look black|glass, --pretend morning|evening, --start-workout, --qa-scroll,
//                          --lb-drop lunch to remove today's lunch from the sample diary)
//
// Blocks that have nothing to show (no pattern, nothing missed) say why, in a faint debug line.

enum LBGallery {
    /// nil unless launched with `--lb-gallery` in a Debug build; 0 = all pages.
    static let page: Int? = {
        #if DEBUG
        guard LaunchArgs.has("--lb-gallery") else { return nil }
        return LaunchArgs.value("--lb-gallery").flatMap(Int.init) ?? 0
        #else
        return nil
        #endif
    }()
}

struct LBGalleryRoot: View {
    var page: Int
    @Environment(AppStore.self) private var store
    @Environment(\.colorScheme) private var systemScheme

    var body: some View {
        let look = store.settings.look(system: systemScheme)
        LBGalleryPage(page: page)
            .environment(\.look, look)
            .tint(look.accentInk)
            .preferredColorScheme(store.settings.preferredScheme)
            .captureHost(toastInset: 24)
            .overlay(alignment: .topLeading) {
                ProtoMark().environment(\.look, look)
                    .padding(.leading, 38).padding(.top, 46).ignoresSafeArea().allowsHitTesting(false)
            }
            .task {
                // `--lb-drop lunch` takes today's lunch out of the sample diary so the missed-log card can be reviewed.
                if let m = LaunchArgs.value("--lb-drop").flatMap(Meal.init(rawValue:)) {
                    for e in store.food.entries(on: store.todayKey, meal: m) { store.food.remove(e.id) }
                    UserDefaults.standard.removeObject(forKey: "lb.skippedMeals")
                }
                await LaunchActions.run(store)
            }
    }
}

private struct LBGalleryPage: View {
    var page: Int
    @Environment(AppStore.self) private var store
    @Environment(\.look) var look
    @AppStorage("lb.skippedMeals") private var skipped = ""

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Life blocks").font(TypeScale.pageTitle).foregroundStyle(look.ink)
                    Text("\(store.clock.dayTitle) · \(store.clock.timeText)\(page > 0 ? " · page \(page)" : "")")
                        .font(TypeScale.subtitle).foregroundStyle(look.mute)
                }
                .padding(.top, 6)
                if page == 0 || page == 1 { pageOne }
                if page == 0 || page == 2 { pageTwo }
                if page == 0 || page == 3 { pageThree }
            }
            .padding(.horizontal, 18).padding(.bottom, 40)
        }
        .scrollIndicators(.hidden)
        .background(PageBackground())
    }

    @ViewBuilder var pageOne: some View {
        label("LBGlanceStrip")
        LBGlanceStrip()
        label("LBPlanBlock")
        LBPlanBlock()
        label("LBMealChip")
        let today = store.food.entries(on: store.todayKey)
        if today.isEmpty { absent("no meals logged today") }
        ForEach(today.prefix(4)) { LBMealChip(entry: $0) }
    }

    @ViewBuilder var pageTwo: some View {
        label("LBMissedLogCard")
        if LBMissedLogCard.missed(store, skipped: skipped) == nil { absent("no meal window passed without a log") }
        LBMissedLogCard()
        label("LBCheckInBlock")
        LBCheckInBlock()
        label("LBPatternCard")
        if LBBedtimePattern.find(store) == nil { absent("fewer than 14 nights or no clear difference") }
        LBPatternCard()
    }

    @ViewBuilder var pageThree: some View {
        label("LBTomorrowPlan")
        LBTomorrowPlan()
        label("WorkoutCardBlock (existing)")
        WorkoutCardBlock(spec: WorkoutCardSpec(routine: ""))
        label("PageLinkBlock (existing)")
        PageLinkBlock(spec: PageLinkSpec(page: .food_day, day: store.todayKey))
    }

    func label(_ t: String) -> some View {
        Text(t).font(.system(size: 11, weight: .medium, design: .monospaced)).foregroundStyle(look.faint).padding(.bottom, -14)
    }
    func absent(_ why: String) -> some View {
        Text("absent: \(why)").font(.system(size: 11, design: .monospaced)).foregroundStyle(look.faint)
    }
}
