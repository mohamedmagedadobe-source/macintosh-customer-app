import Foundation
import CoreImage
import CoreImage.CIFilterBuiltins
import CoreText
import CoreGraphics

// MARK: - Report: QR + PDF (CoreImage + CoreGraphics, cross-platform)
// No prices / phone numbers / warranty terms are invented here — the
// Settings screen holds the configurable shop details (blank by default).

enum ReportGenerator {

    static func qrImage(for string: String, size: CGFloat = 240) -> CGImage? {
        let context = CIContext()
        let filter = CIFilter.qrCodeGenerator()
        filter.message = Data(string.utf8)
        filter.correctionLevel = "M"
        guard let output = filter.outputImage else { return nil }
        let scale = size / output.extent.width
        let scaled = output.transformed(by: CGAffineTransform(scaleX: scale, y: scale))
        return context.createCGImage(scaled, from: scaled.extent)
    }

    static func reportText(for intake: Intake, lang: AppLanguage) -> String {
        let model = intake.model?.name ?? "—"
        let date = Self.cairoDate(intake.createdAt)
        let checks = intake.checklist.map { item in
            let mark = item.isPassed == true ? "OK" : item.isPassed == false ? "FAIL" : "—"
            return "\(mark) \(lang == .arabic ? item.title : item.titleEn)\(item.note.isEmpty ? "" : " — \(item.note)")"
        }.joined(separator: "\n")
        if lang == .arabic {
            return """
            ماكنتوش — تقرير استلام جهاز
            رقم الاستلام: \(intake.receiptNumber)
            التاريخ: \(date)
            العميل: \(intake.customerName)
            الجهاز: \(model) (\(intake.family.rawValue))
            السيريال: \(intake.serialNumber.isEmpty ? "—" : intake.serialNumber)
            رقم الموديل: \(intake.modelNumber.isEmpty ? "—" : intake.modelNumber)
            المشكلة المبلّغ عنها: \(intake.reportedIssue.isEmpty ? "—" : intake.reportedIssue)
            Find My مغلق: \(intake.findMyOff ? "نعم" : "لا — يجب إغلاقه قبل الاستلام")
            مؤشر السوائل: \(intake.liquidIndicatorOK ? "سليم" : "فيه أثر سائل — \(intake.liquidIndicatorNote)")
            التشخيص: \(intake.diagnosticsSummary.isEmpty ? "—" : intake.diagnosticsSummary)
            نتائج الفحص (\(intake.passedCount) ناجح / \(intake.failedCount) فيه مشكلة):
            \(checks)
            الصور: \(intake.photos.count) صورة مرفقة
            """
        } else {
            return """
            Macintosh — Device Intake Report
            Receipt: \(intake.receiptNumber)
            Date: \(date)
            Customer: \(intake.customerName)
            Device: \(model) (\(intake.family.rawValue))
            Serial: \(intake.serialNumber.isEmpty ? "—" : intake.serialNumber)
            Model number: \(intake.modelNumber.isEmpty ? "—" : intake.modelNumber)
            Reported issue: \(intake.reportedIssue.isEmpty ? "—" : intake.reportedIssue)
            Find My off: \(intake.findMyOff ? "Yes" : "No — must be turned off before intake")
            Liquid indicator: \(intake.liquidIndicatorOK ? "OK" : "Liquid signs — \(intake.liquidIndicatorNote)")
            Diagnostics: \(intake.diagnosticsSummary.isEmpty ? "—" : intake.diagnosticsSummary)
            Test results (\(intake.passedCount) passed / \(intake.failedCount) failed):
            \(checks)
            Photos: \(intake.photos.count) attached
            """
        }
    }

    static func cairoDate(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "ar_EG")
        f.timeZone = TimeZone(identifier: "Africa/Cairo")
        f.dateStyle = .medium; f.timeStyle = .short
        return f.string(from: date)
    }

    /// Simple text PDF using a CoreGraphics PDF context (works on iOS + macOS).
    static func pdfData(for intake: Intake, lang: AppLanguage) -> Data {
        let text = reportText(for: intake, lang: lang)
        let page = CGRect(x: 0, y: 0, width: 595, height: 842) // A4
        let data = NSMutableData()
        guard let consumer = CGDataConsumer(data: data as CFMutableData),
              let ctx = CGContext(consumer: consumer, mediaBox: &page, nil) else { return Data() }
        ctx.beginPDFPage(nil)
        // White background
        ctx.setFillColor(CGColor(red: 1, green: 1, blue: 1, alpha: 1))
        ctx.fill(page)
        // Orange header bar (Macintosh black + orange)
        ctx.setFillColor(CGColor(red: 0.957, green: 0.478, blue: 0.125, alpha: 1))
        ctx.fill(CGRect(x: 0, y: page.height - 54, width: page.width, height: 54))
        let lines = text.components(separatedBy: "\n")
        var y = page.height - 90
        for line in lines {
            let font = CTFontCreateWithName("Helvetica" as CFString, 11, nil)
            let attrs: [CFString: Any] = [kCTFontAttributeName: font]
            let attr = CFAttributedStringCreate(nil, line as CFString, attrs as CFDictionary)
            let cfLine = CTLineCreateWithAttributedString(attr!)
            ctx.textPosition = CGPoint(x: 40, y: y)
            CTLineDraw(cfLine, ctx)
            y -= 18
            if y < 60 { ctx.endPDFPage(); ctx.beginPDFPage(nil); y = page.height - 60 }
        }
        // QR code in the corner
        if let qr = qrImage(for: intake.receiptNumber, size: 110) {
            ctx.draw(qr, in: CGRect(x: page.width - 150, y: 30, width: 110, height: 110))
        }
        ctx.endPDFPage()
        ctx.closePDF()
        return data as Data
    }
}
