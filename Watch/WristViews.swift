import SwiftUI
import SirisKit

/// 0.31.0: SirisOS's home screen on the Watch: readiness, battery and strain, then what you can do.
struct WristHome: View {
    @EnvironmentObject var wrist: WristModel

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                WristRings(face: wrist.today)
                if let strain = wrist.today?.strain, let aim = strain.aim {
                    Text("Strain: \(aim.lowercased())").font(.caption2).foregroundStyle(Siris.ink3)
                }
                WristNote()
                row(.ask, "Ask SirisAI", "mic.fill", Siris.accent, nil)
                row(.habits, "Habits", "checkmark.circle.fill", Siris.mint, wrist.today?.habitsLine)
                row(.water, "Water", "drop.fill", Siris.accentStrong, wrist.today?.canLog == true ? wrist.today?.waterLine : nil)
                row(.tags, "Last night", "moon.zzz.fill", Siris.brain, tagsLine)
                row(.workout, "Workout", "dumbbell.fill", Siris.warning, nil)
            }
        }
        .navigationTitle("SirisOS")
        .containerBackground(Siris.glow(), for: .navigation)
    }

    private var tagsLine: String? {
        guard let tags = wrist.tags else { return nil }
        let on = tags.list.filter(\.on).count
        return on == 0 ? nil : "\(on) on"
    }

    private func row(_ page: WristPage, _ title: String, _ symbol: String, _ tint: Color, _ detail: String?) -> some View {
        NavigationLink(value: page) {
            HStack(spacing: 8) {
                Image(systemName: symbol).foregroundStyle(tint).frame(width: 22)
                Text(title).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Siris.ink)
                Spacer(minLength: 4)
                if let detail { Text(detail).font(.caption2).foregroundStyle(Siris.ink2).lineLimit(1) }
            }
            .glassCard(radius: 16, padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }
}

/// Anything that needs saying: taps still waiting, or why the numbers are old.
struct WristNote: View {
    @EnvironmentObject var wrist: WristModel

    var body: some View {
        if let text {
            Text(text).font(.caption2).foregroundStyle(wrist.problem == nil ? Siris.ink3 : Siris.warning)
                .multilineTextAlignment(.center).frame(maxWidth: .infinity)
        }
    }

    private var text: String? {
        if let problem = wrist.problem { return problem }
        let n = wrist.state.waiting.count
        if n > 0 { return n == 1 ? "1 tap waiting to reach SirisOS." : "\(n) taps waiting to reach SirisOS." }
        return wrist.today == nil && wrist.refreshing ? "Getting today's numbers…" : nil
    }
}

struct WristRings: View {
    let face: WristFace?

    var body: some View {
        HStack(alignment: .top, spacing: 6) {
            WristRing(name: "Ready", value: face?.readiness?.score, of: 100, tint: Siris.accent)
            WristRing(name: "Battery", value: face?.battery?.now, of: 100, tint: Siris.mint)
            WristRing(name: "Strain", value: face?.strain?.today, of: 21, tint: Siris.ink, decimals: true)
        }
    }
}

struct WristRing: View {
    let name: String
    let value: Double?
    let of: Double
    let tint: Color
    var decimals = false

    private var figure: String {
        guard let value else { return "–" }
        return decimals ? Glance.number(value) : "\(Int(value.rounded()))"
    }

    var body: some View {
        VStack(spacing: 3) {
            ZStack {
                Circle().stroke(Siris.hairline, lineWidth: 5)
                Circle().trim(from: 0, to: min(max((value ?? 0) / of, 0), 1))
                    .stroke(tint, style: StrokeStyle(lineWidth: 5, lineCap: .round))
                    .rotationEffect(.degrees(-90))
                Text(figure).font(.system(.body, design: .rounded).weight(.bold).monospacedDigit())
                    .foregroundStyle(Siris.ink).lineLimit(1).minimumScaleFactor(0.6).padding(7)
            }
            .aspectRatio(1, contentMode: .fit)
            .padding(3)
            Text(name).font(.caption2).foregroundStyle(Siris.ink2).lineLimit(1).minimumScaleFactor(0.7)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(name == "Ready" ? "Readiness" : name)
        .accessibilityValue(value == nil ? "Not known yet" : figure)
    }
}

/// The page a row, or a tap on the watch face, opens.
struct WristPageView: View {
    let page: WristPage

