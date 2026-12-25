import AuthenticationServices
import BackgroundTasks
import CryptoKit
import HealthKit
import OSLog
import Supabase
import SwiftUI
import UIKit

@main
struct GoHealthApp: App {
    @UIApplicationDelegateAdaptor(GoHealthAppDelegate.self) private var appDelegate

    var body: some Scene {
        WindowGroup { GoHealthRoot(appDelegate: appDelegate, account: appDelegate.account) }
    }

    fileprivate static var runsRecoveryDemo: Bool {
        #if DEBUG && targetEnvironment(simulator)
        ProcessInfo.processInfo.arguments.contains("--recovery-demo")
        #else
        false
        #endif
    }
}

private struct GoHealthRoot: View {
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    let appDelegate: GoHealthAppDelegate
    @ObservedObject var account: GoHealthAccount
    @State private var hasShownSignInIntro = false

    var body: some View {
        ZStack {
            if GoHealthApp.runsRecoveryDemo {
                NavigationStack {
                    RecoveryDemoView(health: HealthStore(), scope: .demo)
                        .navigationTitle("Återhämtning · Demo")
                }
            } else if let accountID = account.activeAccountID {
                ContentView(
                    accountID: accountID,
                    email: account.email,
                    displayName: account.displayName,
                    givenName: account.givenName,
                    updateDisplayName: account.updateDisplayName,
                    signOut: account.signOut,
                    deleteAccount: account.deleteAccount,
                    setPassword: account.setPassword,
                    betaPreferences: account.betaPreferences,
                    imagingAccessToken: { try await account.imagingAccessToken(for: accountID) },
                    messaging: CareMessaging(
                        fetch: { try await account.careInbox(for: accountID) },
                        send: { try await account.sendCareMessage($0, for: accountID) },
                        markRead: { try await account.markCareMessagesRead(for: accountID) },
                        slots: { try await account.careBookingSlots($0, for: accountID) },
                        book: { try await account.bookCareTime($0, slot: $1, for: accountID) },
                        unbook: { try await account.unbookCareTime($0, for: accountID) }
                    ),
                    clinicalStore: account.clinicalStore(for: accountID, isBeta: account.betaPreferences != nil),
                    analyzeMeal: { try await account.analyzeMeal($0, hint: $1, for: accountID) },
                    analyzeExample: { try await account.analyzeExample($0, for: accountID) },
                    askLeme: { try await account.askLeme($0, for: accountID) },
                    didConnectHealth: appDelegate.didConnectHealth
                )
                .id(accountID)
                .transition(.opacity)
                .zIndex(1)
            } else {
                GoHealthSignInView(account: account, hasShownIntro: $hasShownSignInIntro)
                    .transition(.opacity)
            }
        }
        .animation(reduceMotion ? nil : .easeInOut(duration: 0.5), value: account.activeAccountID)
        .preferredColorScheme(.light)
        .onOpenURL { url in
            Task { await account.finishEmailSignIn(url) }
        }
    }
}

@MainActor
private final class GoHealthAppDelegate: NSObject, UIApplicationDelegate {
    private static let refreshID = "se.hemlakare.gohealth.clinical-refresh"
    private let logger = Logger(subsystem: "se.hemlakare.gohealth", category: "ClinicalSync")
    let account = GoHealthAccount()
    private let health = HKHealthStore()
    private let source = HealthStore()
    private var queries: [HKObserverQuery] = []
    private var requestedDelivery: Set<String> = []
    private var scheduledDelay: TimeInterval?
    private var nextSweepAt: Date?
    private var isDraining = false
    private var drainAgain = false

    func application(_ application: UIApplication, didFinishLaunchingWithOptions options: [UIApplication.LaunchOptionsKey: Any]? = nil) -> Bool {
        guard !GoHealthApp.runsRecoveryDemo else { return true }
        // Before anything else: the system may have started the app because one has moved.
        RouteStore.shared.resume()
        if HKHealthStore.isHealthDataAvailable() {
            BGTaskScheduler.shared.register(forTaskWithIdentifier: Self.refreshID, using: .main) { [weak self] task in
                Task { @MainActor in
                    guard let self else { task.setTaskCompleted(success: false); return }
                    self.handleRefresh(task)
                }
            }
            registerQueries()
        }
        Task { [weak self, account] in
            await account.observeSession { [weak self] in self?.accountChanged() }
        }
        return true
    }

    func applicationProtectedDataDidBecomeAvailable(_ application: UIApplication) {
        guard !GoHealthApp.runsRecoveryDemo, let store = account.linkedClinicalStore,
              store.hasPendingBackgroundSync else { return }
        Task { await runPendingSync() }
    }

    func didConnectHealth() {
        guard account.linkedClinicalStore != nil, HKHealthStore.isHealthDataAvailable() else { return }
        if requestedDelivery.isEmpty { registerQueries() }
        enableDelivery()
    }

    private func registerQueries() {
        for query in queries { health.stop(query) }
        queries = source.portalSampleTypes.map { type in
            let identifier = type.identifier
            let query = HKObserverQuery(sampleType: type, predicate: nil) { [weak self] _, completion, error in
                Task { @MainActor in
                    defer { completion() }
                    guard let self, let store = self.account.linkedClinicalStore else { return }
                    store.queueBackgroundSync([identifier])
                    self.scheduleRefresh(after: 60)
                    guard error == nil else { return }
                    store.healthDataChanged.send()
                    await self.runPendingSync()
                }
            }
            health.execute(query)
            return query
        }
    }

