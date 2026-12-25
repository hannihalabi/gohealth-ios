import AVFoundation
import ImageIO
import PhotosUI
import SwiftUI
import UIKit
import UniformTypeIdentifiers

enum MealCaptureSource {
    case camera, library
    /// The test profile's example meal, without a photo.
    case example
}

// MARK: - The capture card

/// The start of every meal, and the only tap it takes: the viewfinder opens the camera, the photo goes to the analysis by
/// itself and the meal is saved by itself. A photo already taken is chosen from inside the camera.
struct MealCaptureCard: View {
    var isBeta = false
    let start: (MealCaptureSource) -> Void

    var body: some View {
        Button {
            // The simulator has no camera: the test profile shows its example there, an account the photo library.
            start(UIImagePickerController.isSourceTypeAvailable(.camera) ? .camera : isBeta ? .example : .library)
        } label: {
            ZStack {
                ViewfinderCorners(length: 22)
                    .stroke(GoalStyle.ink, style: StrokeStyle(lineWidth: 2.5, lineCap: .round, lineJoin: .round))
                VStack(spacing: 8) {
                    Image(systemName: "camera")
                        .font(.system(size: 30, weight: .regular))
                    Text("Fotografera din måltid")
                        .font(.title3.weight(.semibold))
                    Text("AI uppskattar innehåll, portioner och näring")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .foregroundStyle(GoalStyle.ink)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 24)
            }
            .frame(maxWidth: .infinity, minHeight: 176)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("Fotografera din måltid")
        .accessibilityHint("AI uppskattar innehåll, portioner och näring, och måltiden sparas av sig själv")
        .goalPanel()
    }
}

// MARK: - The flow

/// A photo on its way to the analysis, as the camera or the library gave it. The analysis sheet opens at once and reads it
/// there, so a large photo, or one that has to come from iCloud, never leaves the patient waiting at a still page.
struct MealAnalysisJob: Identifiable {
    enum Photo {
        case camera(UIImage)
        case library(NSItemProvider)
        /// The test profile's example, without a photo.
        case none
    }

    let id = UUID()
    let photo: Photo
    let startedAt: Date
}

/// The photo ready to send and to keep.
struct PreparedMealPhoto {
    /// The JPEG for the analysis.
    let upload: Data
    /// The smaller JPEG kept with the meal on this iPhone.
    let kept: Data
    /// When the camera took it, for a photo from the library that says so.
    let takenAt: Date?
}

/// Photos for the analysis and for the phone. Re-encoding drops the photo's metadata, such as where it was taken.
enum MealPhoto {
    static func prepare(_ data: Data, now: Date = .now) -> PreparedMealPhoto? {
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
        let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
        let exif = properties?[kCGImagePropertyExifDictionary] as? [CFString: Any]
        return PreparedMealPhoto(upload: upload, kept: kept, takenAt: MealPhotoTime.parse(
            exif?[kCGImagePropertyExifDateTimeOriginal] as? String,
            offset: exif?[kCGImagePropertyExifOffsetTimeOriginal] as? String, now: now
        ))
    }

    /// Reads and shrinks the photo away from the main thread, so the page keeps moving meanwhile.
    static func load(_ photo: MealAnalysisJob.Photo) async throws -> PreparedMealPhoto? {
        switch photo {
        case .none:
            return nil
        case .camera(let image):
            let prepared = await Task.detached(priority: .userInitiated) {
                image.jpegData(compressionQuality: 0.95).flatMap { prepare($0) }
            }.value
            guard let prepared else { throw MealAnalysisError.rejectedImage }
            return prepared
        case .library(let provider):
            let data = try await MealPhotoLoad().data(from: provider)
            guard let prepared = await Task.detached(priority: .userInitiated, operation: { prepare(data) }).value else {
                throw MealAnalysisError.rejectedImage
            }
            return prepared
        }
    }
}

/// One photo from the library, which iOS fetches from iCloud when it is not on the phone. It ends once, whatever comes
/// first: the photo, an error, Avbryt, or a minute without an answer.
private final class MealPhotoLoad: @unchecked Sendable {
    private let lock = NSLock()
    private var continuation: CheckedContinuation<Data, Error>?
    private var ended: Result<Data, Error>?
    private var progress: Progress?

