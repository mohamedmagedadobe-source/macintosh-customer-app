import Foundation

// MARK: - Macintosh Customer App — customer models
// Brand facts (single source of truth lives in AppStore):
// inspection fee EGP 50; genuine parts = 12 months warranty, copy parts = 3 months.
// Water-resistant is NOT waterproof — never promise waterproofing after a repair.

// MARK: - Part kind & warranty

enum PartKind: String, Codable, CaseIterable {
    case genuine
    case copy

    /// Warranty length in months: genuine 12, copy 3.
    var months: Int {
        switch self {
        case .genuine: return 12
        case .copy: return 3
        }
    }

    var labelAr: String {
        switch self {
        case .genuine: return "أصلي"
        case .copy: return "تقليد"
        }
    }

    var labelEn: String {
        switch self {
        case .genuine: return "Genuine"
        case .copy: return "Copy"
        }
    }
}

struct Warranty: Codable {
    var partKind: PartKind
    var startsAt: Date
    var endsAt: Date
    /// Stored snapshot of whether the warranty was active when last computed.
    /// Use `currentlyActive` for a live check — this stored value can go stale.
    var isActive: Bool

    /// Live check against the current date.
    var currentlyActive: Bool {
        let now = Date()
        return now >= startsAt && now <= endsAt
    }

    init(partKind: PartKind, startsAt: Date, endsAt: Date, isActive: Bool? = nil) {
        self.partKind = partKind
        self.startsAt = startsAt
        self.endsAt = endsAt
        if let isActive {
            self.isActive = isActive
        } else {
            let now = Date()
            self.isActive = now >= startsAt && now <= endsAt
        }
    }

    /// Convenience: warranty starting at `startsAt`, running `partKind.months`.
    /// Warranty is ONLY activated at delivery (see AppStore.markDelivered) — never at approval.
    init(partKind: PartKind, startsAt: Date) {
        self.partKind = partKind
        self.startsAt = startsAt
        if let end = Calendar.current.date(byAdding: .month, value: partKind.months, to: startsAt) {
            self.endsAt = end
        } else {
            self.endsAt = startsAt.addingTimeInterval(TimeInterval(partKind.months) * 30 * 24 * 3600)
        }
        let now = Date()
        self.isActive = now >= startsAt && now <= endsAt
    }

    mutating func refreshActiveStatus() {
        isActive = currentlyActive
    }
}

// MARK: - Accounts & admin approval
//
// CUSTOMERS are auto-approved: a new customer registers, verifies the OTP,
// and enters the app immediately — no approval step, no pending state.
// STAFF accounts are the only ones that need approval: a new staff account
// is created as `.pending` and CANNOT sign in until the owner admin
// (Mohamed Maged) approves it in Profile → Admin — Account Approvals.
// `.rejected` staff accounts may never sign in. The admin account is
// Mohamed's own owner account.

enum AccountStatus: String, Codable, CaseIterable {
    case pending
    case approved
    case rejected

    var labelAr: String {
        switch self {
        case .pending: return "قيد الانتظار"
        case .approved: return "مقبول"
        case .rejected: return "مرفوض"
        }
    }

    var labelEn: String {
        switch self {
        case .pending: return "Pending"
        case .approved: return "Approved"
        case .rejected: return "Rejected"
        }
    }
}

enum AccountRole: String, Codable {
    case customer
    /// Employee / staff member — the only role that needs admin approval.
    case staff
    case admin

    var labelAr: String {
        switch self {
        case .customer: return "عميل"
        case .staff: return "موظف"
        case .admin: return "أدمن"
        }
    }

    var labelEn: String {
        switch self {
        case .customer: return "Customer"
        case .staff: return "Staff"
        case .admin: return "Admin"
        }
    }
}

struct UserAccount: Identifiable, Codable {
    var id: UUID
    var name: String
    /// Sign-in username (staff accounts sign in with this; for customers it
    /// is usually empty — they sign in with email/phone).
    var username: String
    var email: String
    var phone: String
    var countryCode: String
    /// DEMO ONLY: simulated local password, stored in plain text in the
    /// app's local JSON store. Seeded demo accounts have an empty password
    /// (any password is accepted for them); accounts created by register()
    /// / registerStaff() store the password the user chose, and signIn()
    /// verifies it. The real backend will replace this with real auth —
    /// never ship a real password in plain text.
    var password: String
    var role: AccountRole
    var status: AccountStatus
    var createdAt: Date
    var isDemo: Bool

    init(
        id: UUID = UUID(),
        name: String,
        username: String = "",
        email: String = "",
        phone: String = "",
        countryCode: String = "+20",
        password: String = "",
        role: AccountRole = .customer,
        status: AccountStatus = .pending,
        createdAt: Date = Date(),
        isDemo: Bool = false
    ) {
        self.id = id
        self.name = name
        self.username = username
        self.email = email
        self.phone = phone
        self.countryCode = countryCode
        self.password = password
        self.role = role
        self.status = status
        self.createdAt = createdAt
        self.isDemo = isDemo
    }