    private func accountChanged() {
        if let id = account.activeAccountID { RouteStore.shared.use(account: id) }
        guard HKHealthStore.isHealthDataAvailable() else { return }
        guard let store = account.linkedClinicalStore else {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
            scheduledDelay = nil
            nextSweepAt = nil
            return
        }
        enableDelivery()
        // Cover changes from when the app was stopped or the session was still restoring.
        store.queueBackgroundSync(source.portalSampleTypes.map(\.identifier))
        scheduleRefresh(after: 60)
        Task { await runPendingSync() }
    }

    private func enableDelivery() {
        for type in source.portalSampleTypes {
            let identifier = type.identifier
            guard requestedDelivery.insert(identifier).inserted else { continue }
            health.enableBackgroundDelivery(for: type, frequency: .immediate) { [weak self, logger] success, error in
                guard !success else { return }
                logger.error("Could not enable HealthKit background delivery, error code: \((error as NSError?)?.code ?? -1)")
                Task { @MainActor in self?.requestedDelivery.remove(identifier) }
            }
        }
    }

    private func scheduleRefresh(after delay: TimeInterval) {
        if let scheduledDelay, scheduledDelay <= delay { return }
        let request = BGAppRefreshTaskRequest(identifier: Self.refreshID)
        request.earliestBeginDate = Date().addingTimeInterval(delay)
        do {
            try BGTaskScheduler.shared.submit(request)
            scheduledDelay = delay
        } catch {
            logger.error("Could not schedule clinical sync retry, error code: \((error as NSError).code)")
        }
    }

    private func handleRefresh(_ task: BGTask) {
        scheduledDelay = nil
        let work = Task {
            if account.isRestoring { await account.waitForInitialSession() }
            if let clinical = account.linkedClinicalStore,
               !clinical.hasPendingBackgroundSync || (nextSweepAt.map { $0 <= Date() } ?? false) {
                clinical.queueBackgroundSync(source.portalSampleTypes.map(\.identifier))
                nextSweepAt = nil
            } else if account.isRestoring {
                scheduleRefresh(after: 60)
                task.setTaskCompleted(success: false)
                return
            }
            let completed = await runPendingSync()
            task.setTaskCompleted(success: completed && !Task.isCancelled)
        }
        task.expirationHandler = { work.cancel() }
    }

    @discardableResult
    private func runPendingSync() async -> Bool {
        guard let clinical = account.linkedClinicalStore else { return true }
        guard clinical.hasPendingBackgroundSync else { return true }
        scheduleRefresh(after: 60)
        guard UIApplication.shared.isProtectedDataAvailable, !Task.isCancelled else { return false }
        if isDraining { drainAgain = true; return false }

        isDraining = true
        defer { isDraining = false }
        let deadline = ContinuousClock.now + .seconds(18)
        var completed = false
        repeat {
            drainAgain = false
            completed = await clinical.syncInBackground(from: source, deadline: deadline)
        } while drainAgain && !Task.isCancelled && ContinuousClock.now < deadline &&
                account.linkedClinicalStore === clinical && !clinical.isSyncing && clinical.hasPendingBackgroundSync

        if completed && account.linkedClinicalStore === clinical {
            BGTaskScheduler.shared.cancel(taskRequestWithIdentifier: Self.refreshID)
            scheduledDelay = nil
            // HealthKit notifications are the primary trigger. A scheduled sweep catches missed notifications.
            let sweepAt = nextSweepAt ?? Date().addingTimeInterval(12 * 60 * 60)
            nextSweepAt = sweepAt
            scheduleRefresh(after: max(0, sweepAt.timeIntervalSinceNow))
        }
        return completed
    }
}

@MainActor
private final class GoHealthAccount: ObservableObject {
    @Published private(set) var user: User?
    @Published private(set) var isRestoring = true
    @Published private(set) var isBusy = false
    @Published private(set) var errorMessage: String?
    private var clinical: ClinicalStore?

    #if DEBUG
    private struct BetaSession {
        let id = UUID()
        let preferences: UserDefaults
        var displayName: String? = "Alex Testsson"
    }

    private static let betaDomain = "se.hemlakare.gohealth.beta"
    @Published private var betaSession: BetaSession?

    func startBetaSession() {
        guard user == nil, betaSession == nil, !isRestoring, !isBusy else { return }
        guard let preferences = UserDefaults(suiteName: Self.betaDomain) else {
            errorMessage = "Testprofilen kunde inte startas. Försök igen."
            return
        }
        preferences.removePersistentDomain(forName: Self.betaDomain)
        let session = BetaSession(preferences: preferences)
        preferences.set(true, forKey: "healthLinked.\(session.id.uuidString)")
        errorMessage = nil
        betaSession = session
    }
    #endif

    var activeAccountID: UUID? {
        #if DEBUG
        if let betaSession { return betaSession.id }
        #endif
        return user?.id
    }

