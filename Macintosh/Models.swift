import Foundation
import SwiftUI

// MARK: - Macintosh Intake App — shared models
// Arabic-first. No prices, phone numbers or warranty terms are hardcoded here —
// those are configurable in Settings.

enum DeviceFamily: String, CaseIterable, Identifiable, Codable {
    case iPhone = "iPhone"
    case iPad = "iPad"
    case mac = "Mac"
    var id: String { rawValue }
    var icon: String {
        switch self {
        case .iPhone: return "iphone"
        case .iPad: return "ipad"
        case .mac: return "laptopcomputer"
        }
    }
}

enum AppMode: String, CaseIterable, Identifiable, Codable {
    case employee = "employee"
    case customer = "customer"
    var id: String { rawValue }
}

struct DeviceModel: Identifiable, Hashable, Codable {
    let id: String
    let family: DeviceFamily
    let name: String        // e.g. "iPhone 15 Pro Max"
    let chip: String        // e.g. "A17 Pro" / "M4"
    let year: Int
    var displayName: String { "\(name) · \(chip)" }
}

enum IntakeStatus: String, Codable {
    case draft, inProgress, approved, sent
}

struct ChecklistItem: Identifiable, Codable {
    let id: UUID
    var title: String
    var titleEn: String
    var category: String
    var isPassed: Bool?      // nil = not tested yet
    var note: String
    var photoIDs: [UUID]
    var isAI: Bool
    init(title: String, titleEn: String, category: String, isAI: Bool = false) {
        self.id = UUID(); self.title = title; self.titleEn = titleEn
        self.category = category; self.isPassed = nil; self.note = ""
        self.photoIDs = []; self.isAI = isAI
    }
}

struct IntakePhoto: Identifiable, Codable {
    let id: UUID
    var angle: String        // front / back / side-top / screen-off ...
    var fileName: String     // stored in app documents / blob by the app layer
    var aiDescription: String?
    var employeeConfirmed: Bool
    var createdAt: Date
    init(angle: String, fileName: String) {
        self.id = UUID(); self.angle = angle; self.fileName = fileName
        self.aiDescription = nil; self.employeeConfirmed = false; self.createdAt = Date()
    }
}

struct DiagnosticsResult: Codable {
    var modelIdentifier: String = ""
    var serialNumber: String = ""
    var systemVersion: String = ""
    var batteryHealth: String = ""
    var batteryCycleCount: String = ""
    var batteryLevel: String = ""
    var storageTotal: String = ""
    var storageFree: String = ""
    var memoryRAM: String = ""
    var chip: String = ""
    var source: String = ""   // "macOS system_profiler" / "iOS public APIs" / "manual"
    var rawSummary: String = ""
    var collectedAt: Date = Date()

    /// Human-readable one-line-per-field summary (never a raw struct dump).
    /// Only fields that actually have a value are shown.
    var summaryText: String {
        var rows: [(String, String)] = [
            ("Model", modelIdentifier),
            ("Serial", serialNumber),
            ("System", systemVersion),
            ("Chip", chip),
            ("Memory", memoryRAM),
            ("Battery level", batteryLevel),
            ("Battery health", batteryHealth),
            ("Battery cycles", batteryCycleCount),
            ("Storage total", storageTotal),
            ("Storage free", storageFree),
        ]
        rows = rows.filter { !$0.1.trimmingCharacters(in: .whitespaces).isEmpty }
        if rows.isEmpty {
            return source.isEmpty
                ? "No diagnostics collected yet."
                : "Diagnostics source: \(source) — no fields available on this device."
        }
        var text = rows.map { "\($0.0): \($0.1)" }.joined(separator: "\n")
        if !source.isEmpty { text += "\nSource: \(source)" }
        return text
    }
}

struct Intake: Identifiable, Codable {
    let id: UUID
    var receiptNumber: String
    var createdAt: Date
    var mode: AppMode
    var customerName: String
    var customerWhatsApp: String   // stored as typed; normalized on send
    var family: DeviceFamily
    var model: DeviceModel?
    var serialNumber: String
    var modelNumber: String        // manual entry, e.g. A2894
    var reportedIssue: String
    var findMyOff: Bool
    var liquidIndicatorOK: Bool
    var liquidIndicatorNote: String
    var checklist: [ChecklistItem]
    var photos: [IntakePhoto]
    var diagnostics: DiagnosticsResult
    var diagnosticsSummary: String
    var signatureData: Data?      // PNG of the signature pad
    var status: IntakeStatus
    var reportLanguage: String     // "ar" or "en"

    init(mode: AppMode) {
        self.id = UUID()
        self.receiptNumber = Intake.nextReceiptNumber()
        self.createdAt = Date()
        self.mode = mode
        self.customerName = ""; self.customerWhatsApp = ""
        self.family = .iPhone; self.model = nil
        self.serialNumber = ""; self.modelNumber = ""; self.reportedIssue = ""
        self.findMyOff = false; self.liquidIndicatorOK = true; self.liquidIndicatorNote = ""
        self.checklist = []; self.photos = []
        self.diagnostics = DiagnosticsResult(); self.diagnosticsSummary = ""
        self.signatureData = nil; self.status = .draft; self.reportLanguage = "ar"
    }

    static func nextReceiptNumber() -> String {
        let year = Calendar(identifier: .gregorian).component(.year, from: Date())
        let n = UserDefaults.standard.integer(forKey: "macintosh.receipt.counter") + 1
        UserDefaults.standard.set(n, forKey: "macintosh.receipt.counter")
        return String(format: "MAC-%d-%04d", year, n)
    }

    var passedCount: Int { checklist.filter { $0.isPassed == true }.count }
    var failedCount: Int { checklist.filter { $0.isPassed == false }.count }
}

// MARK: - Localization helper (Arabic primary, English toggle)
enum AppLanguage: String, CaseIterable {
    case arabic = "ar"
    case english = "en"
}

struct L {
    static func t(_ ar: String, _ en: String, lang: AppLanguage) -> String {
        lang == .arabic ? ar : en
    }
    // Unlabelled overload — the customer views call L.t(ar, en, lang)
    // positionally; both forms compile to the same result.
    static func t(_ ar: String, _ en: String, _ lang: AppLanguage) -> String {
        lang == .arabic ? ar : en
    }
}