    /// Custom decoding: `username` was added later, so older saved data
    /// (without that key) still loads instead of wiping the store.
    init(from decoder: Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        id = try container.decodeIfPresent(UUID.self, forKey: .id) ?? UUID()
        name = try container.decodeIfPresent(String.self, forKey: .name) ?? ""
        username = try container.decodeIfPresent(String.self, forKey: .username) ?? ""
        email = try container.decodeIfPresent(String.self, forKey: .email) ?? ""
        phone = try container.decodeIfPresent(String.self, forKey: .phone) ?? ""
        countryCode = try container.decodeIfPresent(String.self, forKey: .countryCode) ?? "+20"
        password = try container.decodeIfPresent(String.self, forKey: .password) ?? ""
        role = try container.decodeIfPresent(AccountRole.self, forKey: .role) ?? .customer
        status = try container.decodeIfPresent(AccountStatus.self, forKey: .status) ?? .pending
        createdAt = try container.decodeIfPresent(Date.self, forKey: .createdAt) ?? Date()
        isDemo = try container.decodeIfPresent(Bool.self, forKey: .isDemo) ?? false
    }
}

// MARK: - Customer profile

struct CustomerProfile: Identifiable, Codable {
    var id: UUID
    var name: String
    var email: String
    var phone: String
    var countryCode: String
    var photoData: Data?
    /// Role/status of the account this profile signed in with (approved only).
    var role: AccountRole
    var accountStatus: AccountStatus

    init(
        id: UUID = UUID(),
        name: String = "",
        email: String = "",
        phone: String = "",
        countryCode: String = "+20",
        photoData: Data? = nil,
        role: AccountRole = .customer,
        accountStatus: AccountStatus = .approved
    ) {
        self.id = id
        self.name = name
        self.email = email
        self.phone = phone
        self.countryCode = countryCode
        self.photoData = photoData
        self.role = role
        self.accountStatus = accountStatus
    }
}

// MARK: - Customer device

struct CustomerDevice: Identifiable, Codable {
    var id: UUID
    var family: DeviceFamily
    var model: DeviceModel?
    var serialNumber: String
    var nickname: String
    var warranty: Warranty?
    var diagnostics: DiagnosticsResult
    var addedAt: Date

    init(
        id: UUID = UUID(),
        family: DeviceFamily,
        model: DeviceModel? = nil,
        serialNumber: String = "",
        nickname: String? = nil,
        warranty: Warranty? = nil,
        diagnostics: DiagnosticsResult = DiagnosticsResult(),
        addedAt: Date = Date()
    ) {
        self.id = id
        self.family = family
        self.model = model
        self.serialNumber = serialNumber
        self.nickname = nickname ?? model?.name ?? family.rawValue
        self.warranty = warranty
        self.diagnostics = diagnostics
        self.addedAt = addedAt
    }

    /// Convenience init used by AppStore.addDevice.
    init(family: DeviceFamily, model: DeviceModel? = nil, serial: String) {
        self.init(family: family, model: model, serialNumber: serial)
    }

    /// Display name: the model name when known, otherwise the family name
    /// (e.g. a device saved as "Other" with no listed model).
    var displayName: String { model?.displayName ?? family.rawValue }

    /// "Chip • Year" when a model is known, otherwise empty.
    var modelDetailText: String {
        guard let model else { return "" }
        return "\(model.chip) • \(model.year)"
    }
}

// MARK: - Repair proposal

struct RepairProposal: Codable {
    var partKind: PartKind
    var priceEGP: Int
    var warrantyMonths: Int
    var notes: String

    init(partKind: PartKind, priceEGP: Int, warrantyMonths: Int? = nil, notes: String = "") {
        self.partKind = partKind
        self.priceEGP = priceEGP
        self.warrantyMonths = warrantyMonths ?? partKind.months
        self.notes = notes
    }
}

// MARK: - Booking

enum BookingStatus: String, Codable, CaseIterable {
    case upcoming
    case inProgress
    case completed
    case cancelled

    var labelAr: String {
        switch self {
        case .upcoming: return "قادم"
        case .inProgress: return "جارٍ"
        case .completed: return "مكتمل"
        case .cancelled: return "ملغي"
        }
    }

    var labelEn: String {
        switch self {
        case .upcoming: return "Upcoming"
        case .inProgress: return "In progress"
        case .completed: return "Completed"
        case .cancelled: return "Cancelled"
        }
    }
}

struct Booking: Identifiable, Codable {
    var id: UUID
    var deviceId: UUID
    var service: String
    var date: Date
    var timeSlot: String
    var status: BookingStatus
    var feeAgreed: Bool
    var notes: String
    var createdAt: Date

    init(
        id: UUID = UUID(),
        deviceId: UUID,
        service: String = "",
        date: Date = Date(),
        timeSlot: String = "",
        status: BookingStatus = .upcoming,
        feeAgreed: Bool = false,
        notes: String = "",
        createdAt: Date = Date()
    ) {
        self.id = id
        self.deviceId = deviceId
        self.service = service
        self.date = date
        self.timeSlot = timeSlot
        self.status = status
        self.feeAgreed = feeAgreed
        self.notes = notes
        self.createdAt = createdAt
    }