    func data(from provider: NSItemProvider) async throws -> Data {
        // The photo's own file type: HEIC from the camera, or JPEG or PNG. A Live Photo also offers its film, which is skipped.
        guard let type = provider.registeredTypeIdentifiers.first(where: { UTType($0)?.conforms(to: .image) == true }) else {
            throw MealAnalysisError.rejectedImage
        }
        let patience = Task {
            try await Task.sleep(for: .seconds(60))
            end(.failure(MealAnalysisError.missingPhoto))
        }
        defer { patience.cancel() }
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                lock.lock()
                let ended = ended
                if ended == nil { self.continuation = continuation }
                lock.unlock()
                if let ended {
                    continuation.resume(with: ended)
                    return
                }
                let progress = provider.loadDataRepresentation(forTypeIdentifier: type) { data, _ in
                    self.end(data.map { .success($0) } ?? .failure(MealAnalysisError.missingPhoto))
                }
                lock.lock()
                self.progress = progress
                lock.unlock()
            }
        } onCancel: {
            end(.failure(CancellationError()))
        }
    }

    private func end(_ result: Result<Data, Error>) {
        lock.lock()
        guard ended == nil else { return lock.unlock() }
        ended = result
        let waiting = continuation, progress = progress
        continuation = nil
        lock.unlock()
        waiting?.resume(with: result)
        if case .failure = result { progress?.cancel() }
    }
}

private struct MealCaptureFlow: ViewModifier {
    @Binding var source: MealCaptureSource?
    @ObservedObject var store: MealStore
    let isBeta: Bool
    @Binding var hasAIConsent: Bool
    let analyze: (Data, String?) async throws -> MealAnalysis
    let saved: (UUID) -> Void

    @Environment(\.openURL) private var openURL
    @State private var awaitingConsent: MealCaptureSource?
    @State private var showsConsent = false
    @State private var showsCamera = false
    @State private var showsLibrary = false
    /// The library was chosen in the camera, and opens once the camera has gone.
    @State private var wantsLibrary = false
    /// The photo chosen, until the camera or the library has gone and the analysis can take its place.
    @State private var picked: MealAnalysisJob.Photo?
    @State private var job: MealAnalysisJob?
    @State private var showsCameraDenied = false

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
            .fullScreenCover(isPresented: $showsCamera, onDismiss: {
                if wantsLibrary { showsLibrary = true } else { analyzePicked() }
                wantsLibrary = false
            }) {
                MealCameraView { image in
                    picked = .camera(image)
                    showsCamera = false
                } library: {
                    wantsLibrary = true
                    showsCamera = false
                } cancel: {
                    showsCamera = false
                }
            }
            .sheet(isPresented: $showsLibrary, onDismiss: analyzePicked) {
                PhotoLibraryPicker { provider in
                    picked = provider.map { .library($0) }
                    showsLibrary = false
                }
                .ignoresSafeArea()
            }
            .sheet(item: $job) { job in
                MealAnalysisSheet(job: job, store: store, analyze: analyze, saved: saved)
            }
            .alert("GoHealth får inte använda kameran", isPresented: $showsCameraDenied) {
                Button("Öppna Inställningar") {
                    if let url = URL(string: UIApplication.openSettingsURLString) { openURL(url) }
                }
                Button("Välj en bild i stället") { showsLibrary = true }
                Button("Avbryt", role: .cancel) {}
            } message: {
                Text("Slå på Kamera för GoHealth i Inställningar, eller välj en bild du redan har tagit.")
            }
    }

    private func open(_ source: MealCaptureSource) {
        picked = nil
        switch source {
        case .camera:
            // Without permission the camera only shows black.
            switch AVCaptureDevice.authorizationStatus(for: .video) {
            case .denied, .restricted: showsCameraDenied = true
            default: showsCamera = true
            }
        case .library: showsLibrary = true
        case .example: job = MealAnalysisJob(photo: .none, startedAt: .now)
        }
    }

    /// Once the camera or the library has gone, so the analysis does not meet it on the way out.
    private func analyzePicked() {
        guard let photo = picked else { return }
        picked = nil
        job = MealAnalysisJob(photo: photo, startedAt: .now)
    }
}

