import SwiftUI
import AuthenticationServices

// MARK: Welcome

struct WelcomeView: View {
    @Environment(\.look) var look
    var body: some View {
        ZStack {
            PageBackground()
            VStack(spacing: 0) {
                Spacer()
                OrbView(state: .idle, size: 168).appear()
                VStack(spacing: 12) {
                    Text("Life").font(.system(size: 60, weight: .regular, design: .serif)).foregroundStyle(look.ink)
                    Text("Food, training, sleep and care in one place, with a coach that knows all of it.")
                        .font(.system(size: 17)).foregroundStyle(look.mute).multilineTextAlignment(.center)
                        .frame(maxWidth: 300)
                }
                .padding(.top, 30)
                .appear(0.08)
                Spacer()
                VStack(spacing: 14) {
                    SignInWithAppleButton(.signIn, onRequest: { _ in }, onCompletion: { _ in })
                        .signInWithAppleButtonStyle(look.isGlass ? .black : .white)
                        .frame(height: 54)
                        .clipShape(RoundedRectangle(cornerRadius: 14, style: .continuous))
                    Text("Your data stays in your Life workbook. Connect ChatGPT for Eden after you sign in.")
                        .font(TypeScale.caption).foregroundStyle(look.faint).multilineTextAlignment(.center)
                        .frame(maxWidth: 290)
                }
                .padding(.horizontal, 28).padding(.bottom, 24)
                .appear(0.14)
            }
        }
    }
}

// MARK: Account

struct AccountView: View {
    @State private var material = 0
    @State private var accent = 0
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "Account", subtitle: "Sample account").appear()

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Eden")
                Panel {
                    HStack(spacing: 14) {
                        OrbView(state: .idle, size: 44)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("ChatGPT").font(TypeScale.bodyMedium).foregroundStyle(look.ink)
                            HStack(spacing: 6) {
                                Circle().fill(look.good).frame(width: 6, height: 6)
                                Text("Connected · Personal plan").font(TypeScale.label).foregroundStyle(look.mute)
                            }
                        }
                        Spacer()
                    }
                    Rule().padding(.vertical, 12)
                    Line(title: "Model", chevron: true) { Text("Thinking").font(TypeScale.body).foregroundStyle(look.mute) }
                    Rule()
                    Line(title: "Memory", detail: "8 facts", chevron: true)
                    Rule()
                    Line(title: "Save small logs automatically", detail: "After a 3-second countdown. Targets and plans always ask.") {
                        Toggle("", isOn: .constant(true)).labelsHidden()
                    }
                }
            }
            .appear(0.03)

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Sources")
                VStack(spacing: 0) {
                    src("WHOOP", "Sleep, recovery, strain · 9:31 AM", true); Rule(inset: 34)
                    src("Apple Health", "Steps, heart rate · just now", true); Rule(inset: 34)
                    src("RENPHO scale", "Weight, body fat · 7:02 AM", true); Rule(inset: 34)
                    src("Life workbook", "Plan, history, records · 9:38 AM", true)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Gyms", action: "Add")
                VStack(spacing: 0) {
                    Line(symbol: "building.2", title: "Northside Strength Club", detail: "Home gym · plates in lb", chevron: true); Rule(inset: 34)
                    Line(symbol: "building.2", title: "Harbor Fitness", detail: "When travelling · dumbbells to 100 lb", chevron: true)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Data")
                VStack(spacing: 0) {
                    NavigationLink(value: Route.sync) {
                        Line(symbol: "arrow.triangle.2.circlepath", title: "Sync", detail: "2 saves waiting", chevron: true)
                    }
                    .buttonStyle(.plain)
                    Rule(inset: 34)
                    Line(symbol: "square.and.arrow.up", title: "Export my data", detail: "CSV or JSON · everything in Life", chevron: true)
                }
                .padding(.horizontal, 4)
            }

            VStack(alignment: .leading, spacing: 12) {
                SectionHeader(title: "Look")
                Panel(padding: 16) {
                    HStack { Text("Surface").font(TypeScale.body).foregroundStyle(look.ink); Spacer()
                        Picker("", selection: $material) { Text("Black").tag(0); Text("White glass").tag(1) }.pickerStyle(.segmented).frame(width: 200) }
                    Rule().padding(.vertical, 12)
                    HStack { Text("Accent").font(TypeScale.body).foregroundStyle(look.ink); Spacer()
                        Picker("", selection: $accent) { Text("Green").tag(0); Text("Indigo").tag(1) }.pickerStyle(.segmented).frame(width: 200) }
                }
            }
            .id("look")

            Button("Sign out") {}.buttonStyle(RelayButton(kind: .secondary, full: true, destructive: true))
        }
        .onAppear {
            material = look.isGlass ? 1 : 0
            accent = look.accentKind == .green ? 0 : 1
        }
    }
    func src(_ n: String, _ d: String, _ ok: Bool) -> some View {
        HStack(spacing: 12) {
            Circle().fill(ok ? look.good : look.amber).frame(width: 7, height: 7).frame(width: 22)
            VStack(alignment: .leading, spacing: 2) {
                Text(n).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
        }
        .padding(.vertical, 11)
    }
}