    var body: some View {
        switch page {
        case .habits: HabitsPage()
        case .water: WaterPage()
        case .tags: TagsPage()
        case .ask: AskPage()
        case .workout: StartView()
        }
    }
}

/// One thing to tick: the whole row is the button.
struct TickRow: View {
    let title: String
    var detail: String?
    let on: Bool
    let tint: Color
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 8) {
                Image(systemName: on ? "checkmark.circle.fill" : "circle").font(.title3).foregroundStyle(on ? tint : Siris.ink3)
                VStack(alignment: .leading, spacing: 1) {
                    Text(title).font(.system(.body, design: .rounded).weight(.semibold)).foregroundStyle(Siris.ink).lineLimit(2)
                    if let detail { Text(detail).font(.caption2).foregroundStyle(Siris.ink3) }
                }
                Spacer(minLength: 0)
            }
            .glassCard(radius: 16, padding: 10)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(on ? .isSelected : [])
    }
}

/// Today's habits. Only a tap ticks one (the meditation habit also ticks from Apple Health, as in SirisOS).
struct HabitsPage: View {
    @EnvironmentObject var wrist: WristModel

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                WristNote()
                if let face = wrist.today, !face.habits.isEmpty {
                    ForEach(face.habits) { h in
                        TickRow(title: h.name, detail: h.streak > 1 ? "\(h.streak) in a row" : nil, on: h.done, tint: Siris.mint) { wrist.toggle(h) }
                    }
                } else {
                    Text(wrist.today == nil ? "Today's habits aren't here yet." : "No habits today.").font(.footnote).foregroundStyle(Siris.ink2)
                }
            }
        }
        .navigationTitle("Habits")
        .containerBackground(Siris.glow(Siris.mintDeep), for: .navigation)
    }
}

struct WaterPage: View {
    @EnvironmentObject var wrist: WristModel

    var body: some View {
        ScrollView {
            VStack(spacing: 8) {
                WristNote()
                if let face = wrist.today, face.canLog {
                    Text(face.waterLine).font(.system(size: 32, weight: .bold, design: .rounded).monospacedDigit())
                        .foregroundStyle(Siris.ink).contentTransition(.numericText())
                    Text("today").font(.caption2).foregroundStyle(Siris.ink3)
                    HStack(spacing: 6) {
                        ForEach([250, 500], id: \.self) { ml in
                            Button { withAnimation(.snappy) { wrist.water(ml) } } label: {
                                Text("+\(ml)").lineLimit(1).minimumScaleFactor(0.6)
                            }
                            .buttonStyle(SirisButtonStyle())
                            .accessibilityLabel("Add \(ml) millilitres")
                        }
                    }
                    if let last = wrist.lastWater {
                        Button("Take back \(last) ml") { withAnimation(.snappy) { wrist.water(-last) } }
                            .buttonStyle(.plain).font(.footnote).foregroundStyle(Siris.ink2).padding(.vertical, 6)
                    }
                } else {
                    Text("Water can't be logged just now.").font(.footnote).foregroundStyle(Siris.ink2)
                }
            }
        }
        .onAppear { wrist.forgetLastWater() }
        .navigationTitle("Water")
        .containerBackground(Siris.glow(Siris.accentStrong), for: .navigation)
    }
}

/// Last night's sleep tags, the same list as the morning card.
struct TagsPage: View {
    @EnvironmentObject var wrist: WristModel
    @State private var showingAll = false

    var body: some View {
        ScrollView {
            VStack(spacing: 6) {
                WristNote()
                if let tags = wrist.tags, !tags.list.isEmpty {
                    ForEach(tags.list.filter { showingAll || $0.front || $0.on }) { t in
                        TickRow(title: t.label, detail: t.fromHealth && t.on ? "From Apple Health" : nil, on: t.on, tint: Siris.brain) { wrist.toggle(t) }
                    }
                    if !showingAll, tags.list.contains(where: { !$0.front && !$0.on }) {
                        Button("More") { showingAll = true }
                            .buttonStyle(.plain).font(.footnote).foregroundStyle(Siris.ink2).padding(.vertical, 6)
                    }
                } else {
                    Text("Last night's tags aren't here yet.").font(.footnote).foregroundStyle(Siris.ink2)
                }
            }
        }
        .navigationTitle("Last night")
        .containerBackground(Siris.glow(Siris.brain), for: .navigation)
    }
}

/// Say it, and SirisAI answers here. Anything that needs an OK shows exactly what it would do first.
struct AskPage: View {
    @EnvironmentObject var wrist: WristModel
    @State private var typingPIN = false

