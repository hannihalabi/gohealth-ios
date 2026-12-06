import ImageIO
import PhotosUI
import SwiftUI
import UIKit

enum MealCaptureSource {
    case camera, library
    /// The test profile's example meal, without a photo.
    case example
}

// MARK: - The capture card

/// The start of every meal: a viewfinder to tap, with the camera and the photo library beside it.
struct MealCaptureCard: View {
    var isBeta = false
    let start: (MealCaptureSource) -> Void

    private var hasCamera: Bool { UIImagePickerController.isSourceTypeAvailable(.camera) }

    var body: some View {
        VStack(spacing: 14) {
            Button { start(hasCamera ? .camera : .library) } label: {
                ZStack {
                    ViewfinderCorners(length: 18)
                        .stroke(GoalStyle.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                    VStack(spacing: 6) {
                        Image(systemName: "fork.knife")
                            .font(.system(size: 26, weight: .regular))
                        Text("Fotografera din måltid")
                            .font(.headline)
                        Text("AI uppskattar innehåll, portioner och näring")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .foregroundStyle(GoalStyle.ink)
                    .multilineTextAlignment(.center)
                    .padding(.horizontal, 24)
                }
                .frame(maxWidth: .infinity, minHeight: 128)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Fotografera din måltid")
            .accessibilityHint("AI uppskattar innehåll, portioner och näring")

            HStack(spacing: 8) {
                if hasCamera {
                    sourceButton("Kamera", symbol: "camera", prominent: true) { start(.camera) }
                }
                sourceButton("Välj bild", symbol: "photo.on.rectangle", prominent: !hasCamera) { start(.library) }
                if isBeta {
                    sourceButton("Exempel", symbol: "sparkles", prominent: false) { start(.example) }
                }
            }
        }
        .goalPanel()
    }

    private func sourceButton(_ title: String, symbol: String, prominent: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol)
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .minimumScaleFactor(0.8)
                .frame(maxWidth: .infinity, minHeight: 44)
                .foregroundStyle(prominent ? .white : GoalStyle.ink)
                .background(prominent ? GoalStyle.ink : GoalStyle.page,
                            in: RoundedRectangle(cornerRadius: 10, style: .continuous))
                .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
    }
}

// MARK: - The flow

/// A photo on its way to the analysis.
struct MealAnalysisJob: Identifiable {
    let id = UUID()
    /// The JPEG for the analysis; nil for the test profile's example.
    let upload: Data?
    /// The smaller JPEG kept with the meal on this iPhone.
    let kept: Data?
    let takenAt: Date
}

/// Photos for the analysis and for the phone. Re-encoding drops the photo's metadata, such as where it was taken.
enum MealPhoto {
    static func prepare(_ data: Data) -> (upload: Data, kept: Data)? {
        guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
        func jpeg(longEdge: Int, quality: CGFloat) -> Data? {
            let options: [CFString: Any] = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: longEdge
            ]
            guard let image = CGImageSourceCreateThumbnailAtIndex(source, 0, options as CFDictionary) else { return nil }
            return UIImage(cgImage: image).jpegData(compressionQuality: quality)
        }
        // 1 568 pixels on the long edge is plenty for a plate and keeps the upload small.
        guard let upload = jpeg(longEdge: 1568, quality: 0.8), let kept = jpeg(longEdge: 900, quality: 0.75) else { return nil }
        return (upload, kept)
    }
}

private struct MealCaptureFlow: ViewModifier {
    @Binding var source: MealCaptureSource?
    @ObservedObject var store: MealStore
    let isBeta: Bool
    @Binding var hasAIConsent: Bool
    let analyze: (Data, String?) async throws -> MealAnalysis

    @State private var awaitingConsent: MealCaptureSource?
    @State private var showsConsent = false
    @State private var showsCamera = false
    @State private var showsLibrary = false
    @State private var librarySelection: PhotosPickerItem?
    @State private var job: MealAnalysisJob?
    @State private var showsPhotoError = false

