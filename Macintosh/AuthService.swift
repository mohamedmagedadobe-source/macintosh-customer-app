import Foundation

// MARK: - Macintosh Customer App — simulated auth validators
// Small helpers only. AppStore is the single source of truth for auth logic;
// it calls these validators from signIn() and register().

enum AuthService {

    /// Valid email: exactly one "@", non-empty local part, and a "." in the domain
    /// (not at the start or end). No spaces.
    static func isValidEmail(_ s: String) -> Bool {
        let clean = s.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, !clean.contains(" ") else { return false }
        let parts = clean.split(separator: "@", omittingEmptySubsequences: false)
        guard parts.count == 2 else { return false }
        let local = parts[0]
        let domain = parts[1]
        guard !local.isEmpty, !domain.isEmpty else { return false }
        guard domain.contains("."),
              !domain.hasPrefix("."),
              !domain.hasSuffix(".") else { return false }
        return true
    }

    /// Canonical Egyptian mobile: 11 digits starting with "01".
    /// Accepts "010xxxxxxxx" (11 digits), "+2010xxxxxxxx" / "2010xxxxxxxx"
    /// (international form), and "10xxxxxxxx" (without the leading 0).
    /// Returns nil for anything else. The UI sends the number with the
    /// country code ("+20..."), so validation must accept that form —
    /// checking for exactly 11 digits here broke registration outright.
    static func normalizedEgyptianPhone(_ s: String) -> String? {
        let digits = s.filter { $0.isNumber }
        if digits.count == 11, digits.hasPrefix("01") { return digits }
        if digits.count == 12, digits.hasPrefix("20") { return "0" + digits.dropFirst(2) }
        if digits.count == 10, digits.hasPrefix("1") { return "0" + digits }
        return nil
    }

    /// Egyptian mobile: exactly 11 digits starting with "01" (e.g. 01xxxxxxxxx),
    /// or the same number in international form ("+2010..." / "2010...").
    static func isValidEgyptianPhone(_ s: String) -> Bool {
        normalizedEgyptianPhone(s) != nil
    }

    /// Password must be at least 6 characters.
    static func isValidPassword(_ s: String) -> Bool {
        s.count >= 6
    }
}
