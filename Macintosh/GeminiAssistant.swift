import Foundation
import Security

// MARK: - Macintosh Customer App — Gemini assistant
// Model chosen by Mohamed: Google Gemini Flash (gemini-2.5-flash).
// The API key is stored in the Keychain (service "com.macintosh.app",
// account "gemini-api-key") using this file's own small helper — it does NOT
// depend on AIService.swift (the parent replaces that file with a Gemini
// version, and this assistant must keep working either way).
// The assistant only uses facts given in `context`. It never invents prices
// or phone numbers. Water-resistant is NOT waterproof — never promise
// waterproofing after a repair.

final class GeminiAssistant: ObservableObject {

    static let modelName = "gemini-2.5-flash"

    private static let keychainService = "com.macintosh.app"
    private static let keychainAccount = "gemini-api-key"
    private static let apiURL = URL(string: "https://generativelanguage.googleapis.com/v1beta/models/gemini-2.5-flash:generateContent")!

    private static let systemPrompt = """
    You are the Macintosh customer-service assistant. Macintosh is an Apple \
    device repair and service centre in Egypt.
    Facts you may use (do not invent anything else):
    - Branch: 73 Zahraa Street, Dokki.
    - Hours: Sunday–Thursday, 10:00 AM–8:00 PM. Closed Friday and Saturday.
    - Inspection fee: EGP 50 (paid, not free). Payment methods: InstaPay, Visa, \
    Apple Pay, Vodafone Cash.
    - Warranty: genuine parts 12 months, copy parts 3 months. Warranty starts \
    only on delivery day.
    - iPhones and iPads are water-resistant, NOT waterproof. Never promise \
    waterproofing after a repair.
    Rules:
    - Only use the facts above and the facts given in the context below. Never \
    invent prices, phone numbers, addresses, or warranty terms.
    - If the user writes in Arabic, reply in Egyptian Arabic dialect. If the user \
    writes in English, reply in English.
    - Keep replies short, friendly, and practical.
    """

    @Published var isConfigured: Bool

    init() {
        // True when a Gemini API key already exists in the Keychain.
        self.isConfigured = Self.KeychainStore.read() != nil
    }

    // MARK: - Keychain (own helper — independent of AIService.swift)

    /// File-private Keychain helper for the Gemini API key only.
    private enum KeychainStore {
        static func read() -> String? {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: GeminiAssistant.keychainService,
                kSecAttrAccount as String: GeminiAssistant.keychainAccount,
                kSecReturnData as String: true,
                kSecMatchLimit as String: kSecMatchLimitOne
            ]
            var item: CFTypeRef?
            guard SecItemCopyMatching(query as CFDictionary, &item) == errSecSuccess,
                  let data = item as? Data,
                  let key = String(data: data, encoding: .utf8),
                  !key.isEmpty else { return nil }
            return key
        }

