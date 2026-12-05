import SwiftUI
import PhotosUI
import Security
#if os(iOS)
import UIKit
#elseif os(macOS)
import AppKit
#endif

// MARK: - Tiny local Keychain helper (Gemini API key only)

enum ProfileKeychain {
    private static let service = "com.macintosh.app"

    static func save(_ value: String, forKey key: String) {
        let data = Data(value.utf8)
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
        var attributes = query
        attributes[kSecValueData as String] = data
        SecItemAdd(attributes as CFDictionary, nil)
    }

    static func exists(forKey key: String) -> Bool {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: service,
            kSecReturnData as String: false
        ]
        return SecItemCopyMatching(query as CFDictionary, nil) == errSecSuccess
    }

    static func delete(forKey key: String) {
        let query: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrAccount as String: key,
            kSecAttrService as String: service
        ]
        SecItemDelete(query as CFDictionary)
    }
}

// MARK: - Profile

struct ProfileView: View {
    @EnvironmentObject var store: AppStore

    @State private var photoData: Data? = nil
    @State private var showPhotoOptions = false
    @State private var showGallery = false
    @State private var showCamera = false
    @State private var showFullPhoto = false
    @State private var galleryItem: PhotosPickerItem? = nil
    @State private var cameraImageData: Data? = nil
    @State private var showLogoutConfirm = false
    @State private var newStaffUsername: String = ""
    @State private var newStaffPassword: String = ""
    @State private var newStaffMessage: String? = nil

    private var lang: AppLanguage { store.language }

    private var displayName: String {
        if let name = store.currentUser?.name, !name.isEmpty { return name }
        return L.t("ضيف", "Guest", lang)
    }

