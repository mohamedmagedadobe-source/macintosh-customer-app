import Foundation

// MARK: - Dynamic checklist
// Rule-based first (always works offline, no API key). The AI service can
// add extra items on top — see AIService.swift. The employee always reviews
// and confirms every item before the report is sent.

enum ChecklistGenerator {
    static func generate(family: DeviceFamily, model: DeviceModel?, issue: String) -> [ChecklistItem] {
        var items: [ChecklistItem] = []
        let lower = issue.lowercased()

        // Fixed per-family tests — always included.
        switch family {
        case .iPhone, .iPad:
            items += [
                .init(title: "الشاشة والتاتش — كل المناطق تستجيب", titleEn: "Screen & touch — all areas respond", category: "screen"),
                .init(title: "الكاميرا الأمامية والخلفية", titleEn: "Front and rear cameras", category: "camera"),
                .init(title: "Face ID / Touch ID", titleEn: "Face ID / Touch ID", category: "biometrics"),
                .init(title: "السماعة والمايك", titleEn: "Earpiece, speaker and microphone", category: "audio"),
                .init(title: "الشحن — الكابل والمنفذ", titleEn: "Charging — cable and port", category: "charging"),
                .init(title: "الأزرار — الصوت والباور", titleEn: "Buttons — volume and power", category: "buttons"),
                .init(title: "الواي فاي والبلوتوث", titleEn: "Wi-Fi and Bluetooth", category: "connectivity"),
            ]
        case .mac:
            items += [
                .init(title: "الشاشة — بكسلات ميتة وتشوهات", titleEn: "Display — dead pixels and distortion", category: "screen"),
                .init(title: "الكيبورد — كل الأزرار", titleEn: "Keyboard — every key", category: "keyboard"),
                .init(title: "التراكباد — ضغط وتتبع", titleEn: "Trackpad — click and tracking", category: "trackpad"),
                .init(title: "الكاميرا والمايك", titleEn: "Camera and microphone", category: "camera"),
                .init(title: "السماعات", titleEn: "Speakers", category: "audio"),
                .init(title: "المنافذ — USB-C / Thunderbolt", titleEn: "Ports — USB-C / Thunderbolt", category: "ports"),
                .init(title: "الشحن — MagSafe / USB-C", titleEn: "Charging — MagSafe / USB-C", category: "charging"),
                .init(title: "البطارية — الشحن والصحة", titleEn: "Battery — charge and health", category: "battery"),
                .init(title: "الواي فاي والبلوتوث", titleEn: "Wi-Fi and Bluetooth", category: "connectivity"),
            ]
        }

        // Issue-tailored items (Arabic keyword match — simple, offline, explainable).
        func add(_ ar: String, _ en: String, _ cat: String, _ keywords: [String]) {
            if keywords.contains(where: { lower.contains($0) }) {
                items.append(.init(title: ar, titleEn: en, category: cat))
            }
        }
        add("اختبار التاتش في منطقة الشكوى", "Touch test around the reported area", "screen", ["تاتش", "touch", "شاشة", "screen", "تهنج", "لمس"])
        add("اختبار البطارية والاستهلاك", "Battery drain test", "battery", ["بطارية", "battery", "شحن", "charging", "بيفصل", "يفصل"])
        add("اختبار الكاميرا بالتفصيل", "Detailed camera test", "camera", ["كاميرا", "camera", "صورة"])
        add("اختبار الصوت والسماعات", "Detailed audio test", "audio", ["صوت", "sound", "سماعة", "speaker", "مايك"])
        add("اختبار الكيبورد بالتفصيل", "Detailed keyboard test", "keyboard", ["كيبورد", "keyboard", "زرار", "مفاتيح"])
        add("اختبار المنافذ والشحن", "Detailed port and charging test", "ports", ["منفذ", "port", "شحن", "usb"])
        add("اختبار الواي فاي والشبكة", "Detailed Wi-Fi test", "connectivity", ["واي فاي", "wifi", "شبكة", "انترنت"])
        add("فحص آثار سائل / رطوبة", "Liquid-damage inspection", "liquid", ["مية", "ماء", "سائل", "liquid", "وقع في"])
        add("اختبار Face ID بالتفصيل", "Detailed Face ID test", "biometrics", ["face id", "فيس"])
        return items
    }
}