    var body: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 8) {
                    if wrist.lines.isEmpty {
                        Text("Ask anything, like \u{201C}turn the lounge off\u{201D} or \u{201C}remind me to call the bank\u{201D}.")
                            .font(.footnote).foregroundStyle(Siris.ink2)
                    }
                    ForEach(wrist.lines) { line in
                        if line.mine {
                            Text(line.text).font(.footnote).foregroundStyle(Siris.ink2)
                                .frame(maxWidth: .infinity, alignment: .trailing).multilineTextAlignment(.trailing)
                        } else {
                            Text(line.text).font(.body).foregroundStyle(Siris.ink).glassCard(radius: 16, padding: 10)
                        }
                    }
                    if wrist.thinking {
                        HStack(spacing: 8) {
                            ProgressView().frame(width: 22, height: 22)
                            Text("SirisAI is on it").font(.footnote).foregroundStyle(Siris.ink2)
                        }
                    }
                    if let confirm = wrist.confirm { card(confirm) }
                    if !wrist.thinking && wrist.confirm == nil {
                        TextFieldLink(prompt: Text("Ask SirisAI")) {
                            Label(wrist.lines.isEmpty ? "Ask SirisAI" : "Reply", systemImage: "mic.fill")
                        } onSubmit: { wrist.ask($0) }
                        .buttonStyle(SirisButtonStyle())
                        if !wrist.lines.isEmpty {
                            Button("New chat") { wrist.newChat() }
                                .buttonStyle(.plain).font(.footnote).foregroundStyle(Siris.ink2)
                                .frame(maxWidth: .infinity).padding(.vertical, 6)
                        }
                    }
                    Color.clear.frame(height: 1).id("end")
                }
            }
            .onChange(of: wrist.lines.last?.id) { _, _ in
                // A long answer starts at its first line.
                if let last = wrist.lines.last { withAnimation { scroll.scrollTo(last.id, anchor: .top) } }
            }
        }
        .navigationTitle("SirisAI")
        .containerBackground(Siris.glow(), for: .navigation)
        .sheet(isPresented: $typingPIN) { PINPad { wrist.answer(yes: true, pin: $0) } }
    }

    private func card(_ c: WristAnswer.Confirm) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("SirisAI wants your OK").font(.caption2.weight(.semibold)).foregroundStyle(Siris.warning)
            Text(c.title).font(.system(.headline, design: .rounded)).foregroundStyle(Siris.ink)
            if !c.details.isEmpty { Text(c.details).font(.footnote).foregroundStyle(Siris.ink2) }
            if !c.note.isEmpty { Text(c.note).font(.footnote).foregroundStyle(Siris.warning) }
            Button(c.needsPIN ? "Enter PIN" : "Run it") {
                if c.needsPIN { typingPIN = true } else { wrist.answer(yes: true) }
            }
            .buttonStyle(SirisButtonStyle(tint: Siris.mint))
            Button("Don't") { wrist.answer(yes: false) }
                .buttonStyle(.plain).font(.body).foregroundStyle(Siris.ink2)
                .frame(maxWidth: .infinity).padding(.vertical, 8).contentShape(Rectangle())
        }
        .glassCard(radius: 16, padding: 10)
    }
}

/// SirisAI's approval PIN. Only dots show, and it's forgotten as soon as it's sent.
struct PINPad: View {
    let onDone: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var pin = ""

    private let keys = ["1", "2", "3", "4", "5", "6", "7", "8", "9", "⌫", "0", "✓"]

    var body: some View {
        VStack(spacing: 4) {
            Text(pin.isEmpty ? "SirisAI's PIN" : String(repeating: "•", count: pin.count))
                .font(.system(.body, design: .rounded).weight(.bold)).foregroundStyle(pin.isEmpty ? Siris.ink3 : Siris.accent)
                .lineLimit(1).minimumScaleFactor(0.5)
                .accessibilityLabel(pin.isEmpty ? "SirisAI's PIN" : "\(pin.count) digits")
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 3), count: 3), spacing: 3) {
                ForEach(keys, id: \.self) { key in
                    Button { press(key) } label: {
                        Text(key).font(.system(.body, design: .rounded).weight(.semibold))
                            .foregroundStyle(key == "✓" ? Siris.mint : Siris.ink)
                            .frame(maxWidth: .infinity, minHeight: 28)
                            .background(RoundedRectangle(cornerRadius: 8).fill(Siris.glassFill))
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(key == "✓" && pin.isEmpty)
                    .accessibilityLabel(key == "⌫" ? "Delete" : key == "✓" ? "Send" : key)
                }
            }
        }
        .padding(.horizontal, 2)
        .onDisappear { pin = "" }
    }

    private func press(_ key: String) {
        switch key {
        case "⌫": pin = String(pin.dropLast())
        case "✓":
            let typed = pin
            pin = ""
            dismiss()
            onDone(typed)
        default: if pin.count < 32 { pin += key }
        }
    }
}