    var linkedClinicalStore: ClinicalStore? {
        guard betaPreferences == nil, let id = user?.id,
              UserDefaults.standard.bool(forKey: "healthLinked.\(id.uuidString)") else { return nil }
        return clinicalStore(for: id, isBeta: false)
    }

    func clinicalStore(for accountID: UUID, isBeta: Bool) -> ClinicalStore {
        if let clinical, clinical.accountID == accountID { return clinical }
        let store = ClinicalStore(
            accountID: accountID, isBeta: isBeta,
            fetch: { [weak self] in
                guard let self else { throw URLError(.userAuthenticationRequired) }
                return try await self.clinicalRecords(for: accountID)
            },
            upload: { [weak self] batch in
                guard let self else { throw URLError(.userAuthenticationRequired) }
                try await self.uploadVitals(batch, for: accountID)
            },
            downloadArchive: { [weak self] archive in
                guard let self else { throw URLError(.userAuthenticationRequired) }
                return try await self.clinicalArchive(archive, for: accountID)
            }
        )
        clinical = store
        return store
    }

    var betaPreferences: UserDefaults? {
        #if DEBUG
        return betaSession?.preferences
        #else
        return nil
        #endif
    }

    var email: String? { betaPreferences == nil ? user?.email : nil }

    func imagingAccessToken(for expectedAccountID: UUID) async throws -> String {
        guard betaPreferences == nil, user?.id == expectedAccountID else {
            throw URLError(.userAuthenticationRequired)
        }
        let session = try await client.auth.session
        guard user?.id == expectedAccountID, session.user.id == expectedAccountID else {
            throw URLError(.userAuthenticationRequired)
        }
        return session.accessToken
    }

    func clinicalRecords(for accountID: UUID) async throws -> ClinicalEnvelope {
        _ = try await imagingAccessToken(for: accountID)
        let result: ClinicalEnvelope = try await client.rpc("gohealth_patient_data").execute().value
        guard user?.id == accountID else { throw URLError(.userAuthenticationRequired) }
        return result
    }

    func clinicalArchive(_ archive: ClinicalArchiveAttachment, for accountID: UUID) async throws -> Data {
        guard (22...ClinicalImageArchive.maximumArchiveBytes).contains(archive.size) else { throw ImagingError.invalidResponse }
        _ = try await imagingAccessToken(for: accountID)
        let data = try await client.storage.from("clinical-ct-archives")
            .download(path: "\(archive.id.uuidString.lowercased()).zip", cacheNonce: UUID().uuidString)
        try Task.checkCancellation()
        guard user?.id == accountID else { throw URLError(.userAuthenticationRequired) }
        guard data.count == archive.size else { throw ImagingError.invalidResponse }
        return data
    }

    func uploadVitals(_ batch: ClinicalVitalsBatch, for accountID: UUID) async throws {
        try Task.checkCancellation()
        let token = try await imagingAccessToken(for: accountID)
        try Task.checkCancellation()
        // Keep the verified account on this batch even if Supabase's active session changes while sending.
        try await clinicalWrites.rpc("gohealth_sync_health_v3", params: batch)
            .setHeader(name: "Authorization", value: "Bearer \(token)")
            .execute()
        guard user?.id == accountID else { throw URLError(.userAuthenticationRequired) }
    }

    /// A meal photo to the analyze-meal Edge Function, which has Claude estimate what is on the plate. The photo is not
    /// kept on the server; the answer comes back for the patient to adjust and is saved on this iPhone only.
    func analyzeMeal(_ jpeg: Data, hint: String?, for accountID: UUID) async throws -> MealAnalysis {
        struct Request: Encodable {
            let image: String
            let media_type = "image/jpeg"
            let hint: String?
        }
        let token: String
        do {
            token = try await imagingAccessToken(for: accountID)
        } catch is AuthError {
            throw MealAnalysisError.signedOut
        }
        do {
            let analysis = try await client.functions.invoke(
                "analyze-meal",
                options: FunctionInvokeOptions(headers: ["Authorization": "Bearer \(token)"],
                                               body: Request(image: jpeg.base64EncodedString(), hint: hint),
                                               timeoutInterval: 150)
            ) { data, _ in try MealAnalysis.decode(data) }
            guard user?.id == accountID else { throw URLError(.userAuthenticationRequired) }
            return analysis
        } catch FunctionsError.httpError(let status, _) {
            throw MealAnalysisError(status: status)
        } catch FunctionsError.relayError {
            throw MealAnalysisError.unavailable
        } catch is DecodingError {
            throw MealAnalysisError.unavailable
        }
    }

    /// The AI analysis of one of the server's made-up people. Only the person's name in the list is sent.
    func analyzeExample(_ example: String, for accountID: UUID) async throws -> HealthAnalysis {
        let token = try await imagingAccessToken(for: accountID)
        do {
            return try await client.functions.invoke(
                "analyze-health",
                options: FunctionInvokeOptions(headers: ["Authorization": "Bearer \(token)"],
                                               body: ["example": example], timeoutInterval: 150)
            ) { data, _ in try JSONDecoder().decode(HealthAnalysis.self, from: data) }
        } catch FunctionsError.httpError(let status, _) {
            throw HealthAnalysisError(status: status)
        } catch let error as URLError where error.code == .notConnectedToInternet {
            throw HealthAnalysisError.offline
        }
    }