    func body(content: Content) -> some View {
        content
            .onChange(of: source) { _, requested in
                guard let requested else { return }
                source = nil
                // The photo leaves the phone only after the patient has agreed; the example never leaves it.
                if requested != .example && !isBeta && !hasAIConsent {
                    awaitingConsent = requested
                    showsConsent = true
                } else {
                    open(requested)
                }
            }
            .sheet(isPresented: $showsConsent, onDismiss: {
                if hasAIConsent, let next = awaitingConsent { open(next) }
                awaitingConsent = nil
            }) {
                MealAIConsentView {
                    hasAIConsent = true
                    showsConsent = false
                } decline: {
                    awaitingConsent = nil
                    showsConsent = false
                }
            }
            .fullScreenCover(isPresented: $showsCamera) {
                CameraPicker { image in
                    showsCamera = false
                    if let image { prepare(image.jpegData(compressionQuality: 0.95), after: 0.45) }
                }
                .ignoresSafeArea()
            }
            .photosPicker(isPresented: $showsLibrary, selection: $librarySelection, matching: .images)
            .onChange(of: librarySelection) { _, item in
                guard let item else { return }
                librarySelection = nil
                Task {
                    let data = try? await item.loadTransferable(type: Data.self)
                    prepare(data, after: 0.1)
                }
            }
            .sheet(item: $job) { job in
                MealAnalysisSheet(job: job, store: store, analyze: analyze)
            }
            .alert("Bilden kunde inte läsas", isPresented: $showsPhotoError) {
                Button("OK", role: .cancel) {}
            } message: {
                Text("Prova att ta en ny bild eller välj en annan.")
            }
    }

    private func open(_ source: MealCaptureSource) {
        switch source {
        case .camera: showsCamera = true
        case .library: showsLibrary = true
        case .example: job = MealAnalysisJob(upload: nil, kept: nil, takenAt: .now)
        }
    }

    /// After the camera or the picker has gone, so the sheet does not meet it on the way out.
    private func prepare(_ data: Data?, after delay: Double) {
        guard let data, let photo = MealPhoto.prepare(data) else {
            showsPhotoError = true
            return
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
            job = MealAnalysisJob(upload: photo.upload, kept: photo.kept, takenAt: .now)
        }
    }
}

extension View {
    func mealCapture(source: Binding<MealCaptureSource?>, store: MealStore, isBeta: Bool, hasAIConsent: Binding<Bool>,
                     analyze: @escaping (Data, String?) async throws -> MealAnalysis) -> some View {
        modifier(MealCaptureFlow(source: source, store: store, isBeta: isBeta, hasAIConsent: hasAIConsent, analyze: analyze))
    }
}

/// The system camera, for one photo.
struct CameraPicker: UIViewControllerRepresentable {
    let finish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let finish: (UIImage?) -> Void

        init(finish: @escaping (UIImage?) -> Void) { self.finish = finish }

        func imagePickerController(_ picker: UIImagePickerController,
                                   didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]) {
            finish(info[.originalImage] as? UIImage)
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            finish(nil)
        }
    }
}

// MARK: - Consent

