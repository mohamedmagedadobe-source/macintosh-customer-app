import Foundation
import SwiftUI

// MARK: - Macintosh Customer App — central store
// Single source of truth for auth, language/theme, devices, bookings, tickets,
// notifications and self-check items. Simulated auth only — no real backend yet.
// Water-resistant is NOT waterproof — never promise waterproofing after a repair.

enum AppTheme: String, Codable, CaseIterable {
    case light
    case dark
}

final class AppStore: ObservableObject {

    // MARK: - Brand constants

    /// Macintosh orange #F47A20 — the single source of truth for the
    /// brand orange. Every view uses `AppStore.brandOrange`, never a
    /// literal RGB triple (an earlier wrong orange literal was replaced).
    static let brandOrange = Color(red: 0.957, green: 0.478, blue: 0.125)

    /// Inspection (التشيك) fee — paid, not free.
    static let inspectionFeeEGP = 50

    static let paymentMethods = ["InstaPay", "Visa", "Apple Pay", "Vodafone Cash"]

    static let branchAddress = "73 Zahraa Street, Dokki"
    static let branchHoursAr = "الأحد – الخميس، 10 صباحًا – 8 مساءً"
    static let branchHoursEn = "Sun–Thu, 10:00 AM–8:00 PM"

    /// Email already taken by the demo account — register() rejects it (duplicate check).
    static let demoEmail = "demo@macintosh-eg.com"

    /// DEMO owner-admin credentials (Mohamed Maged's own account, at his
    /// request): username `mohamedmaged`, password as below. DEMO ONLY —
    /// plain values in code for the trial build; the real backend will
    /// replace this with real auth. Change/remove before production use.
    static let adminDemoUsername = "mohamedmaged"
    static let adminDemoPassword = "1922"

    // MARK: - UserDefaults keys

    private static let languageKey = "app.language"
    private static let themeKey = "app.theme"

    // MARK: - Published state

    @Published var language: AppLanguage = .arabic {
        didSet { UserDefaults.standard.set(language.rawValue, forKey: Self.languageKey) }
    }

    /// DEFAULT LIGHT — dark only when the user enables it.
    @Published var theme: AppTheme = .light {
        didSet { UserDefaults.standard.set(theme.rawValue, forKey: Self.themeKey) }
    }

    @Published var currentUser: CustomerProfile? {
        didSet { save() }
    }

    /// All accounts (admin + customers + staff). Customer registrations are
    /// created `.approved` (auto-approved — customers enter immediately);
    /// only staff accounts are created `.pending`, waiting for admin approval.
    @Published var accounts: [UserAccount] = [] {
        didSet { save() }
    }

    /// The account that just registered and is waiting for OTP verification.
    /// Once the OTP is verified, this account is signed in immediately
    /// (customers are auto-approved — there is no admin-approval wait).
    @Published var pendingRegistrationAccount: UserAccount? = nil

    /// True when the signed-in user is the owner admin (Mohamed Maged).
    var isAdmin: Bool { currentUser?.role == .admin }

    @Published var isGuest: Bool = false

    @Published var devices: [CustomerDevice] = [] {
        didSet { save() }
    }

    @Published var bookings: [Booking] = [] {
        didSet { save() }
    }

    @Published var tickets: [RepairTicket] = [] {
        didSet { save() }
    }

    @Published var notifications: [AppNotification] = [] {
        didSet { save() }
    }

    @Published var selfCheckItems: [SelfCheckItem] = []

    var isAuthenticated: Bool { currentUser != nil || isGuest }

    // MARK: - Persistence (JSON in Documents)

    private static let storeFileName = "macintosh-customer.json"

    private struct PersistedData: Codable {
        var devices: [CustomerDevice] = []
        var bookings: [Booking] = []
        var tickets: [RepairTicket] = []
        var notifications: [AppNotification] = []
        var user: CustomerProfile? = nil
        var accounts: [UserAccount] = []
    }

    private var storeFileURL: URL? {
        FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first?
            .appendingPathComponent(Self.storeFileName)
    }

    init() {
        // Restore language / theme (didSet does not fire during init, so no double write).
        if let rawLanguage = UserDefaults.standard.string(forKey: Self.languageKey),
           let savedLanguage = AppLanguage(rawValue: rawLanguage) {
            self.language = savedLanguage
        }
        if let rawTheme = UserDefaults.standard.string(forKey: Self.themeKey),
           let savedTheme = AppTheme(rawValue: rawTheme) {
            self.theme = savedTheme
        }

        load()

        // First launch: seed the owner admin account + demo accounts.
        if accounts.isEmpty {
            seedAccounts()
        }

        // First launch with an empty store: seed clearly-labelled demo data.
        if devices.isEmpty && bookings.isEmpty && tickets.isEmpty {
            seedDemoData()
        }
        // Property observers do not fire during init, so persist explicitly.
        save()
    }