    /// A question to Leme: the leme-chat Edge Function has Claude answer it from the conversation and, when they are
    /// shared, the values in the request. Nothing of it is kept on the server.
    func askLeme(_ request: LemeRequest, for accountID: UUID) async throws -> LemeReply {
        let token: String
        do {
            token = try await imagingAccessToken(for: accountID)
        } catch is AuthError {
            throw LemeError.signedOut
        }
        do {
            let reply = try await client.functions.invoke(
                "leme-chat",
                options: FunctionInvokeOptions(headers: ["Authorization": "Bearer \(token)"], body: request, timeoutInterval: 100)
            ) { data, _ in try JSONDecoder().decode(LemeReply.self, from: data) }
            guard user?.id == accountID else { throw LemeError.signedOut }
            return reply
        } catch FunctionsError.httpError(let status, _) {
            throw LemeError(status: status)
        } catch FunctionsError.relayError {
            throw LemeError.unavailable
        }
    }

    /// The conversation with the care team, through the server functions (never the table directly).
    func careInbox(for accountID: UUID) async throws -> CareInbox {
        try ensureCareAccount(accountID)
        let inbox: CareInbox = try await client.rpc("gohealth_messages").execute().value
        try ensureCareAccount(accountID)
        return inbox
    }

    func sendCareMessage(_ body: String, for accountID: UUID) async throws -> CareInbox {
        try ensureCareAccount(accountID)
        let inbox: CareInbox = try await client.rpc("gohealth_send_message", params: ["p_body": body]).execute().value
        try ensureCareAccount(accountID)
        return inbox
    }

    func markCareMessagesRead(for accountID: UUID) async throws -> CareInbox {
        try ensureCareAccount(accountID)
        let inbox: CareInbox = try await client.rpc("gohealth_mark_messages_read").execute().value
        try ensureCareAccount(accountID)
        return inbox
    }

    /// The clinician's free times for a booking request in the conversation.
    func careBookingSlots(_ booking: UUID, for accountID: UUID) async throws -> [CareSlot] {
        try ensureCareAccount(accountID)
        let result: CareSlots = try await client.rpc("gohealth_booking_slots", params: ["p_booking": booking.uuidString]).execute().value
        try ensureCareAccount(accountID)
        return result.slots
    }

    func bookCareTime(_ booking: UUID, slot: UUID, for accountID: UUID) async throws -> CareInbox {
        try ensureCareAccount(accountID)
        let inbox: CareInbox = try await client.rpc("gohealth_book_time",
                                                    params: ["p_booking": booking.uuidString, "p_slot": slot.uuidString]).execute().value
        try ensureCareAccount(accountID)
        return inbox
    }

    func unbookCareTime(_ booking: UUID, for accountID: UUID) async throws -> CareInbox {
        try ensureCareAccount(accountID)
        let inbox: CareInbox = try await client.rpc("gohealth_unbook_time", params: ["p_booking": booking.uuidString]).execute().value
        try ensureCareAccount(accountID)
        return inbox
    }

    private func ensureCareAccount(_ accountID: UUID) throws {
        try Task.checkCancellation()
        guard betaPreferences == nil, user?.id == accountID else {
            throw URLError(.userAuthenticationRequired)
        }
    }

    private static let callbackURL = URL(string: "gohealth://auth/callback")!
    private static let backendURL = URL(string: "https://eobycmemrstuivpchqcu.supabase.co")!
    private static let publishableKey = "sb_publishable_99qA4y2mnlVBwLXKb5NTHQ_rMozPk-1"
    private static let network = URLSession(configuration: .ephemeral)
    private let client = SupabaseClient(
        supabaseURL: backendURL,
        supabaseKey: publishableKey,
        options: .init(
            auth: .init(redirectToURL: callbackURL, flowType: .pkce),
            global: .init(session: network)
        )
    )
    private let clinicalWrites = PostgrestClient(configuration: .init(
        url: backendURL.appendingPathComponent("rest/v1"),
        headers: ["apikey": publishableKey],
        logger: nil,
        fetch: { try await network.data(for: $0) }
    ))

    var displayName: String? {
        #if DEBUG
        if let betaSession { return betaSession.displayName }
        #endif
        guard let user else { return nil }
        let metadata = user.userMetadata
        let profile = user.identities?.first { $0.provider == "google" }?.identityData ?? metadata
        let candidates = [
            metadata["display_name"]?.stringValue,
            profile["full_name"]?.stringValue,
            profile["name"]?.stringValue,
            profile["given_name"]?.stringValue
        ]
        return candidates.compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
            .first { !$0.isEmpty }
    }

    var givenName: String? {
        guard betaPreferences == nil, let user else { return nil }
        let metadata = user.userMetadata
        if let customName = metadata["display_name"]?.stringValue,
           let firstName = customName.split(whereSeparator: \.isWhitespace).first {
            return String(firstName)
        }
        let googleProfile = user.identities?.first { $0.provider == "google" }?.identityData
        let name = (googleProfile?["given_name"]?.stringValue ?? metadata["given_name"]?.stringValue)?
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return name.flatMap { $0.isEmpty ? nil : $0 }
    }