/// Asked once before the first photo leaves the phone: where it goes, what goes with it and what does not.
struct MealAIConsentView: View {
    let accept: () -> Void
    let decline: () -> Void

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Image(systemName: "camera.viewfinder")
                        .font(.system(size: 34, weight: .regular))
                        .foregroundStyle(GoalStyle.ink)
                    VStack(alignment: .leading, spacing: 8) {
                        Text("Analys av måltidsbilder med AI")
                            .font(.title2.weight(.bold))
                        Text("För att uppskatta vad som finns på tallriken skickas bilden till en AI-tjänst utanför GoHealth. Läs igenom detta innan du godkänner.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    point("arrow.up.right.circle", "Vart bilden skickas",
                          "Bilden skickas krypterat via GoHealths server till AI-tjänsten Claude från Anthropic, som tolkar bilden och uppskattar portioner och näring.")
                    point("person.crop.circle.badge.xmark", "Vad som inte skickas",
                          "Ditt namn, din e-postadress och dina hälsodata skickas inte med bilden. GoHealths server sparar inte bilden.")
                    point("lock.shield", "Hur bilden hanteras",
                          "Anthropic behandlar bilden enligt sina villkor för företagskunder, som inte tillåter att den används för att träna AI-modeller.")
                    point("iphone", "Var resultatet sparas",
                          "Måltiden och en mindre kopia av bilden sparas bara på din iPhone. Du kan ta bort dem när du vill.")
                    point("info.circle", "En uppskattning",
                          "Resultatet är ungefärligt och ersätter inte råd från vården.")
                    Text("Du kan återkalla godkännandet längst ner under Intag → Kost.")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                }
                .padding(24)
            }
            .safeAreaInset(edge: .bottom) {
                VStack(spacing: 8) {
                    Button(action: accept) {
                        Text("Godkänn och fortsätt")
                            .font(.headline)
                            .frame(maxWidth: .infinity, minHeight: 50)
                            .foregroundStyle(.white)
                            .background(GoalStyle.ink, in: RoundedRectangle(cornerRadius: 12, style: .continuous))
                    }
                    .buttonStyle(.plain)
                    Button("Inte nu", action: decline)
                        .font(.subheadline.weight(.semibold))
                        .foregroundStyle(GoalStyle.ink)
                        .frame(minHeight: 44)
                }
                .padding(.horizontal, 24)
                .padding(.top, 10)
                .background(.bar)
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt", action: decline)
                }
            }
        }
        .interactiveDismissDisabled()
    }

    private func point(_ symbol: String, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .top, spacing: 14) {
            Image(systemName: symbol)
                .font(.system(size: 18))
                .foregroundStyle(GoalStyle.ink)
                .frame(width: 26)
            VStack(alignment: .leading, spacing: 3) {
                Text(title).font(.subheadline.weight(.semibold))
                Text(detail)
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

// MARK: - The analysis

struct MealAnalysisSheet: View {
    let job: MealAnalysisJob
    @ObservedObject var store: MealStore
    let analyze: (Data, String?) async throws -> MealAnalysis

    private enum Phase: Equatable {
        case analyzing
        case failed(MealAnalysisError)
        case review
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.analyzing
    @State private var draft: Meal?
    @State private var hint = ""
    @State private var attempt = 0
    @State private var showsSaveError = false

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .analyzing:
                    MealAnalyzingView(photo: job.kept)
                case .failed(let error):
                    failure(error)
                case .review:
                    if let binding = Binding($draft) {
                        MealReviewForm(draft: binding, photo: job.kept, hint: $hint) { attempt += 1 }
                    }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GoalStyle.page.ignoresSafeArea())
            .navigationTitle(phase == .review ? "Granska måltiden" : "Analys")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Avbryt") { dismiss() }
                }
                if phase == .review {
                    ToolbarItem(placement: .confirmationAction) {
                        Button("Spara", action: save)
                            .fontWeight(.semibold)
                    }
                }
            }
        }
        .task(id: attempt) { await run() }
        .interactiveDismissDisabled(phase == .review)
        .alert("Måltiden kunde inte sparas", isPresented: $showsSaveError) {
            Button("OK", role: .cancel) {}
        }
    }

    private func run() async {
        withAnimation(.easeInOut(duration: 0.25)) { phase = .analyzing }
        do {
            let analysis: MealAnalysis
            if let upload = job.upload {
                let note = hint.trimmingCharacters(in: .whitespacesAndNewlines)
                analysis = try await analyze(upload, note.isEmpty ? nil : note)
            } else {
                try await Task.sleep(for: .seconds(2.4))
                analysis = NutritionSamples.analysis(at: job.takenAt)
            }
            guard analysis.isFood, !analysis.items.isEmpty else { throw MealAnalysisError.notFood(analysis.notes) }
            draft = analysis.meal(at: draft?.date ?? job.takenAt, id: draft?.id ?? UUID(), hasPhoto: job.kept != nil)
            withAnimation(.easeInOut(duration: 0.3)) { phase = .review }
        } catch is CancellationError {
            return
        } catch let error as MealAnalysisError {
            withAnimation { phase = .failed(error) }
        } catch let error as URLError where error.code != .userAuthenticationRequired {
            withAnimation { phase = .failed(error.code == .timedOut ? .busy : .offline) }
        } catch {
            withAnimation { phase = .failed(.unavailable) }
        }
    }

    private func failure(_ error: MealAnalysisError) -> some View {
        VStack(spacing: 18) {
            Image(systemName: error == .offline ? "wifi.slash" : "fork.knife.circle")
                .font(.system(size: 40, weight: .regular))
                .foregroundStyle(.secondary)
            Text(error.localizedDescription)
                .font(.subheadline)
                .multilineTextAlignment(.center)
                .fixedSize(horizontal: false, vertical: true)
            if error != .quotaExceeded {
                Button("Försök igen") { attempt += 1 }
                    .buttonStyle(.borderedProminent)
                    .tint(GoalStyle.ink)
            }
        }
        .padding(32)
    }

    private func save() {
        guard var meal = draft else { return }
        meal.title = meal.title.trimmingCharacters(in: .whitespacesAndNewlines)
        if meal.title.isEmpty { meal.title = meal.occasion.title }
        do {
            try store.save(meal, photo: job.kept)
            dismiss()
        } catch {
            showsSaveError = true
        }
    }
}