    private func load() {
        guard let url = storeFileURL,
              let data = try? Data(contentsOf: url),
              let saved = try? JSONDecoder().decode(PersistedData.self, from: data) else { return }
        self.devices = saved.devices
        self.bookings = saved.bookings
        self.tickets = saved.tickets
        self.notifications = saved.notifications
        self.currentUser = saved.user
        self.accounts = saved.accounts
    }

    func save() {
        guard let url = storeFileURL else { return }
        let data = PersistedData(
            devices: devices,
            bookings: bookings,
            tickets: tickets,
            notifications: notifications,
            user: currentUser,
            accounts: accounts
        )
        try? JSONEncoder().encode(data).write(to: url, options: [.atomic])
    }

    // MARK: - Accounts & staff approval

    /// Owner admin (Mohamed Maged) + demo accounts. The admin signs in with
    /// the DEMO username + password above (see signInAsAdmin). No other real
    /// password is stored anywhere.
    private func seedAccounts() {
        accounts = [
            UserAccount(name: "Mohamed Maged", username: Self.adminDemoUsername, role: .admin, status: .approved, isDemo: true),
            UserAccount(name: "Demo Customer", email: Self.demoEmail, phone: "+201002345678", role: .customer, status: .approved, isDemo: true),
            UserAccount(name: "Ahmed Samy", username: "ahmed.samy", email: "ahmed.samy@example.com", phone: "+201223456789", role: .staff, status: .pending, isDemo: true),
        ]
    }

    /// Matches an account by email, phone, or username (staff sign in with
    /// their username). Case-insensitive for email/username. Phone numbers
    /// are compared in canonical 11-digit form, so "+2010...", "2010..."
    /// and "010..." all match the same account.
    func account(matching identifier: String) -> UserAccount? {
        let clean = identifier.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let cleanPhone = AuthService.normalizedEgyptianPhone(clean)
        return accounts.first {
            $0.email.lowercased() == clean
            || (cleanPhone != nil && AuthService.normalizedEgyptianPhone($0.phone) == cleanPhone)
            || (!$0.username.isEmpty && $0.username.lowercased() == clean)
        }
    }