    func updateDisplayName(_ name: String) async -> Bool {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { return false }
        #if DEBUG
        if betaSession != nil {
            betaSession?.displayName = trimmedName
            return true
        }
        #endif
        return await run(failure: "Namnet kunde inte sparas.") {
            try await client.auth.update(user: UserAttributes(data: ["display_name": .string(trimmedName)]))
        }
    }

    func observeSession(onAccountChanged: () -> Void) async {
        for await (_, session) in client.auth.authStateChanges {
            let previous = user?.id
            user = session?.user
            isRestoring = false
            if previous != user?.id {
                clinical = nil
                onAccountChanged()
            }
        }
    }

    func waitForInitialSession() async {
        for _ in 0..<20 where isRestoring {
            do { try await Task.sleep(for: .milliseconds(100)) } catch { return }
        }
    }

    func sendEmailLink(to email: String) async -> Bool {
        await run(failure: "Länken kunde inte skickas. Kontrollera e-postadressen och försök igen om en stund.") {
            try await client.auth.signInWithOTP(email: email)
        }
    }

    func clearError() { errorMessage = nil }

    /// Signs in with the code from the e-mail. Works in any mail app, with no link to open.
    func verifyEmailCode(email: String, code: String) async -> Bool {
        await run(failure: "Koden stämmer inte eller har gått ut. Be om en ny kod.") {
            try await client.auth.verifyOTP(email: email, token: code, type: .email)
        }
    }

    /// Password sign-in is only for accounts that already exist: it never creates one.
    func signIn(email: String, password: String) async -> Bool {
        await run(failure: "E-postadressen eller lösenordet stämmer inte. Har du inget lösenord än, använd e-postlänken.") {
            try await client.auth.signIn(email: email, password: password)
        }
    }

    /// Sets a password on the signed-in account, so it can be used for sign-in next time.
    func setPassword(_ password: String) async -> Bool {
        guard password.count >= 10 else { return false }
        #if DEBUG
        if betaSession != nil { return true }
        #endif
        return await run(failure: "Lösenordet kunde inte sparas.") {
            try await client.auth.update(user: UserAttributes(password: password))
        }
    }

    func signInWithGoogle() async {
        _ = await run(failure: "Google-inloggningen kunde inte slutföras. Försök igen eller använd e-post.") {
            try await client.auth.signInWithOAuth(provider: .google, queryParams: [("prompt", "select_account")]) { session in
                session.prefersEphemeralWebBrowserSession = true
            }
        }
    }

    // Sign in with Apple (guideline 4.8): the raw nonce goes to Supabase, its SHA-256 hash to Apple.
    private var appleNonce: String?

    func prepareAppleRequest(_ request: ASAuthorizationAppleIDRequest) {
        let nonce = Self.randomNonce()
        appleNonce = nonce
        request.requestedScopes = [.fullName, .email]
        request.nonce = SHA256.hash(data: Data(nonce.utf8)).map { String(format: "%02x", $0) }.joined()
    }

    func finishAppleSignIn(_ result: Result<ASAuthorization, Error>) async {
        let nonce = appleNonce
        appleNonce = nil
        let failure = "Apple-inloggningen kunde inte slutföras. Försök igen eller använd e-post."
        switch result {
        case .failure(let error as ASAuthorizationError) where error.code == .canceled:
            return
        case .failure:
            errorMessage = failure
        case .success(let authorization):
            guard let credential = authorization.credential as? ASAuthorizationAppleIDCredential,
                  let tokenData = credential.identityToken,
                  let idToken = String(data: tokenData, encoding: .utf8),
                  let nonce else {
                errorMessage = failure
                return
            }
            // Apple only shares the name on the very first sign-in, so keep it right away.
            let name = [credential.fullName?.givenName, credential.fullName?.familyName]
                .compactMap { $0?.trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }
                .joined(separator: " ")
            _ = await run(failure: failure) {
                let session = try await client.auth.signInWithIdToken(
                    credentials: OpenIDConnectCredentials(provider: .apple, idToken: idToken, nonce: nonce)
                )
                if !name.isEmpty, session.user.userMetadata["display_name"]?.stringValue == nil {
                    try await client.auth.update(user: UserAttributes(data: ["display_name": .string(name)]))
                }
            }
        }
    }

    private static func randomNonce(length: Int = 32) -> String {
        let charset = Array("0123456789ABCDEFGHIJKLMNOPQRSTUVXYZabcdefghijklmnopqrstuvwxyz-._")
        var generator = SystemRandomNumberGenerator()
        return String((0..<length).map { _ in charset.randomElement(using: &generator)! })
    }

    // App Store 5.1.1(v): the patient deletes the account from the app. The server keeps the
    // care provider's clinical record (patientdatalagen) but detaches it from the deleted login.
    func deleteAccount() async -> Bool {
        guard betaPreferences == nil, let id = user?.id else { return false }
        let deleted = await run(failure: "Kontot kunde inte raderas. Kontrollera anslutningen och försök igen.") {
            try await client.rpc("gohealth_delete_account").execute()
        }
        guard deleted else { return false }
        Self.removeLocalData(for: id)
        try? await client.auth.signOut(scope: .local)
        user = nil
        return true
    }