/// The photo under a moving scan line while the analysis runs, with what it is doing.
struct MealAnalyzingView: View {
    let photo: Data?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scanned = false
    @State private var step = 0

    private let steps = ["Identifierar livsmedel", "Uppskattar portioner", "Räknar vitaminer och mineraler",
                         "Jämför med Livsmedelsverkets data", "Sammanställer"]

    var body: some View {
        VStack(spacing: 24) {
            ZStack {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(systemName: "fork.knife")
                        .font(.system(size: 48, weight: .light))
                        .foregroundStyle(.white.opacity(0.8))
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(GoalStyle.ink)
                }
                GeometryReader { geometry in
                    LinearGradient(colors: [.clear, .white.opacity(0.55), .clear], startPoint: .top, endPoint: .bottom)
                        .frame(height: 70)
                        .overlay(alignment: .center) {
                            Rectangle().fill(.white).frame(height: 1.5)
                        }
                        .offset(y: scanned ? geometry.size.height - 70 : 0)
                }
                .opacity(reduceMotion ? 0 : 1)
            }
            .frame(height: 300)
            .frame(maxWidth: .infinity)
            .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
            .overlay {
                ViewfinderCorners(length: 22)
                    .stroke(.white, style: StrokeStyle(lineWidth: 3, lineCap: .round, lineJoin: .round))
                    .padding(14)
            }
            .accessibilityHidden(true)

            VStack(spacing: 10) {
                ProgressView()
                Text("\(steps[step])…")
                    .font(.headline)
                    .contentTransition(.opacity)
                    .id(step)
                    .transition(.opacity)
                Text("Det tar oftast 10–30 sekunder.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
        }
        .padding(20)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) { scanned = true }
        }
        .task {
            while step < steps.count - 1 {
                try? await Task.sleep(for: .seconds(3.2))
                if Task.isCancelled { return }
                withAnimation(.easeInOut(duration: 0.3)) { step += 1 }
            }
        }
    }
}

// MARK: - Review

/// The estimate before it is saved: the patient renames it, adjusts portions, removes what is wrong and can describe
/// the meal for a new analysis.
struct MealReviewForm: View {
    @Binding var draft: Meal
    let photo: Data?
    @Binding var hint: String
    let reanalyze: () -> Void

    @FocusState private var hintFocused: Bool

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 12) {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 200)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .overlay(alignment: .bottomLeading) { confidenceChip.padding(10) }
                        .accessibilityHidden(true)
                } else {
                    confidenceChip
                }

                VStack(alignment: .leading, spacing: 12) {
                    TextField("Namn på måltiden", text: $draft.title)
                        .font(.title3.weight(.semibold))
                    DatePicker("Tid", selection: $draft.date, in: ...Date.now.addingTimeInterval(3600))
                        .font(.subheadline)
                        .environment(\.locale, kostLocale)
                    MealTotals(meal: draft)
                }
                .goalPanel()

                VStack(alignment: .leading, spacing: 12) {
                    HStack(alignment: .firstTextBaseline) {
                        KostSectionLabel("Innehåll")
                        Spacer()
                        Text("Justera portionerna")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(draft.items) { item in
                        MealItemEditor(item: binding(item), canRemove: draft.items.count > 1) {
                            draft.items.removeAll { $0.id == item.id }
                        }
                        if item.id != draft.items.last?.id { Divider() }
                    }
                }
                .goalPanel()

                if !draft.notes.isEmpty {
                    Label(draft.notes, systemImage: "sparkles")
                        .font(.footnote)
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)
                }

                VStack(alignment: .leading, spacing: 10) {
                    KostSectionLabel("Stämmer något inte?")
                    TextField("Till exempel: havredryck, inte mjölk", text: $hint, axis: .vertical)
                        .lineLimit(1...3)
                        .focused($hintFocused)
                        .padding(10)
                        .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                        .onChange(of: hint) { _, text in
                            if text.count > 200 { hint = String(text.prefix(200)) }
                        }
                    Button {
                        hintFocused = false
                        reanalyze()
                    } label: {
                        Label("Analysera igen med beskrivningen", systemImage: "arrow.clockwise")
                            .font(.subheadline.weight(.semibold))
                    }
                    .disabled(hint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                    .tint(GoalStyle.ink)
                }
                .goalPanel()
            }
            .padding(16)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    /// By the item's ID rather than its place, so removing one never leaves a binding pointing past the end.
    private func binding(_ item: MealItem) -> Binding<MealItem> {
        Binding {
            draft.items.first { $0.id == item.id } ?? item
        } set: { updated in
            if let index = draft.items.firstIndex(where: { $0.id == item.id }) { draft.items[index] = updated }
        }
    }

    private var confidenceChip: some View {
        Label(draft.confidence.title, systemImage: draft.confidence == .high ? "checkmark.seal" : "questionmark.circle")
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .background(.ultraThinMaterial, in: Capsule())
    }
}

