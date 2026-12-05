import Foundation

// MARK: - WhatsApp
// Prototype handoff: one-tap wa.me link. The employee taps "تمام" and the
// app opens WhatsApp with the report summary ready — the employee taps Send
// in WhatsApp. That is what Mohamed approved for the trial.
// FULL AUTO-SEND (later): WhatsApp Business Cloud API — see the marked
// function below. It needs Meta credentials (phone-number ID + access
// token + an approved message template). Do NOT hardcode any key or
// number here; they belong in Settings / the secure store, entered by
// the owner. No number is hardcoded in this project.

enum WhatsAppService {

    /// Normalize an Egyptian number to international format for wa.me.
    /// Accepts "010...", "+2010...", "2010...", "010 1234 5678".
    static func normalizeEgyptianNumber(_ raw: String) -> String? {
        let digits = raw.filter { $0.isNumber }
        if digits.hasPrefix("20") && digits.count == 12 { return digits }          // 2010...
        if digits.hasPrefix("01") && digits.count == 11 { return "2" + digits }     // 010... -> 2010...
        if digits.count == 10 { return "20" + digits }                              // 10... without leading 0
        return digits.isEmpty ? nil : digits
    }

    static func reportMessage(for intake: Intake, lang: AppLanguage) -> String {
        let model = intake.model?.name ?? (lang == .arabic ? "غير محدد" : "Not specified")
        if lang == .arabic {
            return """
            ماكنتوش — تم استلام جهازك
            رقم الاستلام: \(intake.receiptNumber)
            الجهاز: \(model)
            السيريال: \(intake.serialNumber.isEmpty ? "—" : intake.serialNumber)
            المشكلة: \(intake.reportedIssue.isEmpty ? "—" : intake.reportedIssue)
            نتيجة الفحص: \(intake.passedCount) ناجح / \(intake.failedCount) فيه مشكلة من \(intake.checklist.count) اختبار
            التقرير الكامل: \(reportLink(for: intake))
            """
        } else {
            return """
            Macintosh — your device has been received
            Receipt: \(intake.receiptNumber)
            Device: \(model)
            Serial: \(intake.serialNumber.isEmpty ? "—" : intake.serialNumber)
            Reported issue: \(intake.reportedIssue.isEmpty ? "—" : intake.reportedIssue)
            Inspection: \(intake.passedCount) passed / \(intake.failedCount) failed of \(intake.checklist.count) tests
            Full report: \(reportLink(for: intake))
            """
        }
    }

    /// The report link is the receipt reference. In the PWA prototype this
    /// was a web link; in the native app it is the receipt number + the
    /// PDF the employee shares. Replace with your hosted report URL when
    /// the backend exists — do not invent a domain here.
    static func reportLink(for intake: Intake) -> String {
        "Macintosh report \(intake.receiptNumber)"
    }

    static func waLink(for intake: Intake, lang: AppLanguage) -> URL? {
        guard let number = normalizeEgyptianNumber(intake.customerWhatsApp) else { return nil }
        let text = reportMessage(for: intake, lang: lang)
        guard let encoded = text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) else { return nil }
        return URL(string: "https://wa.me/\(number)?text=\(encoded)")
    }

    // MARK: - TODO (full auto-send, needs Meta credentials)
    // func sendViaCloudAPI(intake: Intake) async throws {
    //   // 1. Read WHATSAPP_PHONE_NUMBER_ID + WHATSAPP_ACCESS_TOKEN from
    //   //    secure storage (Settings screen — never hardcode, never commit).
    //   // 2. POST https://graph.facebook.com/v21.0/<phone-number-id>/messages
    //   //    with a Meta-approved template, e.g. "device_received" with
    //   //    parameters: receipt number + report link.
    //   // 3. Business-initiated messages MUST use an approved template.
    // }
}