        @discardableResult
        static func save(_ key: String) -> Bool {
            guard let data = key.data(using: .utf8) else { return false }
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: GeminiAssistant.keychainService,
                kSecAttrAccount as String: GeminiAssistant.keychainAccount
            ]
            let attributes: [String: Any] = [kSecValueData as String: data]
            let status = SecItemUpdate(query as CFDictionary, attributes as CFDictionary)
            if status == errSecSuccess { return true }
            guard status == errSecItemNotFound else { return false }
            var addQuery = query
            addQuery[kSecValueData as String] = data
            return SecItemAdd(addQuery as CFDictionary, nil) == errSecSuccess
        }

        @discardableResult
        static func delete() -> Bool {
            let query: [String: Any] = [
                kSecClass as String: kSecClassGenericPassword,
                kSecAttrService as String: GeminiAssistant.keychainService,
                kSecAttrAccount as String: GeminiAssistant.keychainAccount
            ]
            let status = SecItemDelete(query as CFDictionary)
            return status == errSecSuccess || status == errSecItemNotFound
        }
    }

    // MARK: - API key management

    func readAPIKey() -> String? {
        KeychainStore.read()
    }

    @discardableResult
    func saveAPIKey(_ key: String) -> Bool {
        let trimmed = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return false }
        let ok = KeychainStore.save(trimmed)
        if ok { isConfigured = true }
        return ok
    }

    @discardableResult
    func deleteAPIKey() -> Bool {
        let ok = KeychainStore.delete()
        if ok { isConfigured = false }
        return ok
    }

    func refreshConfiguration() {
        isConfigured = readAPIKey() != nil
    }

    // MARK: - Chat

    /// Asks Gemini when a key is configured; falls back to `localReply` on any
    /// failure or when no key is stored. Never throws.
    func reply(to message: String, context: String) async -> String {
        guard let apiKey = readAPIKey(), !apiKey.isEmpty else {
            return localReply(to: message, context: context)
        }

        let prompt = """
        \(Self.systemPrompt)

        ---
        Context about this customer (use only these facts):
        \(context)
        ---

        Customer message:
        \(message)

        Reply:
        """

        var request = URLRequest(url: Self.apiURL)
        request.httpMethod = "POST"
        request.setValue(apiKey, forHTTPHeaderField: "x-goog-api-key")
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let body: [String: Any] = [
            "contents": [["parts": [["text": prompt]]]]
        ]
        guard let httpBody = try? JSONSerialization.data(withJSONObject: body) else {
            return localReply(to: message, context: context)
        }
        request.httpBody = httpBody

        do {
            let (data, response) = try await URLSession.shared.data(for: request)
            guard let httpResponse = response as? HTTPURLResponse,
                  (200...299).contains(httpResponse.statusCode),
                  let text = Self.parseGeminiText(from: data),
                  !text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return localReply(to: message, context: context)
            }
            return text
        } catch {
            return localReply(to: message, context: context)
        }
    }

    /// Extracts candidates[0].content.parts[0].text from a Gemini response.
    private static func parseGeminiText(from data: Data) -> String? {
        guard let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let candidates = json["candidates"] as? [[String: Any]],
              let first = candidates.first,
              let content = first["content"] as? [String: Any],
              let parts = content["parts"] as? [[String: Any]],
              let firstPart = parts.first,
              let text = firstPart["text"] as? String else { return nil }
        return text
    }

    // MARK: - Local fallback (no key / no network / API failure)

    /// Context-aware offline reply: when the customer asks about their own
    /// device, repair stage, or warranty, answer from the real context the
    /// app passes in (device, stage, report, warranty, EGP 50 fee) instead
    /// of a generic reply. Theme/language requests still return ACTION markers.
    func localReply(to message: String, context: String) -> String {
        let lower = message.lowercased()
        let isArabic = containsArabic(message)
        let asksAboutDevice = lower.contains("device") || lower.contains("repair") || lower.contains("status")
            || lower.contains("stage") || lower.contains("track") || lower.contains("where")
            || message.contains("جهاز") || message.contains("صيانة") || message.contains("حالة")
            || message.contains("فين") || message.contains("وصل") || message.contains("مرحلة")
        if asksAboutDevice && !context.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            if isArabic {
                return "حالة جهازك دلوقتي: \(context)"
            }
            return "Your device status now: \(context)"
        }
        return localReply(to: message)
    }

    /// Rule-based offline reply. Returns a plain answer, except for theme and
    /// language requests, which return an "ACTION:..." marker the chat UI
    /// interprets (switch theme/language, then shows a confirmation text).
    func localReply(to message: String) -> String {
        let lower = message.lowercased()
        let isArabic = containsArabic(message)

        // Theme / language actions first — the chat UI interprets these markers.
        if lower.contains("dark") || lower.contains("night")
            || message.contains("داكن") || message.contains("ليلي")
            || message.contains("الوضع الليلي") || message.contains("الوضع الداكن") {
            return "ACTION:THEME_DARK"
        }
        if lower.contains("light") || lower.contains("day mode")
            || message.contains("فاتح") || message.contains("نهاري")
            || message.contains("الوضع الفاتح") || message.contains("الوضع النهاري") {
            return "ACTION:THEME_LIGHT"
        }
        if lower.contains("english") || message.contains("انجليزي") || message.contains("إنجليزي")
            || message.contains("English") {
            return "ACTION:LANG_EN"
        }
        if lower.contains("arabic") || message.contains("عربي") || message.contains("العربية") {
            return "ACTION:LANG_AR"
        }

        // Booking.
        if lower.contains("book") || lower.contains("booking") || lower.contains("appointment")
            || message.contains("حجز") || message.contains("احجز") || message.contains("موعد") {
            if isArabic {
                return "تقدر تحجز من التطبيق: اختار جهازك والخدمة واليوم والوقت المناسب. الفرع شغال من الأحد للخميس من 10 صباحًا لـ 8 مساءً، والجمعة والسبت إجازة. رسوم الفحص 50 جنيه، والدفع بـ InstaPay أو Visa أو Apple Pay أو Vodafone Cash."
            }
            return "You can book from the app: pick your device, the service, the day and a time slot. The branch is open Sun–Thu, 10:00 AM–8:00 PM, and closed Fri–Sat. The inspection fee is EGP 50, payable by InstaPay, Visa, Apple Pay or Vodafone Cash."
        }

        // Warranty.
        if lower.contains("warranty") || lower.contains("guarantee")
            || message.contains("ضمان") {
            if isArabic {
                return "الضمان على حسب القطعة: القطعة الأصلية ضمانها 12 شهر، والقطعة التقليد ضمانها 3 شهور. الضمان بيبدأ من يوم الاستلام."
            }
            return "Warranty depends on the part: genuine parts carry a 12-month warranty, copy parts a 3-month warranty. The warranty starts on delivery day."
        }

        // Generic friendly answer.
        if isArabic {
            return "أهلًا بيك في ماكنتوش! أقدر أساعدك في الحجز، أو تتبّع حالة الصيانة، أو أي سؤال عن الفحص والضمان. الفرع في 73 شارع الزهراء، الدقي، وشغال من الأحد للخميس من 10 صباحًا لـ 8 مساءً."
        }
        return "Welcome to Macintosh! I can help you book a repair, track your repair status, or answer questions about inspection and warranty. Our branch is at 73 Zahraa Street, Dokki, open Sun–Thu, 10:00 AM–8:00 PM."
    }

    // MARK: - Helpers

    private func containsArabic(_ text: String) -> Bool {
        text.unicodeScalars.contains { scalar in
            (0x0600...0x06FF).contains(scalar.value)
                || (0x0750...0x077F).contains(scalar.value)
                || (0xFB50...0xFDFF).contains(scalar.value)
                || (0xFE70...0xFEFF).contains(scalar.value)
        }
    }
}