extension View {
    func mealCapture(source: Binding<MealCaptureSource?>, store: MealStore, isBeta: Bool, hasAIConsent: Binding<Bool>,
                     analyze: @escaping (Data, String?) async throws -> MealAnalysis,
                     saved: @escaping (UUID) -> Void) -> some View {
        modifier(MealCaptureFlow(source: source, store: store, isBeta: isBeta, hasAIConsent: hasAIConsent,
                                 analyze: analyze, saved: saved))
    }
}

/// The camera for a meal: one tap takes the photo and it goes straight to the analysis, without asking whether to use it.
struct MealCameraView: View {
    let take: (UIImage) -> Void
    let library: () -> Void
    let cancel: () -> Void

    @StateObject private var shutter = MealShutter()
    @State private var isTaken = false

    var body: some View {
        ZStack {
            Color.black.ignoresSafeArea()
            CameraPreview(shutter: shutter) { image in
                if let image { take(image) } else { cancel() }
            }
            .ignoresSafeArea()
            .accessibilityHidden(true)
            // A blink says that the photo is taken.
            Color.black.ignoresSafeArea()
                .opacity(isTaken ? 0.55 : 0)
                .allowsHitTesting(false)
            VStack {
                HStack {
                    round("xmark", "Avbryt", cancel)
                    Spacer()
                }
                Spacer()
                HStack {
                    round("photo.on.rectangle", "Välj en bild du redan har", library)
                    Spacer()
                    Button {
                        withAnimation(.easeOut(duration: 0.12)) { isTaken = true }
                        shutter.fire()
                    } label: {
                        ZStack {
                            Circle().strokeBorder(.white, lineWidth: 4).frame(width: 80, height: 80)
                            Circle().fill(.white).frame(width: 64, height: 64)
                        }
                        .contentShape(Circle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Ta bilden")
                    Spacer()
                    // As wide as the library, so the shutter stands in the middle.
                    Color.clear.frame(width: 50, height: 50).accessibilityHidden(true)
                }
            }
            .padding(24)
            .disabled(isTaken)
        }
        .sensoryFeedback(.impact, trigger: isTaken)
        .statusBarHidden()
    }

    private func round(_ symbol: String, _ label: String, _ action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 18, weight: .semibold))
                .foregroundStyle(.white)
                .frame(width: 50, height: 50)
                .background(.black.opacity(0.45), in: Circle())
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(label)
    }
}

/// The shutter button's way to the camera.
@MainActor
final class MealShutter: ObservableObject {
    fileprivate weak var camera: UIImagePickerController?
    func fire() { camera?.takePicture() }
}

/// The system camera without its own buttons, which would ask "Använd bild" after every photo.
private struct CameraPreview: UIViewControllerRepresentable {
    let shutter: MealShutter
    let finish: (UIImage?) -> Void

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.cameraCaptureMode = .photo
        picker.showsCameraControls = false
        picker.delegate = context.coordinator
        // Without its buttons the 3:4 picture lies at the top; it belongs in the middle.
        let screen = UIScreen.main.bounds.size
        let height = screen.width * 4 / 3
        picker.cameraViewTransform = CGAffineTransform(translationX: 0, y: max(0, (screen.height - height) / 2))
        shutter.camera = picker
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

/// The photo library, for one photo. It runs outside the app, so GoHealth sees only the photo that is chosen.
struct PhotoLibraryPicker: UIViewControllerRepresentable {
    let finish: (NSItemProvider?) -> Void

