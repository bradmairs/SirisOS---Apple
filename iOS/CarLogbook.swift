import PhotosUI
import SwiftUI
import UIKit
import SirisKit

/// 0.13.0: the car logbook from the Home Screen (SirisOS 12.33 and 12.34). Press and hold the SirisOS icon:
/// "Log a work trip" takes the odometer readings, and "Car receipt" photographs a fuel docket (or picks receipts from
/// Photos) for SirisAI to read into an expense. Both also run from Siri and Shortcuts.

/// Which car screen to show over SirisOS.
enum CarSheet: String, Identifiable {
    case trip, receipt, fuel
    case photos  // 0.29.0: receipts from Apple Photos
    var id: String { rawValue }
}

/// A work trip: start and end odometer, where and why. Starts from the last reading and the usual trip.
struct CarTripView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var trip = TripDraft(date: CarDay.string(Date()))
    @State private var day = Date()
    @State private var start = ""
    @State private var end = ""
    @State private var loading = true
    @State private var saving = false
    @State private var error: String?
    @State private var saved: String?
    @FocusState private var focus: Field?

    enum Field { case start, end }

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    DatePicker("Date", selection: $day, in: ...Date(), displayedComponents: .date)
                    LabeledContent("Start km") {
                        TextField(loading ? "…" : "Odometer", text: $start).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .focused($focus, equals: .start)
                    }
                    LabeledContent("End km") {
                        TextField("Odometer", text: $end).keyboardType(.decimalPad).multilineTextAlignment(.trailing)
                            .focused($focus, equals: .end)
                    }
                    if let km = draft.km, draft.problem == nil {
                        LabeledContent("Trip", value: "\(km.formatted()) km")
                    }
                } footer: {
                    Text("The start is where your last trip or reading ended. Check it against the dash.")
                }
                Section("Where and why") {
                    TextField("Destination", text: $trip.destination)
                    TextField("Purpose", text: $trip.purpose)
                }
                if let error { Section { Text(error).foregroundStyle(.red) } }
                if let saved { Section { Label(saved, systemImage: "checkmark.circle.fill").foregroundStyle(.green) } }
            }
            .navigationTitle("Work trip")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Close") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button(saving ? "Saving…" : "Save") { Task { await save() } }
                        .disabled(saving || loading || saved != nil)
                }
            }
            .task { await load() }
        }
    }

    private var draft: TripDraft {
        var t = trip
        t.date = CarDay.string(day)
        t.start_km = Self.number(start)
        t.end_km = Self.number(end)
        return t
    }

    static func number(_ text: String) -> Double? {
        Double(text.replacingOccurrences(of: ",", with: "").replacingOccurrences(of: " ", with: ""))
    }

    private func load() async {
        defer { loading = false }
        do {
            let found = try await model.api.carStart()
            trip = TripDraft.from(found, on: day)
            if let km = found.latest_km { start = km.formatted(.number.grouping(.never)) }
            focus = start.isEmpty ? .start : .end
        } catch {
            self.error = "Couldn't get the last reading from SirisOS (\(error.localizedDescription)). You can still type both."
            focus = .start
        }
    }

    private func save() async {
        let t = draft
        if let problem = t.problem { error = problem; return }
        saving = true
        error = nil
        defer { saving = false }
        do {
            let done = try await model.api.addCarTrip(t)
            saved = "Logged \(done.km.formatted()) km" + ((done.destination ?? "").isEmpty ? "." : " to \(done.destination!).")
            try? await Task.sleep(nanoseconds: 1_200_000_000)
            dismiss()
        } catch {
            self.error = "Not saved: \(error.localizedDescription)"
        }
    }
}

/// A fuel docket or receipt: photographed now, or picked from Photos, each read by SirisAI into a car expense.
struct CarReceiptView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State private var camera = false
    @State private var picked: [PhotosPickerItem] = []
    @State private var results: [String] = []
    @State private var busy: String?
    let openCamera: Bool

    var body: some View {
        NavigationStack {
            Form {
                Section {
                    if UIImagePickerController.isSourceTypeAvailable(.camera) {
                        Button { camera = true } label: { Label("Take a photo", systemImage: "camera") }
                    }
                    PhotosPicker(selection: $picked, maxSelectionCount: 20, matching: .images) {
                        Label("Choose from Photos", systemImage: "photo.on.rectangle")
                    }
                } footer: {
                    Text("SirisAI reads each one (the shop, the date, the total) and adds it to the car logbook, marked to check.")
                }
                if let busy { Section { HStack { ProgressView(); Text(busy) } } }
                if !results.isEmpty {
                    Section("Read") { ForEach(results, id: \.self) { Text($0) } }
                }
            }
            .navigationTitle("Car receipt")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar { ToolbarItem(placement: .confirmationAction) { Button("Done") { dismiss() } } }
            .fullScreenCover(isPresented: $camera) {
                CameraPicker { image in
                    camera = false
                    if let image, let data = Self.jpeg(image) { Task { await send([data]) } }
                }
                .ignoresSafeArea()
            }
            .onChange(of: picked) { _, items in
                guard !items.isEmpty else { return }
                Task {
                    var files: [Data] = []
                    for item in items {
                        if let data = try? await item.loadTransferable(type: Data.self),
                           let image = UIImage(data: data), let jpeg = Self.jpeg(image) { files.append(jpeg) }
                    }
                    picked = []
                    await send(files)
                }
            }
            .onAppear { if openCamera, UIImagePickerController.isSourceTypeAvailable(.camera) { camera = true } }
        }
    }

    /// A receipt only needs to be legible: 2048 px on the long side keeps the text and the upload small.
    static func jpeg(_ image: UIImage) -> Data? {
        let longest = max(image.size.width, image.size.height)
        let scale = min(1, 2048 / max(longest, 1))
        let size = CGSize(width: image.size.width * scale, height: image.size.height * scale)
        let format = UIGraphicsImageRendererFormat()
        format.scale = 1
        let small = UIGraphicsImageRenderer(size: size, format: format).image { _ in image.draw(in: CGRect(origin: .zero, size: size)) }
        return small.jpegData(compressionQuality: 0.8)
    }

    private func send(_ files: [Data]) async {
        for (i, data) in files.enumerated() {
            busy = files.count == 1 ? "SirisAI is reading it…" : "SirisAI is reading \(i + 1) of \(files.count)…"
            do {
                let read = try await model.api.readCarReceipt(ReceiptUpload(data: data, filename: "receipt-\(i + 1).jpg", type: "image/jpeg"))
                results.append(read.summary)
            } catch {
                results.append("Not read: \(error.localizedDescription)")
            }
        }
        busy = nil
    }
}

/// The camera, for a photo of a receipt.
struct CameraPicker: UIViewControllerRepresentable {
    let done: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ controller: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(done: done) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let done: (UIImage?) -> Void
        init(done: @escaping (UIImage?) -> Void) { self.done = done }

        func imagePickerController(_ picker: UIImagePickerController, didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            done(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) { done(nil) }
    }
}