    var body: some View {
        NavigationStack {
            List {
                // Avatar + identity
                Section {
                    HStack(spacing: 16) {
                        avatarView
                        VStack(alignment: .leading, spacing: 4) {
                            Text(displayName)
                                .font(.headline)
                            if let email = store.currentUser?.email, !email.isEmpty {
                                Text(email)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            if let phone = store.currentUser?.phone, !phone.isEmpty {
                                Text(phone)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                            if store.isGuest {
                                Text(L.t("حساب ضيف", "Guest account", lang))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Button {
                        showPhotoOptions = true
                    } label: {
                        Label(L.t("تغيير الصورة الشخصية", "Change profile photo", lang), systemImage: "camera.fill")
                    }
                }

                // Settings — theme, language, Gemini API key.
                Section {
                    NavigationLink {
                        SettingsView()
                    } label: {
                        Label(L.t("الإعدادات", "Settings", lang), systemImage: "gearshape")
                    }
                }

                // Admin — staff account approvals (owner admin only: Mohamed Maged).
                // Pending approval is for STAFF accounts only — customers are
                // auto-approved and never appear here. Pending staff cannot
                // sign in until approved here; rejected staff never can.
                if store.isAdmin {
                    Section(L.t("الأدمن — موافقات حسابات الموظفين", "Admin — Staff Account Approvals", lang)) {
                        let pending = store.accounts.filter { $0.status == .pending && $0.role == .staff }
                        if pending.isEmpty {
                            Text(L.t("مفيش حسابات موظفين قيد الانتظار.", "No staff accounts waiting for approval.", lang))
                                .foregroundStyle(.secondary)
                        }
                        ForEach(pending) { account in
                            VStack(alignment: .leading, spacing: 6) {
                                Text(account.name).fontWeight(.semibold)
                                Text([account.email, account.phone].filter { !$0.isEmpty }.joined(separator: " · "))
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                                HStack {
                                    Button(L.t("موافقة", "Approve", lang)) { store.approveAccount(account.id) }
                                        .buttonStyle(.borderedProminent)
                                    Button(L.t("رفض", "Reject", lang), role: .destructive) { store.rejectAccount(account.id) }
                                        .buttonStyle(.bordered)
                                }
                                .font(.callout)
                            }
                        }
                        // Admin creates a staff account here (the login screen
                        // has no create-account entry). New staff stay Pending
                        // until approved above.
                        VStack(alignment: .leading, spacing: 8) {
                            Text(L.t("إنشاء حساب موظف", "Create staff account", lang))
                                .fontWeight(.semibold)
                            TextField(L.t("اسم المستخدم", "Username", lang), text: $newStaffUsername)
                                .textFieldStyle(.roundedBorder)
                                .textInputAutocapitalization(.never)
                            SecureField(L.t("كلمة المرور / PIN", "Password / PIN", lang), text: $newStaffPassword)
                                .textFieldStyle(.roundedBorder)
                            Button(L.t("إنشاء الحساب", "Create Account", lang)) {
                                switch store.registerStaff(username: newStaffUsername, password: newStaffPassword) {
                                case .created(let account):
                                    newStaffMessage = L.t("تم إنشاء حساب \(account.username) — بانتظار الموافقة.", "Account \(account.username) created — waiting for approval.", lang)
                                    newStaffUsername = ""
                                    newStaffPassword = ""
                                case .duplicate:
                                    newStaffMessage = L.t("اسم المستخدم ده مستخدم بالفعل.", "This username is already taken.", lang)
                                case .invalid:
                                    newStaffMessage = L.t("تحقق من البيانات وحاول مرة أخرى.", "Please check the details and try again.", lang)
                                }
                            }
                            .disabled(newStaffUsername.trimmingCharacters(in: .whitespaces).isEmpty || newStaffPassword.count < 6)
                            if let newStaffMessage {
                                Text(newStaffMessage)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        ForEach(store.accounts.filter { $0.status != .pending }) { account in
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(account.name).fontWeight(.medium)
                                    Text(lang == .arabic ? account.role.labelAr : account.role.labelEn)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                Text(account.status == .approved
                                     ? L.t("مقبول", "Approved", lang)
                                     : L.t("مرفوض", "Rejected", lang))
                                    .font(.caption)
                                    .fontWeight(.semibold)
                                    .foregroundStyle(account.status == .approved ? .green : .red)
                            }
                        }
                    }
                }

                // Notifications
                Section(L.t("الإشعارات", "Notifications", lang)) {
                    if store.notifications.isEmpty {
                        Text(L.t("لا توجد إشعارات بعد.", "No notifications yet.", lang))
                            .foregroundStyle(.secondary)
                    } else {
                        ForEach(store.notifications) { notification in
                            HStack(spacing: 12) {
                                Image(systemName: "bell.fill")
                                    .foregroundStyle(AppStore.brandOrange)
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(notification.title)
                                        .font(.callout)
                                        .fontWeight(.medium)
                                    Text(notification.body)
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                    Text(notification.date.formatted(date: .abbreviated, time: .shortened))
                                        .font(.caption2)
                                        .foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }

                // Reception website
                Section {
                    if let url = URL(string: "https://macintosh-eg.com") {
                        Link(destination: url) {
                            HStack {
                                Image(systemName: "globe")
                                Text(L.t("موقع الاستقبال: macintosh-eg.com", "Reception website: macintosh-eg.com", lang))
                                Spacer()
                                Image(systemName: "arrow.up.forward.app")
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }

                // Version + demo note
                Section {
                    HStack {
                        Text(L.t("الإصدار", "Version", lang))
                        Spacer()
                        Text("1.0")
                            .foregroundStyle(.secondary)
                    }
                    Text(L.t("نسخة تجريبية — بعض البيانات المعروضة بيانات تجريبية.", "Demo build — some data shown is demo data.", lang))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                // Log out
                Section {
                    Button(role: .destructive) {
                        showLogoutConfirm = true
                    } label: {
                        HStack {
                            Spacer()
                            Text(L.t("تسجيل الخروج", "Log Out", lang))
                                .fontWeight(.semibold)
                            Spacer()
                        }
                    }
                }
            }
            .navigationTitle(L.t("حسابي", "My Profile", lang))
            .confirmationDialog(
                L.t("الصورة الشخصية", "Profile photo", lang),
                isPresented: $showPhotoOptions,
                titleVisibility: .visible
            ) {
                if photoData != nil {
                    Button(L.t("عرض الصورة", "View Photo", lang)) { showFullPhoto = true }
                }
                Button(L.t("إضافة من المعرض", "Add from Gallery", lang)) { showGallery = true }
                #if os(iOS)
                Button(L.t("التقاط صورة", "Take Photo", lang)) { showCamera = true }
                #endif
                if photoData != nil {
                    Button(L.t("إزالة الصورة", "Remove Photo", lang), role: .destructive) {
                        photoData = nil
                        store.currentUser?.photoData = nil
                    }
                }
                Button(L.t("إلغاء", "Cancel", lang), role: .cancel) {}
            }
            .photosPicker(isPresented: $showGallery, selection: $galleryItem, matching: .images)
            .onChange(of: galleryItem) { _, newValue in
                Task {
                    if let data = try? await newValue?.loadTransferable(type: Data.self) {
                        photoData = data
                        store.currentUser?.photoData = data
                    }
                }
            }
            #if os(iOS)
            .sheet(isPresented: $showCamera) {
                CameraPicker(imageData: $cameraImageData)
            }
            .onChange(of: cameraImageData) { _, newValue in
                if let data = newValue {
                    photoData = data
                    store.currentUser?.photoData = data
                }
            }
            #endif
            .sheet(isPresented: $showFullPhoto) {
                NavigationStack {
                    ZStack {
                        Color.black.ignoresSafeArea()
                        fullPhotoView
                    }
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button(L.t("إغلاق", "Close", lang)) { showFullPhoto = false }
                        }
                    }
                }
            }
            .alert(
                L.t("تسجيل الخروج؟", "Log out?", lang),
                isPresented: $showLogoutConfirm
            ) {
                Button(L.t("تسجيل الخروج", "Log Out", lang), role: .destructive) {
                    store.signOut()
                }
                Button(L.t("إلغاء", "Cancel", lang), role: .cancel) {}
            } message: {
                Text(L.t("سيتم تسجيل خروجك من حسابك.", "You will be signed out of your account.", lang))
            }
            .onAppear {
                photoData = store.currentUser?.photoData
            }
        }
    }

    // MARK: - Avatar

    @ViewBuilder
    private var avatarView: some View {
        ZStack(alignment: .bottomTrailing) {
            if let data = photoData, let image = platformImage(from: data) {
                image
                    .resizable()
                    .scaledToFill()
                    .frame(width: 72, height: 72)
                    .clipShape(Circle())
            } else {
                ZStack {
                    Circle()
                        .fill(AppStore.brandOrange.opacity(0.15))
                        .frame(width: 72, height: 72)
                    Text(displayName.first.map { String($0) } ?? "M")
                        .font(.title)
                        .fontWeight(.bold)
                        .foregroundStyle(AppStore.brandOrange)
                }
            }
            Image(systemName: "camera.fill")
                .font(.caption2)
                .foregroundStyle(.white)
                .padding(6)
                .background(AppStore.brandOrange)
                .clipShape(Circle())
        }
    }

    @ViewBuilder
    private var fullPhotoView: some View {
        if let data = photoData, let image = platformImage(from: data) {
            image
                .resizable()
                .scaledToFit()
        } else {
            Text(L.t("لا توجد صورة", "No photo", lang))
                .foregroundStyle(.white)
        }
    }

    private func platformImage(from data: Data) -> Image? {
        #if os(iOS)
        guard let uiImage = UIImage(data: data) else { return nil }
        return Image(uiImage: uiImage)
        #elseif os(macOS)
        guard let nsImage = NSImage(data: data) else { return nil }
        return Image(nsImage: nsImage)
        #else
        return nil
        #endif
    }
}

// MARK: - Camera (iOS only)

#if os(iOS)
struct CameraPicker: UIViewControllerRepresentable {
    @Binding var imageData: Data?
    @Environment(\.dismiss) private var dismiss

    func makeUIViewController(context: Context) -> UIImagePickerController {
        let picker = UIImagePickerController()
        picker.sourceType = .camera
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ uiViewController: UIImagePickerController, context: Context) {}

    func makeCoordinator() -> Coordinator { Coordinator(self) }

    final class Coordinator: NSObject, UIImagePickerControllerDelegate, UINavigationControllerDelegate {
        let parent: CameraPicker
        init(_ parent: CameraPicker) { self.parent = parent }

        func imagePickerController(
            _ picker: UIImagePickerController,
            didFinishPickingMediaWithInfo info: [UIImagePickerController.InfoKey: Any]
        ) {
            if let image = info[.originalImage] as? UIImage {
                parent.imageData = image.jpegData(compressionQuality: 0.8)
            }
            parent.dismiss()
        }

        func imagePickerControllerDidCancel(_ picker: UIImagePickerController) {
            parent.dismiss()
        }
    }
}
#endif

// MARK: - Assistant chat

struct AssistantView: View {
    @EnvironmentObject var store: AppStore
    @StateObject private var assistant = GeminiAssistant()
    @Environment(\.dismiss) private var dismiss

    @State private var messages: [(id: UUID, role: String, text: String)] = []
    @State private var input: String = ""
    @State private var isSending: Bool = false
    @State private var robotWaving = false

    private var lang: AppLanguage { store.language }

    var body: some View {
        NavigationStack {
            VStack(spacing: 0) {
                // Robot header + status — the mascot waves while chatting.
                HStack(spacing: 12) {
                    Image("RobotAssistant")
                        .resizable()
                        .scaledToFit()
                        .frame(width: 48, height: 48)
                        .rotationEffect(.degrees(robotWaving ? -8 : 8))
                        .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: robotWaving)
                        .onAppear { robotWaving = true }
                    VStack(alignment: .leading, spacing: 2) {
                        Text(L.t("مساعد ماكنتوش", "Macintosh Assistant", lang))
                            .font(.headline)
                        Text(assistant.isConfigured
                             ? L.t("Gemini Flash (\(GeminiAssistant.modelName)) — متصل", "Gemini Flash (\(GeminiAssistant.modelName)) — connected", lang)
                             : L.t("محاكاة / Gemini Flash — غير متصل، يتم استخدام ردود محلية", "Simulated / Gemini Flash — not connected, using local replies", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button { dismiss() } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                            .font(.title3)
                    }
                }
                .padding()

                Divider()

                // Messages
                ScrollView {
                    VStack(alignment: .leading, spacing: 12) {
                        if messages.isEmpty {
                            Text(L.t("مرحبًا! اسألني عن الصيانة أو الحجز أو الضمان.", "Hi! Ask me about repairs, bookings, or warranty.", lang))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .padding()
                                .background(Color.secondary.opacity(0.08))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        ForEach(messages, id: \.id) { message in
                            HStack {
                                if message.role == "user" { Spacer() }
                                Text(message.text)
                                    .font(.callout)
                                    .padding(12)
                                    .background(message.role == "user"
                                                ? AppStore.brandOrange
                                                : Color.secondary.opacity(0.12))
                                    .foregroundStyle(message.role == "user" ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 14))
                                if message.role == "assistant" { Spacer() }
                            }
                        }
                        if isSending {
                            ProgressView()
                                .padding(.vertical, 4)
                        }
                    }
                    .padding()
                }

                Divider()

                // Input
                HStack(spacing: 10) {
                    TextField(L.t("اكتب رسالتك…", "Type your message…", lang), text: $input, axis: .vertical)
                        .textFieldStyle(.roundedBorder)
                        .lineLimit(1...4)
                    Button {
                        send()
                    } label: {
                        Image(systemName: "paperplane.fill")
                            .foregroundStyle(.white)
                            .padding(10)
                            .background(input.trimmingCharacters(in: .whitespaces).isEmpty
                                        ? Color.secondary.opacity(0.4)
                                        : AppStore.brandOrange)
                            .clipShape(Circle())
                    }
                    .disabled(input.trimmingCharacters(in: .whitespaces).isEmpty || isSending)
                }
                .padding()
            }
            .navigationTitle(L.t("المساعد", "Assistant", lang))
            .navigationBarTitleDisplayMode(.inline)
        }
    }

    /// Real customer context for the assistant: name, devices, repair stages,
    /// proposals, warranty and the EGP 50 inspection fee — so Gemini Flash (or
    /// the simulated fallback) answers from this customer's real data.
    private var assistantContext: String {
        var parts: [String] = []
        if let user = store.currentUser {
            parts.append("Customer: \(user.name) (\(user.email.isEmpty ? user.phone : user.email))")
        }
        for device in store.devices {
            let ticket = store.tickets.first { $0.deviceId == device.id }
            var line = "Device: \(device.nickname) — serial \(device.serialNumber.isEmpty ? "not entered" : device.serialNumber)"
            if let ticket {
                line += " — stage: \(ticket.stage.labelEn)"
                if let proposal = ticket.proposal {
                    line += " — proposal: \(proposal.partKind.labelEn) part, EGP \(proposal.priceEGP), \(proposal.warrantyMonths)-month warranty"
                }
            }
            if let warranty = device.warranty {
                line += " — warranty: \(warranty.partKind.labelEn), \(warranty.startsAt) to \(warranty.endsAt), active: \(warranty.currentlyActive)"
            }
            parts.append(line)
        }
        parts.append("Inspection fee: EGP 50 (InstaPay / Visa / Apple Pay / Vodafone Cash). Branch: 73 Zahraa Street, Dokki, Sun–Thu 10 AM–8 PM.")
        return parts.joined(separator: "\n")
    }

    private func send() {
        let text = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        messages.append((id: UUID(), role: "user", text: text))
        input = ""
        isSending = true
        let context = assistantContext
        Task {
            let rawReply = await assistant.reply(to: text, context: context)
            isSending = false
            handleReply(rawReply)
        }
    }

    private func handleReply(_ raw: String) {
        var reply = raw
        var confirmation: String? = nil
        if reply.contains("ACTION:THEME_DARK") {
            store.theme = .dark
            reply = reply.replacingOccurrences(of: "ACTION:THEME_DARK", with: "")
            confirmation = L.t("تم تفعيل الوضع الداكن.", "Dark mode enabled.", lang)
        } else if reply.contains("ACTION:THEME_LIGHT") {
            store.theme = .light
            reply = reply.replacingOccurrences(of: "ACTION:THEME_LIGHT", with: "")
            confirmation = L.t("تم تفعيل الوضع الفاتح.", "Light mode enabled.", lang)
        } else if reply.contains("ACTION:LANG_EN") {
            store.language = .english
            reply = reply.replacingOccurrences(of: "ACTION:LANG_EN", with: "")
            confirmation = "Language set to English."
        } else if reply.contains("ACTION:LANG_AR") {
            store.language = .arabic
            reply = reply.replacingOccurrences(of: "ACTION:LANG_AR", with: "")
            confirmation = "تم تغيير اللغة إلى العربية."
        }
        let clean = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        if !clean.isEmpty {
            messages.append((id: UUID(), role: "assistant", text: clean))
        }
        if let confirmation {
            messages.append((id: UUID(), role: "assistant", text: confirmation))
        }
    }
}