    func makeUIViewController(context: Context) -> PHPickerViewController {
        var configuration = PHPickerConfiguration()
        configuration.filter = .images
        configuration.selectionLimit = 1
        // As it is stored: nothing to convert first, and the time it was taken comes with it.
        configuration.preferredAssetRepresentationMode = .current
        let picker = PHPickerViewController(configuration: configuration)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: PHPickerViewController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(finish: finish) }

    final class Coordinator: NSObject, PHPickerViewControllerDelegate {
        let finish: (NSItemProvider?) -> Void

        init(finish: @escaping (NSItemProvider?) -> Void) { self.finish = finish }

        func picker(_ picker: PHPickerViewController, didFinishPicking results: [PHPickerResult]) {
            finish(results.first?.itemProvider)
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
                          "Bilden, och det du själv skriver om måltiden, skickas krypterat via GoHealths server till AI-tjänsten Claude från Anthropic, som uppskattar portioner och näring.")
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

/// From the photo to the saved meal without a tap: it is read, analysed and saved, says so for a moment and goes away. Only
/// when something fails does it wait for the patient.
struct MealAnalysisSheet: View {
    let job: MealAnalysisJob
    @ObservedObject var store: MealStore
    let analyze: (Data, String?) async throws -> MealAnalysis
    let saved: (UUID) -> Void

    private enum Phase: Equatable {
        case loading
        case analyzing
        case failed(MealAnalysisError)
        case saved
    }

    @Environment(\.dismiss) private var dismiss
    @State private var phase = Phase.loading
    /// Kept through every new try, so the patient never has to take the photo again.
    @State private var photo: PreparedMealPhoto?
    @State private var meal: Meal?
    @State private var hint = ""
    @State private var attempt = 0
    @State private var showsSaveError = false

    var body: some View {
        NavigationStack {
            Group {
                switch phase {
                case .loading, .analyzing:
                    MealAnalyzingView(photo: photo?.kept, isLoading: phase == .loading)
                case .failed(let error):
                    failure(error)
                case .saved:
                    if let meal { MealSavedView(meal: meal, photo: photo?.kept) }
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(GoalStyle.page.ignoresSafeArea())
            .navigationTitle(phase == .saved ? "Sparad" : "Analys")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    if phase != .saved { Button("Avbryt") { dismiss() } }
                }
            }
        }
        .task(id: attempt) { await run() }
        .sensoryFeedback(.success, trigger: phase) { _, phase in phase == .saved }
        // A finger that slips must not throw the photo away; Avbryt does.
        .interactiveDismissDisabled()
        .alert("Måltiden kunde inte sparas", isPresented: $showsSaveError) {
            Button("Försök igen") { Task { await save() } }
            Button("Avbryt", role: .cancel) { dismiss() }
        }
    }

    private func run() async {
        // The phone would otherwise lock itself in the middle of the wait and drop the connection. Should the patient
        // leave the app, iOS gives the analysis a little more time.
        UIApplication.shared.isIdleTimerDisabled = true
        var background = UIBackgroundTaskIdentifier.invalid
        func endBackground() {
            guard background != .invalid else { return }
            UIApplication.shared.endBackgroundTask(background)
            background = .invalid
        }
        background = UIApplication.shared.beginBackgroundTask(withName: "Meal analysis") { endBackground() }
        defer {
            UIApplication.shared.isIdleTimerDisabled = false
            endBackground()
        }
        do {
            if photo == nil {
                withAnimation(.easeInOut(duration: 0.25)) { phase = .loading }
                photo = try await MealPhoto.load(job.photo)
            }
            withAnimation(.easeInOut(duration: 0.25)) { phase = .analyzing }
            let analysis: MealAnalysis
            if let photo {
                analysis = try await ask(photo.upload)
            } else {
                try await Task.sleep(for: .seconds(2.4))
                analysis = NutritionSamples.analysis(at: job.startedAt)
            }
            guard analysis.isFood, !analysis.items.isEmpty else { throw MealAnalysisError.notFood(analysis.notes) }
            // Avbryt in the same moment as the answer: nothing is saved.
            try Task.checkCancellation()
            meal = analysis.meal(at: photo?.takenAt ?? job.startedAt, id: UUID(), hasPhoto: photo != nil)
            await save()
        } catch {
            // nil when the patient has left the page.
            guard !Task.isCancelled, let failure = MealAnalysisError(error) else { return }
            withAnimation { phase = .failed(failure) }
        }
    }