    /// Approve a pending STAFF account: the employee can now sign in, and
    /// they get a notification. Only the admin can call this (enforced by
    /// the UI). Customers never go through this — they are auto-approved.
    func approveAccount(_ id: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].status = .approved
        addNotification(
            title: L.t("تم قبول حسابك", "Your account was approved", lang: language),
            body: L.t(
                "وافق محمد على حسابك يا \(accounts[index].name). تقدر تسجّل دخولك دلوقتي.",
                "Mohamed approved your account, \(accounts[index].name). You can now sign in.",
                lang: language
            )
        )
    }

    /// Reject a pending STAFF account: it can never sign in, and the employee
    /// is notified.
    func rejectAccount(_ id: UUID) {
        guard let index = accounts.firstIndex(where: { $0.id == id }) else { return }
        accounts[index].status = .rejected
        addNotification(
            title: L.t("تم رفض حسابك", "Your account was rejected", lang: language),
            body: L.t(
                "تم رفض حساب \(accounts[index].name) من الأدمن، ومش هيقدر يسجّل دخول.",
                "The account for \(accounts[index].name) was rejected by the admin and cannot sign in.",
                lang: language
            )
        )
    }

    // MARK: - Branch hours

    /// Closed Friday (weekday 6) and Saturday (weekday 7). Open Sun–Thu 10:00–20:00.
    func isBranchClosed(on date: Date) -> Bool {
        let weekday = Calendar.current.component(.weekday, from: date)
        return weekday == 6 || weekday == 7
    }

    /// Hourly slots from 10:00 AM to 7:00 PM (last start — branch closes 8:00 PM).
    /// Empty when the branch is closed that day.
    func availableTimeSlots(on date: Date) -> [String] {
        guard !isBranchClosed(on: date) else { return [] }
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "h:mm a"
        let calendar = Calendar.current
        return (10...19).compactMap { hour in
            calendar.date(bySettingHour: hour, minute: 0, second: 0, of: date)
                .map { formatter.string(from: $0) }
        }
    }

    // MARK: - Auth (SIMULATED — no real backend; demo only)
    //
    // Approval flow (Mohamed's rule): pending approval is for EMPLOYEES only.
    // Customers are auto-approved — they register, verify the OTP, and enter
    // the app immediately. A staff account is created as `.pending` and
    // CANNOT sign in until the owner admin approves it. `.rejected` staff
    // accounts never sign in. The owner admin (Mohamed Maged) signs in with
    // the DEMO username + password in `adminDemoUsername` / `adminDemoPassword`.

    enum SignInResult {
        case success
        case invalidCredentials
        case pending
        case rejected
    }

    enum RegistrationResult {
        case created(UserAccount)
        case duplicate
        case invalid
    }

    /// Signs the given account in as the current user.
    private func signInAsAccount(_ account: UserAccount) {
        currentUser = CustomerProfile(
            name: account.name, email: account.email, phone: account.phone,
            countryCode: account.countryCode, role: account.role, accountStatus: .approved
        )
        isGuest = false
    }

    /// Simulated sign-in. Customers sign in as soon as the account exists
    /// (they are approved by definition). Staff sign in by username (or
    /// email/phone) only when `.approved`: pending staff get `.pending`
    /// (with a "waiting for admin approval" message in the UI); rejected
    /// staff get `.rejected`. The owner admin signs in ONLY with the DEMO
    /// username + password. Unknown/invalid input gets `.invalidCredentials`.
    func signIn(emailOrPhone: String, password: String) -> SignInResult {
        let input = emailOrPhone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !password.isEmpty else { return .invalidCredentials }
        // Owner admin (Mohamed Maged): DEMO username + password only.
        if input.lowercased() == Self.adminDemoUsername {
            guard password == Self.adminDemoPassword else { return .invalidCredentials }
            if let admin = accounts.first(where: { $0.role == .admin }) {
                signInAsAccount(admin)
            } else {
                currentUser = CustomerProfile(name: "Mohamed Maged", role: .admin, accountStatus: .approved)
                isGuest = false
            }
            return .success
        }
        guard AuthService.isValidEmail(input) || AuthService.isValidEgyptianPhone(input) || account(matching: input) != nil else {
            return .invalidCredentials
        }
        guard let account = account(matching: input) else { return .invalidCredentials }
        // Accounts created by register()/registerStaff() store the password
        // the user chose — verify it. Seeded demo accounts have no stored
        // password (empty), so any password is accepted for them (demo only).
        if !account.password.isEmpty && account.password != password {
            return .invalidCredentials
        }
        if account.role == .customer {
            // Customers are auto-approved — the account existing is enough.
            signInAsAccount(account)
            return .success
        }
        switch account.status {
        case .pending: return .pending
        case .rejected: return .rejected
        case .approved:
            signInAsAccount(account)
            return .success
        }
    }

    /// Owner-admin sign-in (Mohamed Maged) with the DEMO username + password
    /// above. Returns false when they don't match — the admin stays signed
    /// out. DEMO ONLY: the real backend will replace this with real auth.
    func signInAsAdmin(username: String, password: String) -> Bool {
        let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard cleanUsername == Self.adminDemoUsername, password == Self.adminDemoPassword else { return false }
        if let admin = accounts.first(where: { $0.role == .admin }) {
            signInAsAccount(admin)
        } else {
            currentUser = CustomerProfile(name: "Mohamed Maged", role: .admin, accountStatus: .approved)
            isGuest = false
        }
        return true
    }

    /// Simulated CUSTOMER registration. Validates the fields, rejects
    /// duplicates, and creates the account as `.approved` — the customer is
    /// auto-approved. The phone is stored in canonical 11-digit form
    /// ("010...") so sign-in matches it whatever form the user types.
    /// The OTP step verifies the contact; once verified,
    /// `completeRegistrationAfterOTP()` signs the customer in immediately.
    func register(name: String, email: String, phone: String, password: String) -> RegistrationResult {
        let cleanName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanEmail = email.trimmingCharacters(in: .whitespacesAndNewlines)
        let cleanPhone = phone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !cleanName.isEmpty else { return .invalid }
        guard AuthService.isValidEmail(cleanEmail) else { return .invalid }
        guard let canonicalPhone = AuthService.normalizedEgyptianPhone(cleanPhone) else { return .invalid }
        guard AuthService.isValidPassword(password) else { return .invalid }
        guard account(matching: cleanEmail) == nil, account(matching: canonicalPhone) == nil else {
            return .duplicate
        }
        let account = UserAccount(name: cleanName, email: cleanEmail, phone: canonicalPhone, password: password, role: .customer, status: .approved)
        accounts.append(account)
        pendingRegistrationAccount = account
        return .created(account)
    }

    /// Called after the OTP is verified for a fresh registration: signs the
    /// newly registered (auto-approved) customer in immediately.
    func completeRegistrationAfterOTP() {
        guard let account = pendingRegistrationAccount else { return }
        pendingRegistrationAccount = nil
        signInAsAccount(account)
    }

    /// Creates a STAFF account (username + password) as `.pending` — it
    /// CANNOT sign in until the owner admin approves it in Profile → Admin —
    /// Staff Account Approvals. Called only from the Admin panel
    /// (Profile → Admin — Staff Account Approvals); there is no staff
    /// sign-up on the login screen. Customers never use this — see
    /// register(). Staff sign in later with this username + password.
    func registerStaff(username: String, password: String) -> RegistrationResult {
        let cleanUsername = username.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !cleanUsername.isEmpty else { return .invalid }
        guard AuthService.isValidPassword(password) else { return .invalid }
        guard account(matching: cleanUsername) == nil else { return .duplicate }
        let account = UserAccount(name: cleanUsername, username: cleanUsername, password: password, role: .staff, status: .pending)
        accounts.append(account)
        return .created(account)
    }

    /// DEMO OTP — simulated only. The demo code is "123456"; there is no real SMS/email.
    func verifyOTP(_ code: String) -> Bool {
        code.trimmingCharacters(in: .whitespacesAndNewlines) == "123456"
    }

    /// SIMULATED Google sign-in — creates an APPROVED customer account and
    /// signs in immediately (customers are auto-approved). Never claims a
    /// real Google account.
    func signInWithGoogleSimulated() {
        let email = "demo.google@macintosh-eg.com"
        if let existing = account(matching: email) {
            signInAsAccount(existing)
        } else {
            let newAccount = UserAccount(name: "Google User", email: email, role: .customer, status: .approved, isDemo: true)
            accounts.append(newAccount)
            signInAsAccount(newAccount)
        }
    }

    /// SIMULATED Apple sign-in — creates an APPROVED customer account and
    /// signs in immediately (customers are auto-approved). Never claims a
    /// real Apple account.
    func signInWithAppleSimulated() {
        let email = "demo.apple@macintosh-eg.com"
        if let existing = account(matching: email) {
            signInAsAccount(existing)
        } else {
            let newAccount = UserAccount(name: "Apple User", email: email, role: .customer, status: .approved, isDemo: true)
            accounts.append(newAccount)
            signInAsAccount(newAccount)
        }
    }

    func continueAsGuest() {
        isGuest = true
    }

    func signOut() {
        currentUser = nil
        isGuest = false
    }

    // MARK: - Devices

    @discardableResult
    func addDevice(family: DeviceFamily, model: DeviceModel?, serial: String) -> CustomerDevice {
        let device = CustomerDevice(family: family, model: model, serial: serial)
        devices.append(device)
        return device
    }

    func device(for id: UUID) -> CustomerDevice? {
        devices.first { $0.id == id }
    }

    // MARK: - Bookings & tickets

    /// Creates the booking AND its repair ticket (stage .bookingConfirmed) AND a notification.
    @discardableResult
    func createBooking(device: CustomerDevice, service: String, date: Date, timeSlot: String, notes: String) -> Booking {
        let booking = Booking(device: device, service: service, date: date, timeSlot: timeSlot, notes: notes)
        bookings.append(booking)
        let ticket = RepairTicket(bookingId: booking.id, deviceId: device.id, stage: .bookingConfirmed)
        tickets.append(ticket)
        addNotification(
            title: L.t("تم تأكيد الحجز", "Booking confirmed", lang: language),
            body: L.t(
                "تم تأكيد حجزك لخدمة \(service) يوم \(formattedDay(date)) الساعة \(timeSlot). رسوم الفحص 50 جنيه.",
                "Your booking for \(service) on \(formattedDay(date)) at \(timeSlot) is confirmed. Inspection fee EGP 50.",
                lang: language
            )
        )
        return booking
    }

    /// Customer approves the proposal: records the chosen part kind and moves the
    /// ticket to .repairInProgress. Warranty is NOT activated here — only at delivery.
    func approveProposal(ticketId: UUID, partKind: PartKind) {
        guard let index = tickets.firstIndex(where: { $0.id == ticketId }) else { return }
        tickets[index].chosenPartKind = partKind
        tickets[index].stage = .repairInProgress
        addNotification(
            title: L.t("تمت الموافقة على العرض", "Proposal approved", lang: language),
            body: L.t(
                "وافقت على العرض بقطعة \(partKind.labelAr) (ضمان \(partKind.months) أشهر). الصيانة جارية الآن.",
                "You approved the proposal with a \(partKind.labelEn) part (\(partKind.months)-month warranty). Repair is now in progress.",
                lang: language
            )
        )
    }

    /// Delivery: stage = .delivered, deliveredAt = now, and the device warranty is
    /// activated from the chosen part kind (starts now, runs partKind.months).
    func markDelivered(ticketId: UUID) {
        guard let index = tickets.firstIndex(where: { $0.id == ticketId }) else { return }
        let now = Date()
        tickets[index].stage = .delivered
        tickets[index].deliveredAt = now
        if let deviceIndex = devices.firstIndex(where: { $0.id == tickets[index].deviceId }),
           let chosen = tickets[index].chosenPartKind {
            devices[deviceIndex].warranty = Warranty(partKind: chosen, startsAt: now)
        }
        addNotification(
            title: L.t("تم التسليم", "Delivered", lang: language),
            body: L.t(
                "تم تسليم جهازك. الضمان مفعّل من اليوم.",
                "Your device has been delivered. The warranty starts today.",
                lang: language
            )
        )
    }

    func ticket(for id: UUID) -> RepairTicket? {
        tickets.first { $0.id == id }
    }

    // MARK: - Notifications

    func addNotification(title: String, body: String) {
        notifications.insert(AppNotification(title: title, body: body), at: 0)
    }

    func markNotificationRead(_ id: UUID) {
        guard let index = notifications.firstIndex(where: { $0.id == id }) else { return }
        notifications[index].isRead = true
    }

    // MARK: - Demo data

    /// ONE demo device (iPhone 15 Pro) + ONE booking + ONE ticket at .diagnosis with a
    /// genuine proposal. All of it is clearly labelled demo. Only called when the store
    /// is empty on first launch.
    func seedDemoData() {
        guard devices.isEmpty && bookings.isEmpty && tickets.isEmpty else { return }

        let demoModel = ModelCatalog.iPhones.first { $0.id == "iphone-15-pro" }
            ?? DeviceModel(id: "iphone-15-pro", family: .iPhone, name: "iPhone 15 Pro", chip: "A17 Pro", year: 2023)
        let device = addDevice(family: .iPhone, model: demoModel, serial: "DEMO12345678")

        let bookingDate = nextOpenDay(from: Date())
        let booking = createBooking(
            device: device,
            service: "Screen replacement",
            date: bookingDate,
            timeSlot: "10:00 AM",
            notes: "Demo booking — حجز تجريبي"
        )

        if let ticketIndex = tickets.firstIndex(where: { $0.bookingId == booking.id }) {
            tickets[ticketIndex].stage = .diagnosis
            tickets[ticketIndex].proposal = RepairProposal(
                partKind: .genuine,
                priceEGP: 4500,
                notes: "Demo proposal — عرض تجريبي (not a real price). Genuine part: 12-month warranty; copy part: 3-month warranty."
            )
            tickets[ticketIndex].inspectionNotes = "Demo inspection notes — ملاحظات فحص تجريبية"
        }
        if let bookingIndex = bookings.firstIndex(where: { $0.id == booking.id }) {
            bookings[bookingIndex].feeAgreed = true
        }
    }

    // MARK: - Helpers

    /// Next branch-open day after `date`, at 10:00 AM.
    private func nextOpenDay(from date: Date) -> Date {
        let calendar = Calendar.current
        var candidate = calendar.date(byAdding: .day, value: 1, to: date) ?? date
        while isBranchClosed(on: candidate) {
            candidate = calendar.date(byAdding: .day, value: 1, to: candidate) ?? candidate
        }
        return calendar.date(bySettingHour: 10, minute: 0, second: 0, of: candidate) ?? candidate
    }

    private func formattedDay(_ date: Date) -> String {
        let formatter = DateFormatter()
        formatter.locale = language == .arabic
            ? Locale(identifier: "ar_EG")
            : Locale(identifier: "en_US_POSIX")
        formatter.dateStyle = .medium
        formatter.timeStyle = .none
        return formatter.string(from: date)
    }
}