/// Energy and the three macronutrients of a meal.
struct MealTotals: View {
    let meal: Meal

    var body: some View {
        let totals = meal.totals
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .lastTextBaseline, spacing: 14) {
                HStack(alignment: .lastTextBaseline, spacing: 3) {
                    Text(kostNumber(totals[.energy]))
                        .font(.system(size: 30, weight: .semibold))
                        .monospacedDigit()
                        .contentTransition(.numericText())
                    Text("kcal").font(.subheadline.weight(.semibold))
                }
                Spacer(minLength: 0)
                macro("Protein", totals[.protein], KostPalette.protein)
                macro("Kolh.", totals[.carbohydrate], KostPalette.carbohydrate)
                macro("Fett", totals[.fat], KostPalette.fat)
            }
            MacroSplitBar(amounts: totals)
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kostNumber(totals[.energy])) kilokalorier, protein \(kostNumber(totals[.protein])) gram, kolhydrater \(kostNumber(totals[.carbohydrate])) gram, fett \(kostNumber(totals[.fat])) gram")
    }

    private func macro(_ title: String, _ grams: Double, _ color: Color) -> some View {
        VStack(alignment: .trailing, spacing: 1) {
            Text("\(kostNumber(grams)) g")
                .font(.subheadline.weight(.semibold))
                .monospacedDigit()
            HStack(spacing: 3) {
                Circle().fill(color).frame(width: 6, height: 6)
                Text(title).font(.caption2).foregroundStyle(.secondary)
            }
        }
    }
}

/// One food: its name and portion, the energy, and the portion to adjust in quarters.
struct MealItemEditor: View {
    @Binding var item: MealItem
    var canRemove = true
    let remove: () -> Void

    var body: some View {
        HStack(alignment: .center, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(item.name)
                    .font(.subheadline.weight(.medium))
                Text(portionText)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(kostNumber(item.eaten[.energy])) kcal · \(item.group.title)")
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
            }
            Spacer(minLength: 6)
            HStack(spacing: 0) {
                stepButton("minus", label: "Mindre") { item.scale = max(0.25, item.scale - 0.25) }
                    .disabled(item.scale <= 0.25)
                Text(scaleText)
                    .font(.footnote.weight(.semibold))
                    .monospacedDigit()
                    .frame(minWidth: 40)
                stepButton("plus", label: "Mer") { item.scale = min(4, item.scale + 0.25) }
                    .disabled(item.scale >= 4)
            }
            .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            if canRemove {
                Button(role: .destructive, action: remove) {
                    Image(systemName: "trash")
                        .font(.footnote)
                        .frame(width: 32, height: 32)
                }
                .buttonStyle(.plain)
                .foregroundStyle(KostPalette.poor)
                .accessibilityLabel("Ta bort \(item.name)")
            }
        }
        .accessibilityElement(children: .contain)
    }

    private var portionText: String {
        item.scale == 1 ? item.portion : "\(item.portion) × \(scaleText.dropFirst())"
    }

    private var scaleText: String {
        "×" + item.scale.formatted(.number.precision(.fractionLength(0...2)).locale(kostLocale))
    }

    private func stepButton(_ symbol: String, label: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.footnote.weight(.semibold))
                .frame(width: 32, height: 32)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .foregroundStyle(GoalStyle.ink)
        .accessibilityLabel("\(label) \(item.name)")
    }
}