    /// Asks once more when the connection breaks on the way, as it does between Wi-Fi and the mobile network.
    private func ask(_ upload: Data) async throws -> MealAnalysis {
        let note = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        do {
            return try await analyze(upload, note.isEmpty ? nil : note)
        } catch let error as URLError where error.code == .networkConnectionLost {
            try await Task.sleep(for: .seconds(1))
            return try await analyze(upload, note.isEmpty ? nil : note)
        }
    }

    private func failure(_ error: MealAnalysisError) -> some View {
        ScrollView {
            VStack(spacing: 18) {
                if let kept = photo?.kept, let image = UIImage(data: kept) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 180)
                        .frame(maxWidth: .infinity)
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                        .accessibilityHidden(true)
                } else {
                    Image(systemName: error == .offline ? "wifi.slash" : "fork.knife.circle")
                        .font(.system(size: 40, weight: .regular))
                        .foregroundStyle(.secondary)
                        .padding(.top, 40)
                }
                Text(error.localizedDescription)
                    .font(.subheadline)
                    .multilineTextAlignment(.center)
                    .fixedSize(horizontal: false, vertical: true)
                if error.describingHelps {
                    MealHintField(hint: $hint, prompt: "Beskriv maten, till exempel: linssoppa med bröd") { attempt += 1 }
                } else if error.isWorthRetrying {
                    Button("Försök igen") { attempt += 1 }
                        .buttonStyle(.borderedProminent)
                        .tint(GoalStyle.ink)
                }
            }
            .padding(24)
        }
        .scrollDismissesKeyboard(.interactively)
    }

    private func save() async {
        guard let meal else { return }
        do {
            try store.save(meal, photo: photo?.kept)
        } catch {
            showsSaveError = true
            return
        }
        saved(meal.id)
        withAnimation(.easeInOut(duration: 0.3)) { phase = .saved }
        // Long enough to read; with VoiceOver, to hear.
        try? await Task.sleep(for: .seconds(UIAccessibility.isVoiceOverRunning ? 5 : 1.8))
        dismiss()
    }
}

/// The photo under a moving scan line while the analysis runs, with what it is doing.
struct MealAnalyzingView: View {
    let photo: Data?
    /// The photo is still being read, or fetched from iCloud.
    var isLoading = false

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var scanned = false
    @State private var step = 0
    @State private var isSlow = false

    private let steps = ["Identifierar livsmedel", "Uppskattar portioner", "Räknar energi och protein",
                         "Räknar vitaminer och mineraler", "Sammanställer"]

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
                Text(isLoading ? "Hämtar bilden…" : "\(steps[step])…")
                    .font(.headline)
                    .contentTransition(.opacity)
                    .id(isLoading ? -1 : step)
                    .transition(.opacity)
                Text(caption)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)
            }
            .accessibilityElement(children: .combine)
            Spacer(minLength: 0)
        }
        .padding(20)
        .onAppear {
            guard !reduceMotion else { return }
            withAnimation(.easeInOut(duration: 1.7).repeatForever(autoreverses: true)) { scanned = true }
        }
        .task(id: isLoading) {
            step = 0
            isSlow = false
            // Reading a photo takes a moment and fetching it from iCloud longer; the analysis most often under a minute.
            let patience = isLoading ? 4.0 : 45
            var waited = 0.0
            while !isSlow {
                try? await Task.sleep(for: .seconds(4))
                if Task.isCancelled { return }
                waited += 4
                withAnimation(.easeInOut(duration: 0.3)) {
                    if !isLoading, step < steps.count - 1 { step += 1 }
                    if waited >= patience { isSlow = true }
                }
            }
        }
    }

    private var caption: String {
        if isLoading { return isSlow ? "Bilden hämtas från iCloud." : " " }
        return isSlow ? "Det tar lite längre än vanligt. Bilden finns kvar om det inte går." : "Det tar oftast under en minut."
    }
}