// MARK: Model picker

struct ModelPickerSheet: View {
    @State private var sel = 2
    @Environment(\.look) var look
    let options = ["Instant", "Standard", "Thinking", "Pro"]
    let notes = ["Fastest. Good for quick logs.", "Everyday questions.", "Weighs your history before answering. About 20 seconds.", "Deepest reasoning. Slow, uses more of your plan."]
    var body: some View {
        NavigationStack {
            VStack(spacing: 18) {
                VStack(spacing: 3) {
                    Text("Eden's model").font(TypeScale.sheetTitle).foregroundStyle(look.ink)
                    Text("ChatGPT · Personal plan").font(TypeScale.subtitle).foregroundStyle(look.mute)
                }
                ThinkingWheel(options: options, selection: $sel)
                Text(notes[sel]).font(TypeScale.secondary).foregroundStyle(look.mute).multilineTextAlignment(.center)
                    .frame(maxWidth: 280).frame(height: 40)
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Plan usage this week").font(TypeScale.label).foregroundStyle(look.mute)
                        Spacer()
                        Text("38%").font(TypeScale.label.monospacedDigit()).foregroundStyle(look.ink)
                    }
                    Ticks(value: 38, target: 80, color: look.accent, count: 48, height: 16, arch: true)
                    Text("Resets Monday").font(TypeScale.caption).foregroundStyle(look.faint)
                }
                .padding(16).relaySurface(radius: 16)
            }
            .padding(.horizontal, 20).padding(.top, 0)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") {}.fontWeight(.medium) } }
            .navigationBarTitleDisplayMode(.inline)
        }
        .presentationDetents([.fraction(0.6)])
    }
}

// MARK: Sync queue

struct SyncQueueView: View {
    @Environment(\.look) var look
    var body: some View {
        Page {
            DetailHeader(title: "Sync", subtitle: "Saves wait on this iPhone until Life confirms them").appear()
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Waiting", detail: "2")
                VStack(spacing: 0) {
                    HStack(spacing: 12) {
                        BrailleSpinner(size: 15)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Lunch · Chicken burrito bowl").font(TypeScale.body).foregroundStyle(look.ink)
                            Text("Saving… sent 4 s ago").font(TypeScale.label).foregroundStyle(look.mute)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 11)
                    Rule(inset: 30)
                    HStack(spacing: 12) {
                        Image(systemName: "icloud.and.arrow.up").font(.system(size: 14)).foregroundStyle(look.mute).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Weight · 178.4 lb").font(TypeScale.body).foregroundStyle(look.ink)
                            Text("Queued offline at 7:02 AM · sends when you're back").font(TypeScale.label).foregroundStyle(look.mute)
                        }
                        Spacer()
                    }
                    .padding(.vertical, 11)
                }
                .padding(.horizontal, 4)
            }
            VStack(alignment: .leading, spacing: 10) {
                SectionHeader(title: "Needs you", detail: "1")
                Panel {
                    HStack(spacing: 8) {
                        Circle().fill(look.amber).frame(width: 7, height: 7)
                        Text("Life couldn't save this").font(TypeScale.label).foregroundStyle(look.amber)
                    }
                    Text("Fish oil · 2 g").font(TypeScale.serifMid).foregroundStyle(look.ink).padding(.top, 8)
                    Text("The record had no time. Pick when you took it, or discard it.")
                        .font(TypeScale.label).foregroundStyle(look.mute).padding(.top, 4)
                    HStack(spacing: 10) {
                        Button("Discard") {}.buttonStyle(RelayButton(kind: .secondary, full: true, destructive: true))
                        Button("Pick a time") {}.buttonStyle(RelayButton(kind: .primary, full: true))
                    }
                    .padding(.top, 16)
                }
                .overlay(RoundedRectangle(cornerRadius: 20, style: .continuous).strokeBorder(look.amber.opacity(0.45)))
            }
            VStack(alignment: .leading, spacing: 4) {
                SectionHeader(title: "Saved today", detail: "6")
                VStack(spacing: 0) {
                    done("Upper A workout", "10:12 AM · 17 sets"); Rule(inset: 30)
                    done("Core Power Elite", "10:31 AM"); Rule(inset: 30)
                    done("Creatine, Vitamin D3", "8:02 AM"); Rule(inset: 30)
                    done("Breakfast · 4 foods", "7:48 AM")
                }
                .padding(.horizontal, 4)
            }
        }
    }
    func done(_ t: String, _ d: String) -> some View {
        HStack(spacing: 12) {
            Image(systemName: "checkmark").font(.system(size: 13, weight: .semibold)).foregroundStyle(look.good).frame(width: 18)
            VStack(alignment: .leading, spacing: 2) {
                Text(t).font(TypeScale.body).foregroundStyle(look.ink)
                Text(d).font(TypeScale.label).foregroundStyle(look.mute)
            }
            Spacer()
        }
        .padding(.vertical, 11)
    }
}
