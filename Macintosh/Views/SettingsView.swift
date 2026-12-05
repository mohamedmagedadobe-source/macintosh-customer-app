import SwiftUI

// MARK: - Settings
// Theme (default Light — Dark is opt-in), language, and the Gemini API key
// for the assistant. Reached from Profile → Settings. The key is stored in
// the Keychain on the device only (see ProfileKeychain in ProfileViews.swift
// and GeminiAssistant.swift) — it is never hardcoded and never leaves the
// device except to call Google's Gemini API.

struct SettingsView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var assistant = GeminiAssistant()

    @State private var apiKeyInput: String = ""
    @State private var apiKeySaved: Bool = false

    private var lang: AppLanguage { store.language }
    private let geminiKey = "gemini-api-key"

    var body: some View {
        List {
            // Appearance — default Light.
            Section(L.t("المظهر", "Appearance", lang)) {
                Picker(L.t("المظهر", "Appearance", lang), selection: Binding(
                    get: { store.theme == .dark ? "dark" : "light" },
                    set: { store.theme = $0 == "dark" ? .dark : .light }
                )) {
                    Text(L.t("فاتح", "Light", lang)).tag("light")
                    Text(L.t("داكن", "Dark", lang)).tag("dark")
                }
                .pickerStyle(.segmented)
                Picker(L.t("اللغة", "Language", lang), selection: $store.language) {
                    Text("العربية").tag(AppLanguage.arabic)
                    Text("English").tag(AppLanguage.english)
                }
                Text(L.t("الوضع الافتراضي فاتح — فعّل الداكن من هنا أو من المساعد الذكي.", "Default is Light — enable Dark here or from the smart assistant.", lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // Gemini API key
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack {
                        Text("Gemini")
                            .fontWeight(.semibold)
                        Spacer()
                        Text(assistant.isConfigured
                             ? L.t("متصل", "Configured", lang)
                             : L.t("غير متصل", "Not configured", lang))
                            .font(.caption)
                            .fontWeight(.medium)
                            .foregroundStyle(assistant.isConfigured ? .green : .secondary)
                    }
                    Text(L.t("النموذج: \(GeminiAssistant.modelName)", "Model: \(GeminiAssistant.modelName)", lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    SecureField(L.t("مفتاح Gemini API", "Gemini API key", lang), text: $apiKeyInput)
                        .textFieldStyle(.roundedBorder)
                    HStack {
                        Button(L.t("حفظ المفتاح", "Save Key", lang)) {
                            ProfileKeychain.save(apiKeyInput, forKey: geminiKey)
                            apiKeySaved = true
                            apiKeyInput = ""
                            assistant.refreshConfiguration()
                        }
                        .disabled(apiKeyInput.isEmpty)
                        if apiKeySaved || ProfileKeychain.exists(forKey: geminiKey) {
                            Button(L.t("حذف المفتاح", "Remove Key", lang), role: .destructive) {
                                ProfileKeychain.delete(forKey: geminiKey)
                                apiKeySaved = false
                                assistant.refreshConfiguration()
                            }
                        }
                    }
                    .font(.callout)
                    Text(L.t("المفتاح يُحفظ بأمان في Keychain على جهازك فقط، ولا يُرسل إلى أي خادم آخر.", "The key is stored securely in Keychain on your device only, and is not sent to any other server.", lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    if !assistant.isConfigured {
                        Text(L.t("بدون مفتاح، يعمل المساعد في وضع المحاكاة بردود محلية.", "Without a key, the assistant runs in simulated mode with local replies.", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                Text(L.t("المساعد الذكي", "Smart Assistant", lang))
            }
        }
        .navigationTitle(L.t("الإعدادات", "Settings", lang))
        .onAppear {
            apiKeySaved = ProfileKeychain.exists(forKey: geminiKey)
            assistant.refreshConfiguration()
        }
    }
}
