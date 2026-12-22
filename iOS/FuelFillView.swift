import SwiftUI
import SirisKit

/// 0.21.0: a fill-up at the pump: litres, cost, odometer. Opened by the Fuel widget; Siri does it without this screen.
struct FuelFillView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var day = Date()
    @State private var litres = ""
    @State private var amount = ""
    @State private var km = ""
    @State private var full = true
    @State private var place = ""
    @State private var last: CarOverview.Odometer?
    @State private var saving = false
    @State private var error: String?
    @State private var saved: String?
    @FocusState private var focus: Field?

    enum Field { case litres, amount, km }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    number("Litres", "0.00", $litres, .litres)
                    number("Cost ($)", "0.00", $amount, .amount)
                    if let price = draft.price {
                        LabeledContent("A litre", value: "$" + String(format: "%.3f", price))
                    }
                    number("Odometer (km)", last.map { "\(Int($0.km)) last time" } ?? "Reading", $km, .km)
                    Toggle("Filled to the top", isOn: $full)
                } footer: {
                    Text("Fuel use is worked out from one full tank to the next, so the odometer and a full tank matter most.")
                }
                Section {
                    TextField("Where (if you like)", text: $place)
                    DatePicker("Date", selection: $day, in: ...Date(), displayedComponents: .date)
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                if let saved { Section { Label(saved, systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }
            }
            .navigationTitle("Fill-up")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }.disabled(saving || saved != nil)
                }
                ToolbarItemGroup(placement: .keyboard) {
                    Spacer()
                    Button(focus == .km ? "Done" : "Next") {
                        switch focus {
                        case .litres: focus = .amount
                        case .amount: focus = .km
                        default: focus = nil
                        }
                    }
                }
            }
            .task {
                focus = .litres
                last = (try? await model.api.carOverview())?.odometer
            }
        }
    }

    private func number(_ label: String, _ hint: String, _ text: Binding<String>, _ field: Field) -> some View {
        LabeledContent(label) {
            TextField(hint, text: text).keyboardType(.decimalPad).multilineTextAlignment(.trailing).focused($focus, equals: field)
        }
    }

    private var draft: FillDraft {
        FillDraft(date: CarDay.string(day), litres: CarTripView.number(litres), amount: CarTripView.number(amount),
                  km: CarTripView.number(km), full: full, where: place.trimmingCharacters(in: .whitespaces))
    }

    private func save() async {
        let fill = draft
        // Something typed that isn't a number isn't quietly left out.
        if !km.trimmingCharacters(in: .whitespaces).isEmpty, fill.km == nil { error = "The odometer reading in km."; return }
        let today = Calendar.current.isDateInToday(day)
        if let problem = fill.problem(last: today ? last?.km : nil) { error = problem; return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            try await model.api.addFill(fill)
            saved = "Logged " + fill.summary
            focus = nil
            try? await Task.sleep(nanoseconds: 1_400_000_000)
            dismiss()
        } catch {
            self.error = "Not saved: \(error.localizedDescription)"
        }
    }
}