// MARK: - Saved

/// What was found, for a moment before the page goes away by itself.
private struct MealSavedView: View {
    let meal: Meal
    let photo: Data?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @State private var isShown = false

    var body: some View {
        VStack(spacing: 20) {
            ZStack {
                if let photo, let image = UIImage(data: photo) {
                    Image(uiImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(height: 300)
                        .frame(maxWidth: .infinity)
                        .overlay(Color.black.opacity(0.18))
                        .clipShape(RoundedRectangle(cornerRadius: 12, style: .continuous))
                }
                Image(systemName: "checkmark")
                    .font(.system(size: 34, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 84, height: 84)
                    .background(KostPalette.good, in: Circle())
                    .scaleEffect(isShown || reduceMotion ? 1 : 0.4)
                    .opacity(isShown ? 1 : 0)
            }
            .accessibilityHidden(true)
            VStack(spacing: 6) {
                Text(meal.title)
                    .font(.title3.weight(.semibold))
                    .multilineTextAlignment(.center)
                Text("\(kostNumber(meal.totals[.energy])) kcal · sparad")
                    .font(.subheadline)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: 0)
        }
        .padding(20)
        .accessibilityElement(children: .combine)
        .onAppear { withAnimation(.spring(duration: 0.4, bounce: 0.35)) { isShown = true } }
    }
}

/// What the patient tells about the meal, sent with the photo for a new analysis.
struct MealHintField: View {
    @Binding var hint: String
    let prompt: String
    let submit: () -> Void

    @FocusState private var isFocused: Bool

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField(prompt, text: $hint, axis: .vertical)
                .lineLimit(2...4)
                .focused($isFocused)
                .padding(10)
                .background(GoalStyle.page, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
                .overlay { RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(GoalStyle.hairline) }
                .onChange(of: hint) { _, text in
                    if text.count > 200 { hint = String(text.prefix(200)) }
                }
            Button {
                isFocused = false
                submit()
            } label: {
                Label("Analysera igen med beskrivningen", systemImage: "arrow.clockwise")
                    .font(.subheadline.weight(.semibold))
                    .frame(minHeight: 32)
            }
            .disabled(hint.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            .tint(GoalStyle.ink)
        }
    }
}

/// Energy and the three macronutrients of a meal, and caffeine and alcohol when it has any.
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
            if !stimulants.isEmpty {
                Text(stimulants.map { "\($0.title) \(kostNumber(totals[$0])) \($0.unit)" }.joined(separator: " · "))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("\(kostNumber(totals[.energy])) kilokalorier, protein \(kostNumber(totals[.protein])) gram, kolhydrater \(kostNumber(totals[.carbohydrate])) gram, fett \(kostNumber(totals[.fat])) gram"
                            + stimulants.map { ", \($0.title.lowercased()) \(kostNumber(totals[$0])) \($0 == .alcohol ? "gram" : "milligram")" }.joined())
    }

    /// What can show in the night's sleep and pulse; a trace, as in a chocolate biscuit, is not worth a line.
    private var stimulants: [NutrientKind] {
        [NutrientKind.caffeine, .alcohol].filter { meal.totals[$0] >= ($0 == .alcohol ? 1 : 5) }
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