    // Every per-account preference key and file on this iPhone carries the account ID.
    private static func removeLocalData(for id: UUID) {
        let marker = id.uuidString
        let defaults = UserDefaults.standard
        for key in defaults.dictionaryRepresentation().keys where key.contains(marker) {
            defaults.removeObject(forKey: key)
        }
        // What was listened to and the pulse meanwhile belong to the phone, not to an account ID.
        GroundingStore.shared.forget()
        RouteStore.shared.forget(id)
        let manager = FileManager.default
        guard let support = manager.urls(for: .applicationSupportDirectory, in: .userDomainMask).first,
              let files = manager.enumerator(at: support, includingPropertiesForKeys: nil) else { return }
        for case let file as URL in files where file.lastPathComponent.contains(marker) {
            try? manager.removeItem(at: file)
        }
    }

    func finishEmailSignIn(_ url: URL) async {
        guard betaPreferences == nil, user == nil, url.scheme == Self.callbackURL.scheme,
              url.host == Self.callbackURL.host, url.path == Self.callbackURL.path else { return }
        _ = await run(failure: "Länken kunde inte öppnas. Be om en ny länk och öppna den på samma iPhone.") {
            try await client.auth.session(from: url)
        }
    }

    func signOut() async {
        #if DEBUG
        if let betaSession {
            self.betaSession = nil
            betaSession.preferences.removePersistentDomain(forName: Self.betaDomain)
            return
        }
        #endif
        let signedOut = await run(failure: "Utloggningen kunde inte slutföras.") {
            try await client.auth.signOut(scope: .local)
        }
        if signedOut { RouteStore.shared.leave() }
    }

    private func run(failure: String, operation: () async throws -> Void) async -> Bool {
        guard !isBusy else { return false }
        isBusy = true
        errorMessage = nil
        defer { isBusy = false }
        do {
            try await operation()
            return true
        } catch let error as ASWebAuthenticationSessionError where error.code == .canceledLogin {
            return false
        } catch {
            errorMessage = failure
            return false
        }
    }
}

private struct GoHealthSignInView: View {
    private enum Phase {
        case scanning, movingAvatar, signIn
    }