    /// Convenience init used by AppStore.createBooking.
    init(device: CustomerDevice, service: String, date: Date, timeSlot: String, notes: String = "") {
        self.init(deviceId: device.id, service: service, date: date, timeSlot: timeSlot, notes: notes)
    }
}

// MARK: - Repair ticket (9 stages)

enum RepairStage: String, Codable, CaseIterable {
    case bookingConfirmed
    case received
    case inspection
    case diagnosis
    case proposalSent
    case awaitingApproval
    case repairInProgress
    case qualityCheck
    case delivered

    var index: Int {
        Self.allCases.firstIndex(of: self) ?? 0
    }

    var labelAr: String {
        switch self {
        case .bookingConfirmed: return "تم تأكيد الحجز"
        case .received: return "تم الاستلام"
        case .inspection: return "الفحص"
        case .diagnosis: return "التشخيص"
        case .proposalSent: return "تم إرسال العرض"
        case .awaitingApproval: return "بانتظار موافقتك"
        case .repairInProgress: return "الصيانة جارية"
        case .qualityCheck: return "فحص الجودة"
        case .delivered: return "تم التسليم"
        }
    }

    var labelEn: String {
        switch self {
        case .bookingConfirmed: return "Booking confirmed"
        case .received: return "Device received"
        case .inspection: return "Inspection"
        case .diagnosis: return "Diagnosis"
        case .proposalSent: return "Proposal sent"
        case .awaitingApproval: return "Awaiting your approval"
        case .repairInProgress: return "Repair in progress"
        case .qualityCheck: return "Quality check"
        case .delivered: return "Delivered"
        }
    }
}

struct RepairTicket: Identifiable, Codable {
    var id: UUID
    var bookingId: UUID
    var deviceId: UUID
    var stage: RepairStage
    var proposal: RepairProposal?
    var chosenPartKind: PartKind?
    var inspectionNotes: String
    var createdAt: Date
    var deliveredAt: Date?

    init(
        id: UUID = UUID(),
        bookingId: UUID,
        deviceId: UUID,
        stage: RepairStage = .bookingConfirmed,
        proposal: RepairProposal? = nil,
        chosenPartKind: PartKind? = nil,
        inspectionNotes: String = "",
        createdAt: Date = Date(),
        deliveredAt: Date? = nil
    ) {
        self.id = id
        self.bookingId = bookingId
        self.deviceId = deviceId
        self.stage = stage
        self.proposal = proposal
        self.chosenPartKind = chosenPartKind
        self.inspectionNotes = inspectionNotes
        self.createdAt = createdAt
        self.deliveredAt = deliveredAt
    }
}

// MARK: - Notification

struct AppNotification: Identifiable, Codable {
    var id: UUID
    var title: String
    var body: String
    var date: Date
    var isRead: Bool

    init(
        id: UUID = UUID(),
        title: String = "",
        body: String = "",
        date: Date = Date(),
        isRead: Bool = false
    ) {
        self.id = id
        self.title = title
        self.body = body
        self.date = date
        self.isRead = isRead
    }

    init(title: String, body: String) {
        self.init(title: title, body: body, date: Date(), isRead: false)
    }
}

// MARK: - Self-check (customer self-test)

enum CheckResult: String, Codable, CaseIterable {
    case pass
    case fail
    case damaged
    case notWorking
    case notTested
    case notApplicable

    var labelAr: String {
        switch self {
        case .pass: return "سليم"
        case .fail: return "فشل"
        case .damaged: return "تالف"
        case .notWorking: return "لا يعمل"
        case .notTested: return "لم يتم الاختبار"
        case .notApplicable: return "لا ينطبق"
        }
    }

    var labelEn: String {
        switch self {
        case .pass: return "Passed"
        case .fail: return "Failed"
        case .damaged: return "Damaged"
        case .notWorking: return "Not working"
        case .notTested: return "Not tested"
        case .notApplicable: return "Not applicable"
        }
    }
}

struct SelfCheckItem: Identifiable, Codable {
    var id: UUID
    var titleAr: String
    var titleEn: String
    var category: String
    var result: CheckResult
    /// "auto" (tested by the device) or "guided" (tested by the customer with guidance).
    var method: String
    var note: String

    init(
        id: UUID = UUID(),
        titleAr: String = "",
        titleEn: String = "",
        category: String = "",
        result: CheckResult = .notTested,
        method: String = "guided",
        note: String = ""
    ) {
        self.id = id
        self.titleAr = titleAr
        self.titleEn = titleEn
        self.category = category
        self.result = result
        self.method = method
        self.note = note
    }

    init(titleAr: String, titleEn: String, category: String, method: String = "guided") {
        self.init(titleAr: titleAr, titleEn: titleEn, category: category, method: method)
    }
}