    @ObservedObject var account: GoHealthAccount
    @Binding var hasShownIntro: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.displayScale) private var displayScale
    @FocusState private var emailFocused: Bool
    @State private var email = ""
    @State private var linkSent = false
    @State private var code = ""
    @FocusState private var codeFocused: Bool
    @State private var usesPassword = false
    @State private var password = ""
    @FocusState private var passwordFocused: Bool
    @State private var phase: Phase
    @State private var scanStart: Date?
    @State private var scanComplete = false
    private let accent = Color(red: 0.73, green: 0.20, blue: 0.47)
    private let scanDuration = 5.0

    init(account: GoHealthAccount, hasShownIntro: Binding<Bool>) {
        self.account = account
        _hasShownIntro = hasShownIntro
        _phase = State(initialValue: hasShownIntro.wrappedValue ? .signIn : .scanning)
    }

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(spacing: 0) {
                    avatarStage(in: geometry.size)

                    if phase == .signIn {
                        Spacer(minLength: 4)

                        VStack(spacing: 12) {
                            portalDivider

                            if account.isRestoring {
                                ProgressView("Förbereder din profil…")
                            } else {
                                signInForm
                            }
                        }
                        .frame(maxWidth: 400)
                        .padding(.bottom, 12)
                        .transition(.opacity.combined(with: .offset(y: 18)))
                    }
                }
                .padding(.horizontal, 24)
                .frame(maxWidth: 480)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height, alignment: .top)
            }
            .scrollBounceBehavior(.basedOnSize)
            .scrollDismissesKeyboard(.interactively)
        }
        .safeAreaInset(edge: .top, spacing: 0) {
            OnboardingProgress(step: phase == .signIn ? .signIn : .intro, onSkip: onboardingSkip)
        }
        .background {
            LinearGradient(colors: [.white, Color(red: 0.973, green: 0.952, blue: 0.965)],
                           startPoint: .top, endPoint: .bottom)
                .ignoresSafeArea()
        }
        .tint(accent)
        .task(id: reduceMotion) {
            guard phase != .signIn else { return }
            if reduceMotion {
                finishIntro()
                return
            }
            await playIntro()
        }
    }

    private var onboardingSkip: (() -> Void)? {
        if phase != .signIn { return finishIntro }
        #if DEBUG
        if !account.isRestoring && !account.isBusy { return account.startBetaSession }
        #endif
        return nil
    }

    private var signInForm: some View {
        VStack(alignment: .leading, spacing: 10) {
            VStack(spacing: 5) {
                Text("Välkommen till GoHealth")
                    .font(.system(.title2, design: .serif).weight(.semibold))
                    .accessibilityAddTraits(.isHeader)

                Text(usesPassword ? "Logga in med ditt lösenord." : "Logga in eller skapa ett konto.")
                    .font(.subheadline)
                    .foregroundStyle(.secondary)
            }
            .multilineTextAlignment(.center)
            .frame(maxWidth: .infinity)
            .padding(.bottom, 4)

            HStack(spacing: 10) {
                Image(systemName: "envelope")
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
                TextField("E-postadress", text: $email)
                    .multilineTextAlignment(.leading)
                    .textContentType(.emailAddress)
                    .keyboardType(.emailAddress)
                    .textInputAutocapitalization(.never)
                    .autocorrectionDisabled()
                    .focused($emailFocused)
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 12)
            .frame(minHeight: 48)
            .background(.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
            .overlay {
                RoundedRectangle(cornerRadius: 12)
                    .strokeBorder(emailFocused ? accent.opacity(0.55) : Color.primary.opacity(0.12))
                    .allowsHitTesting(false)
            }
            .disabled(account.isBusy)

            if usesPassword {
                HStack(spacing: 10) {
                    Image(systemName: "lock")
                        .foregroundStyle(.secondary)
                        .accessibilityHidden(true)
                    SecureField("Lösenord", text: $password)
                        .textContentType(.password)
                        .focused($passwordFocused)
                        .submitLabel(.go)
                        .onSubmit(submitPassword)
                }
                .padding(.horizontal, 14)
                .padding(.vertical, 12)
                .frame(minHeight: 48)
                .background(.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
                .overlay {
                    RoundedRectangle(cornerRadius: 12)
                        .strokeBorder(passwordFocused ? accent.opacity(0.55) : Color.primary.opacity(0.12))
                        .allowsHitTesting(false)
                }
                .disabled(account.isBusy)

                Button(action: submitPassword) {
                    Text("Logga in")
                }
                .buttonStyle(GoHealthSignInButtonStyle(accent: accent, prominent: true))
                .disabled(account.isBusy || !email.contains("@") || password.isEmpty)

                Button {
                    usesPassword = false
                    password = ""
                    account.clearError()
                } label: {
                    Text("Använd e-postlänk i stället")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            } else {
                Button {
                    let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
                    Task { linkSent = await account.sendEmailLink(to: address) }
                } label: {
                    Text("Fortsätt med e-post")
                }
                .buttonStyle(GoHealthSignInButtonStyle(accent: accent, prominent: true))
                .disabled(account.isBusy || !email.contains("@"))

                if linkSent {
                    Label("Vi har skickat ett mejl. Skriv in koden från mejlet här, eller tryck på länken i det.", systemImage: "envelope")
                        .font(.footnote).foregroundStyle(.secondary)

                    HStack(spacing: 10) {
                        Image(systemName: "number")
                            .foregroundStyle(.secondary)
                            .accessibilityHidden(true)
                        TextField("Kod från mejlet", text: $code)
                            .keyboardType(.numberPad)
                            .textContentType(.oneTimeCode)
                            .focused($codeFocused)
                            .onChange(of: code) { _, value in
                                let digits = String(value.filter(\.isNumber).prefix(10))
                                if digits != value { code = digits }
                                // The e-mail code has 8 digits; the button also works for shorter codes.
                                if digits.count == 8 && !account.isBusy { submitCode() }
                            }
                    }
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(minHeight: 48)
                    .background(.white.opacity(0.62), in: RoundedRectangle(cornerRadius: 12))
                    .overlay {
                        RoundedRectangle(cornerRadius: 12)
                            .strokeBorder(codeFocused ? accent.opacity(0.55) : Color.primary.opacity(0.12))
                            .allowsHitTesting(false)
                    }
                    .disabled(account.isBusy)

                    Button(action: submitCode) {
                        Text("Bekräfta kod")
                    }
                    .buttonStyle(GoHealthSignInButtonStyle(accent: accent, prominent: true))
                    .disabled(account.isBusy || code.count < 6)
                } else {
                    Text("Har du redan ett konto loggas du in, annars skapas ett nytt.")
                        .font(.footnote).foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .center)
                        .multilineTextAlignment(.center)
                }

                Button {
                    usesPassword = true
                    linkSent = false
                    account.clearError()
                } label: {
                    Text("Logga in med lösenord")
                        .font(.footnote.weight(.semibold))
                        .foregroundStyle(accent)
                        .frame(maxWidth: .infinity, minHeight: 40)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
            #if !DEBUG
            // Release only: the Sign in with Apple entitlement is in GoHealth-Release.entitlements,
            // because free personal development teams cannot sign it into Debug builds.
            SignInWithAppleButton(.continue) { request in
                linkSent = false
                account.prepareAppleRequest(request)
            } onCompletion: { result in
                Task { await account.finishAppleSignIn(result) }
            }
            .signInWithAppleButtonStyle(.black)
            .frame(minHeight: 48)
            .clipShape(RoundedRectangle(cornerRadius: 12))
            .disabled(account.isBusy)
            #endif

            Button {
                linkSent = false
                Task { await account.signInWithGoogle() }
            } label: {
                Text("Fortsätt med Google")
            }
            .buttonStyle(GoHealthSignInButtonStyle(accent: accent, prominent: false))
            .disabled(account.isBusy)

            #if DEBUG
            Button(action: account.startBetaSession) {
                Text("Beta-login")
                    .font(.footnote.weight(.semibold))
                    .foregroundStyle(accent)
                    .frame(maxWidth: .infinity, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(account.isBusy)
            .accessibilityHint("Startar en ny lokal testprofil")
            #endif

            if account.isBusy { ProgressView().frame(maxWidth: .infinity) }
            if let message = account.errorMessage {
                Text(message).font(.footnote).foregroundStyle(.red)
            }
        }
    }

    private func submitCode() {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@"), code.count >= 6, !account.isBusy else { return }
        let entered = code
        Task {
            if await account.verifyEmailCode(email: address, code: entered) { code = "" }
        }
    }

    private func submitPassword() {
        let address = email.trimmingCharacters(in: .whitespacesAndNewlines)
        guard address.contains("@"), !password.isEmpty, !account.isBusy else { return }
        Task {
            if await account.signIn(email: address, password: password) { password = "" }
        }
    }

    private var portalDivider: some View {
        Rectangle()
            .fill(LinearGradient(colors: [.clear, accent.opacity(0.24), .clear],
                                 startPoint: .leading, endPoint: .trailing))
            .frame(height: 1 / displayScale)
            .accessibilityHidden(true)
    }

    private func avatarStage(in size: CGSize) -> some View {
        let isFullscreen = phase == .scanning
        return TimelineView(.animation(paused: !isFullscreen || scanComplete)) { context in
            let progress = scanProgress(at: context.date)
            VStack(spacing: isFullscreen ? 18 : 8) {
                if isFullscreen {
                    VStack(spacing: 10) {
                        Text("Se din hälsa i 3D")
                            .font(.largeTitle.bold())
                            .accessibilityAddTraits(.isHeader)
                        Text("Din kropp och dina mätningar, samlade på ett ställe.")
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    .transition(.opacity)
                }

                avatarPreview(progress: progress)
                    .frame(maxWidth: 320)
                    .frame(height: min(size.height * (isFullscreen ? 0.60 : 0.59), 500))

                if isFullscreen {
                    VStack(spacing: 8) {
                        Text("Förhandsvisning av kroppsöversikten")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                        ProgressView(value: progress)
                            .frame(maxWidth: 200)
                            .accessibilityHidden(true)
                    }
                    .transition(.opacity)
                }
            }
            .multilineTextAlignment(.center)
            .padding(.vertical, isFullscreen ? 24 : 4)
            .frame(maxWidth: .infinity, minHeight: isFullscreen ? size.height : 0)
        }
    }

    private func playIntro() async {
        scanStart = .now
        do {
            try await Task.sleep(for: .seconds(scanDuration))
            guard phase == .scanning else { return }
            scanComplete = true
            try await Task.sleep(for: .milliseconds(500))
            guard phase == .scanning else { return }
            withAnimation(.easeInOut(duration: 0.8)) { phase = .movingAvatar }
            try await Task.sleep(for: .milliseconds(800))
        } catch {
            return
        }
        if phase == .movingAvatar { finishIntro() }
    }

    private func finishIntro() {
        hasShownIntro = true
        withAnimation(reduceMotion ? nil : .easeOut(duration: 0.45)) { phase = .signIn }
    }

    private func scanProgress(at time: Date) -> CGFloat {
        if phase != .scanning || reduceMotion || scanComplete { return 1 }
        guard let scanStart else { return 0 }
        return CGFloat(min(1, max(0, time.timeIntervalSince(scanStart) / scanDuration)))
    }

    private func avatarPreview(progress: CGFloat) -> some View {
        GeometryReader { geometry in
            let height = geometry.size.height
            let scanY = height * progress
            ZStack(alignment: .top) {
                RadialGradient(colors: [accent.opacity(0.08), .clear], center: .center,
                               startRadius: 0, endRadius: height * 0.55)

                // The preview uses the right half of the bundled pair of figures.
                Image("BodyFigures")
                    .resizable()
                    .frame(width: height * 1.5, height: height)
                    .offset(x: -height * 0.375)
                    .frame(width: height * 0.75, height: height)
                    .clipped()
                    .frame(width: geometry.size.width, height: height)
                    .blendMode(.multiply)
                    .mask(alignment: .top) { Rectangle().frame(height: scanY) }

                if progress < 1 {
                    Rectangle()
                        .fill(LinearGradient(colors: [.clear, accent, .clear],
                                             startPoint: .leading, endPoint: .trailing))
                        .frame(height: 2)
                        .shadow(color: accent.opacity(0.6), radius: 4)
                        .offset(y: scanY)
                }
            }
            .frame(width: geometry.size.width, height: height)
            .clipped()
        }
        .accessibilityHidden(true)
    }
}

private struct GoHealthSignInButtonStyle: ButtonStyle {
    @Environment(\.isEnabled) private var isEnabled
    let accent: Color
    let prominent: Bool

    func makeBody(configuration: Configuration) -> some View {
        let filled = prominent && isEnabled
        let shape = RoundedRectangle(cornerRadius: 12)
        configuration.label
            .font(.subheadline.weight(.semibold))
            .multilineTextAlignment(.center)
            .foregroundStyle(filled ? Color.white : (isEnabled ? Color.primary : Color.secondary))
            .padding(.horizontal, 14)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 46)
            .background {
                if filled {
                    shape.fill(LinearGradient(colors: [accent, Color(red: 0.54, green: 0.12, blue: 0.33)],
                                              startPoint: .topLeading, endPoint: .bottomTrailing))
                } else {
                    shape.fill(prominent ? accent.opacity(0.08) : Color.white.opacity(0.38))
                }
            }
            .overlay { shape.strokeBorder(filled ? Color.clear : Color.primary.opacity(0.10)) }
            .contentShape(shape)
            .opacity(configuration.isPressed ? 0.78 : 1)
    }
}
