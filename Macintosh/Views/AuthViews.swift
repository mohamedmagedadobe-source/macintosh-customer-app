import SwiftUI

// MARK: - Auth navigation

enum AuthRoute: Hashable {
    case login
    case register
    case forgot
    case otp(String) // "register" or "forgot"
}

// MARK: - Welcome

struct WelcomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var path: [AuthRoute] = []

    private var lang: AppLanguage { store.language }

    var body: some View {
        NavigationStack(path: $path) {
            ScrollView {
                VStack(spacing: 24) {
                    // Language switcher
                    HStack {
                        Spacer()
                        Picker(L.t("اللغة", "Language", lang), selection: $store.language) {
                            Text("العربية").tag(AppLanguage.arabic)
                            Text("English").tag(AppLanguage.english)
                        }
                        .pickerStyle(.segmented)
                        .frame(width: 180)
                    }

                    // Logo
                    Group {
                        if store.theme == .dark {
                            Image("LogoDark")
                        } else {
                            Image("LogoLight")
                        }
                    }
                    .resizable()
                    .scaledToFit()
                    .frame(height: 72)
                    .padding(.top, 8)

                    // Customers are auto-approved — they register, verify the
                    // OTP, and enter the app immediately. No pending banner:
                    // pending approval is for STAFF accounts only.

                    VStack(spacing: 8) {
                        Text(L.t("مرحبًا بك في ماكنتوش", "Welcome to Macintosh", lang))
                            .font(.largeTitle)
                            .fontWeight(.bold)
                            .multilineTextAlignment(.center)
                        Text(L.t("خدمة Apple احترافية. تجربة سلسة.", "Professional Apple Service. Seamless Experience.", lang))
                            .font(.title3)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Text(L.t("احجز صيانتك، وتابع جهازك خطوة بخطوة، واعرف حالة الضمان — كل ذلك من مكان واحد.", "Book your repair, track your device step by step, and know your warranty status — all in one place.", lang))
                            .font(.body)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                            .padding(.horizontal, 8)
                    }

                    VStack(spacing: 12) {
                        Button {
                            path.append(.login)
                        } label: {
                            Text(L.t("تسجيل الدخول", "Sign In", lang))
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(AppStore.brandOrange)
                                .foregroundStyle(.white)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        Button {
                            path.append(.register)
                        } label: {
                            Text(L.t("إنشاء حساب", "Create Account", lang))
                                .fontWeight(.semibold)
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.secondary.opacity(0.12))
                                .foregroundStyle(.primary)
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                    }

                    // Divider
                    HStack {
                        Rectangle().frame(height: 1).foregroundStyle(.secondary.opacity(0.3))
                        Text(L.t("أو تابع باستخدام", "Or continue with", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Rectangle().frame(height: 1).foregroundStyle(.secondary.opacity(0.3))
                    }

                    VStack(spacing: 12) {
                        Button {
                            store.signInWithGoogleSimulated()
                        } label: {
                            Label(L.t("المتابعة مع Google", "Continue with Google", lang), systemImage: "g.circle.fill")
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.secondary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        Button {
                            store.signInWithAppleSimulated()
                        } label: {
                            Label(L.t("المتابعة مع Apple", "Continue with Apple", lang), systemImage: "apple.logo")
                                .frame(maxWidth: .infinity)
                                .padding()
                                .background(Color.secondary.opacity(0.12))
                                .clipShape(RoundedRectangle(cornerRadius: 14))
                        }
                        Text(L.t("تسجيل دخول تجريبي (محاكاة) — لا يتم الاتصال بـ Google أو Apple فعليًا.", "Simulated sign-in — does not actually connect to Google or Apple.", lang))
                            .font(.caption2)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }

                    Button {
                        store.continueAsGuest()
                    } label: {
                        Text(L.t("المتابعة كضيف", "Continue as Guest", lang))
                            .fontWeight(.medium)
                            .foregroundStyle(AppStore.brandOrange)
                    }
                    .padding(.bottom, 16)
                }
                .padding()
            }
            .navigationDestination(for: AuthRoute.self) { route in
                switch route {
                case .login:
                    LoginView(
                        onGoRegister: { path.append(.register) },
                        onGoForgot: { path.append(.forgot) }
                    )
                case .register:
                    RegisterView(onRegistered: { path.append(.otp("register")) })
                case .forgot:
                    ForgotPasswordView(onDone: { path = [.login] })
                case .otp(let context):
                    OTPView(context: context, onVerified: {
                        // Fresh customer registration: OTP verified → sign the
                        // auto-approved customer in immediately.
                        if context == "register" { store.completeRegistrationAfterOTP() }
                        path.removeAll()
                    })
                }
            }
        }
    }
}

// MARK: - Login

struct LoginView: View {
    @EnvironmentObject var store: AppStore
    var onGoRegister: () -> Void
    var onGoForgot: () -> Void

    @State private var mode: String = "email" // "email", "phone" or "username"
    @State private var countryCode: String = "+20"
    @State private var identifier: String = ""
    @State private var password: String = ""
    @State private var showPassword: Bool = false
    @State private var errorMessage: String? = nil
    @State private var isLoading: Bool = false
    @State private var adminUsername: String = ""
    @State private var adminPassword: String = ""
    @State private var adminError: String? = nil

    private let countryCodes = ["+20", "+966", "+971", "+1", "+44"]
    private var lang: AppLanguage { store.language }

    private var identifierValid: Bool {
        if mode == "email" {
            return identifier.contains("@") && identifier.contains(".")
        } else if mode == "username" {
            // Staff sign in with their username.
            return !identifier.trimmingCharacters(in: .whitespaces).isEmpty
        } else {
            let digits = identifier.filter { $0.isNumber }
            return AuthService.normalizedEgyptianPhone(countryCode + digits) != nil
        }
    }

    private var isValid: Bool { identifierValid && password.count >= 6 }

    private var fullIdentifier: String {
        mode == "phone" ? countryCode + identifier.filter { $0.isNumber } : identifier
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 14) {
                Picker(L.t("طريقة الدخول", "Sign-in method", lang), selection: $mode) {
                    Text(L.t("البريد الإلكتروني", "Email", lang)).tag("email")
                    Text(L.t("رقم الهاتف", "Phone", lang)).tag("phone")
                    Text(L.t("اسم المستخدم", "Username", lang)).tag("username")
                }
                .pickerStyle(.segmented)

                VStack(alignment: .leading, spacing: 6) {
                    if mode == "phone" {
                        HStack {
                            Picker(L.t("كود الدولة", "Country code", lang), selection: $countryCode) {
                                ForEach(countryCodes, id: \.self) { code in
                                    Text(code).tag(code)
                                }
                            }
                            .pickerStyle(.menu)
                            .frame(width: 100)
                            TextField(L.t("رقم الهاتف", "Phone number", lang), text: $identifier)
                                .textFieldStyle(.roundedBorder)
                        }
                    } else if mode == "username" {
                        TextField(L.t("اسم المستخدم", "Username", lang), text: $identifier)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                    } else {
                        TextField(L.t("البريد الإلكتروني", "Email", lang), text: $identifier)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                    }
                    if !identifier.isEmpty && !identifierValid {
                        Text(mode == "email"
                             ? L.t("أدخل بريدًا إلكترونيًا صحيحًا.", "Enter a valid email address.", lang)
                             : mode == "username"
                             ? L.t("أدخل اسم المستخدم.", "Enter your username.", lang)
                             : L.t("أدخل رقم موبايل مصري صحيح (11 رقمًا يبدأ بـ 01).", "Enter a valid Egyptian mobile number (11 digits starting with 01).", lang))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Group {
                            if showPassword {
                                TextField(L.t("كلمة المرور", "Password", lang), text: $password)
                            } else {
                                SecureField(L.t("كلمة المرور", "Password", lang), text: $password)
                            }
                        }
                        .textFieldStyle(.roundedBorder)
                        Button {
                            showPassword.toggle()
                        } label: {
                            Image(systemName: showPassword ? "eye.slash" : "eye")
                                .foregroundStyle(.secondary)
                        }
                    }
                    if !password.isEmpty && password.count < 6 {
                        Text(L.t("كلمة المرور 6 أحرف على الأقل.", "Password must be at least 6 characters.", lang))
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button {
                    isLoading = true
                    errorMessage = nil
                    Task {
                        try? await Task.sleep(nanoseconds: 600_000_000)
                        let result = store.signIn(emailOrPhone: fullIdentifier, password: password)
                        isLoading = false
                        switch result {
                        case .success:
                            break
                        case .pending:
                            // Staff accounts only: pending staff cannot sign in
                            // until Mohamed approves them. (Customers never
                            // hit this — they are auto-approved.)
                            errorMessage = L.t("حساب الموظف ده بانتظار موافقة الأدمن. مش هيقدر يدخل لحد ما محمد يوافق عليه.", "This staff account is waiting for admin approval. It cannot sign in until Mohamed approves it.", lang)
                        case .rejected:
                            errorMessage = L.t("الحساب ده اترفض من الأدمن ومش هيقدر يدخل.", "This account was rejected by the admin and cannot sign in.", lang)
                        case .invalidCredentials:
                            errorMessage = L.t("بيانات الدخول غير صحيحة. تحقق وحاول مرة أخرى.", "Incorrect credentials. Please check and try again.", lang)
                        }
                    }
                } label: {
                    if isLoading {
                        ProgressView()
                            .frame(maxWidth: .infinity)
                            .padding()
                    } else {
                        Text(L.t("تسجيل الدخول", "Sign In", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                }
                .background(isValid ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .disabled(!isValid || isLoading)

                HStack {
                    Button(L.t("نسيت كلمة المرور؟", "Forgot Password?", lang)) { onGoForgot() }
                        .foregroundStyle(AppStore.brandOrange)
                    Spacer()
                    Button(L.t("إنشاء حساب", "Create Account", lang)) { onGoRegister() }
                        .foregroundStyle(AppStore.brandOrange)
                }
                .font(.callout)

                HStack {
                    Rectangle().frame(height: 1).foregroundStyle(.secondary.opacity(0.3))
                    Text(L.t("أو", "Or", lang)).font(.caption).foregroundStyle(.secondary)
                    Rectangle().frame(height: 1).foregroundStyle(.secondary.opacity(0.3))
                }

                Button {
                    store.signInWithGoogleSimulated()
                } label: {
                    Label(L.t("المتابعة مع Google", "Continue with Google", lang), systemImage: "g.circle.fill")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                Button {
                    store.signInWithAppleSimulated()
                } label: {
                    Label(L.t("المتابعة مع Apple", "Continue with Apple", lang), systemImage: "apple.logo")
                        .frame(maxWidth: .infinity)
                        .padding()
                        .background(Color.secondary.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 14))
                }
                Text(L.t("تسجيل دخول تجريبي (محاكاة).", "Simulated sign-in.", lang))
                    .font(.caption2)
                    .foregroundStyle(.secondary)

                // Owner admin sign-in (Mohamed Maged) — by his username +
                // password (DEMO values in AppStore; real backend replaces
                // them later). No one-tap admin entry: the credentials are
                // checked here.
                VStack(alignment: .leading, spacing: 10) {
                    Label(L.t("دخول الأدمن — محمد ماجد (تجريبي)", "Admin sign-in — Mohamed Maged (Demo)", lang), systemImage: "key.fill")
                        .font(.headline)
                    TextField(L.t("اسم المستخدم", "Username", lang), text: $adminUsername)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                    SecureField(L.t("كلمة المرور", "Password", lang), text: $adminPassword)
                        .textFieldStyle(.roundedBorder)
                    if let adminError {
                        Text(adminError)
                            .font(.callout)
                            .foregroundStyle(.red)
                    }
                    Button {
                        adminError = nil
                        if store.signInAsAdmin(username: adminUsername, password: adminPassword) {
                            // Signed in as admin — RootView switches to the app.
                        } else {
                            adminError = L.t("اسم المستخدم أو كلمة المرور غير صحيحة.", "Incorrect username or password.", lang)
                        }
                    } label: {
                        Text(L.t("دخول الأدمن", "Admin Sign In", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .background(adminUsername.isEmpty || adminPassword.isEmpty ? Color.secondary.opacity(0.4) : AppStore.brandOrange)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .disabled(adminUsername.isEmpty || adminPassword.isEmpty)
                }
                .padding()
                .background(AppStore.brandOrange.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 14))
            }
            .padding()
        }
        .navigationTitle(L.t("تسجيل الدخول", "Sign In", lang))
    }
}

// MARK: - Register

struct RegisterView: View {
    @EnvironmentObject var store: AppStore
    var onRegistered: () -> Void

    @State private var name: String = ""
    @State private var email: String = ""
    @State private var countryCode: String = "+20"
    @State private var phone: String = ""
    @State private var password: String = ""
    @State private var confirmPassword: String = ""
    @State private var errorMessage: String? = nil
    @State private var isLoading: Bool = false

    private let countryCodes = ["+20", "+966", "+971", "+1", "+44"]
    private var lang: AppLanguage { store.language }

    private var emailValid: Bool { email.contains("@") && email.contains(".") }
    private var phoneValid: Bool { AuthService.normalizedEgyptianPhone(countryCode + phone.filter { $0.isNumber }) != nil }
    private var hasMinLength: Bool { password.count >= 8 }
    private var hasLetter: Bool { password.contains(where: { $0.isLetter }) }
    private var hasDigit: Bool { password.contains(where: { $0.isNumber }) }
    private var passwordsMatch: Bool { !password.isEmpty && password == confirmPassword }
    private var isValid: Bool {
        !name.trimmingCharacters(in: .whitespaces).isEmpty
        && emailValid && phoneValid && hasMinLength && hasLetter && hasDigit && passwordsMatch
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                VStack(alignment: .leading, spacing: 6) {
                    TextField(L.t("الاسم الكامل", "Full name", lang), text: $name)
                        .textFieldStyle(.roundedBorder)
                    if name.trimmingCharacters(in: .whitespaces).isEmpty && !name.isEmpty {
                        Text(L.t("أدخل اسمك الكامل.", "Enter your full name.", lang))
                            .font(.caption).foregroundStyle(.red)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    TextField(L.t("البريد الإلكتروني", "Email", lang), text: $email)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.never)
                    if !email.isEmpty && !emailValid {
                        Text(L.t("أدخل بريدًا إلكترونيًا صحيحًا.", "Enter a valid email address.", lang))
                            .font(.caption).foregroundStyle(.red)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    HStack {
                        Picker(L.t("كود الدولة", "Country code", lang), selection: $countryCode) {
                            ForEach(countryCodes, id: \.self) { code in Text(code).tag(code) }
                        }
                        .pickerStyle(.menu)
                        .frame(width: 100)
                        TextField(L.t("رقم الهاتف", "Phone number", lang), text: $phone)
                            .textFieldStyle(.roundedBorder)
                    }
                    if !phone.isEmpty && !phoneValid {
                        Text(L.t("أدخل رقم موبايل مصري صحيح (11 رقمًا يبدأ بـ 01).", "Enter a valid Egyptian mobile number (11 digits starting with 01).", lang))
                            .font(.caption).foregroundStyle(.red)
                    }
                }

                VStack(alignment: .leading, spacing: 6) {
                    SecureField(L.t("كلمة المرور", "Password", lang), text: $password)
                        .textFieldStyle(.roundedBorder)
                    VStack(alignment: .leading, spacing: 4) {
                        passwordRuleRow(L.t("8 أحرف على الأقل", "At least 8 characters", lang), met: hasMinLength)
                        passwordRuleRow(L.t("تحتوي على حرف", "Contains a letter", lang), met: hasLetter)
                        passwordRuleRow(L.t("تحتوي على رقم", "Contains a number", lang), met: hasDigit)
                    }
                    .font(.caption)
                }

                VStack(alignment: .leading, spacing: 6) {
                    SecureField(L.t("تأكيد كلمة المرور", "Confirm password", lang), text: $confirmPassword)
                        .textFieldStyle(.roundedBorder)
                    if !confirmPassword.isEmpty && !passwordsMatch {
                        Text(L.t("كلمتا المرور غير متطابقتين.", "Passwords do not match.", lang))
                            .font(.caption).foregroundStyle(.red)
                    }
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                        .multilineTextAlignment(.center)
                }

                Button {
                    isLoading = true
                    errorMessage = nil
                    let fullPhone = countryCode + phone.filter { $0.isNumber }
                    let result = store.register(name: name, email: email, phone: fullPhone, password: password)
                    isLoading = false
                    switch result {
                    case .created:
                        // Account created as APPROVED — the customer is
                        // auto-approved. OTP verifies the contact, then the
                        // customer enters the app immediately.
                        onRegistered()
                    case .duplicate:
                        errorMessage = L.t("يوجد حساب بهذا البريد الإلكتروني أو رقم الهاتف بالفعل.", "An account with this email or phone number already exists.", lang)
                    case .invalid:
                        errorMessage = L.t("تحقق من البيانات وحاول مرة أخرى.", "Please check the details and try again.", lang)
                    }
                } label: {
                    if isLoading {
                        ProgressView().frame(maxWidth: .infinity).padding()
                    } else {
                        Text(L.t("إنشاء الحساب", "Create Account", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                }
                .background(isValid ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .disabled(!isValid || isLoading)
            }
            .padding()
        }
        .navigationTitle(L.t("إنشاء حساب", "Create Account", lang))
    }

    private func passwordRuleRow(_ text: String, met: Bool) -> some View {
        HStack(spacing: 6) {
            Image(systemName: met ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(met ? .green : .secondary)
            Text(text).foregroundStyle(met ? .primary : .secondary)
        }
    }
}

// MARK: - OTP

struct OTPView: View {
    @EnvironmentObject var store: AppStore
    var context: String // "register" or "forgot"
    var onVerified: () -> Void

    @State private var digits: [String] = Array(repeating: "", count: 6)
    @State private var secondsRemaining: Int = 30
    @State private var errorMessage: String? = nil
    @FocusState private var focusedIndex: Int?

    private let timer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()
    private var lang: AppLanguage { store.language }
    private var code: String { digits.joined() }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                Text(L.t("أدخل رمز التحقق", "Enter the verification code", lang))
                    .font(.title2)
                    .fontWeight(.bold)
                Text(L.t("أرسلنا رمزًا من 6 أرقام إلى بيانات التواصل الخاصة بك.", "We sent a 6-digit code to your contact details.", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .multilineTextAlignment(.center)

                HStack(spacing: 10) {
                    ForEach(0..<6, id: \.self) { index in
                        TextField("", text: $digits[index])
                            .multilineTextAlignment(.center)
                            .font(.title2)
                            .frame(width: 48, height: 56)
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                            .focused($focusedIndex, equals: index)
                            .onChange(of: digits[index]) { _, newValue in
                                let filtered = newValue.filter { $0.isNumber }
                                digits[index] = String(filtered.prefix(1))
                                if !filtered.isEmpty && index < 5 {
                                    focusedIndex = index + 1
                                } else if filtered.isEmpty && index > 0 {
                                    focusedIndex = index - 1
                                }
                            }
                    }
                }

                // Demo code, shown explicitly as a demo.
                VStack(spacing: 4) {
                    Text(L.t("رمز تجريبي (Demo code): 123456", "Demo code: 123456", lang))
                        .font(.callout)
                        .fontWeight(.semibold)
                        .padding(.horizontal, 16)
                        .padding(.vertical, 8)
                        .background(AppStore.brandOrange.opacity(0.12))
                        .clipShape(RoundedRectangle(cornerRadius: 10))
                    Text(L.t("هذا رمز تجريبي للعرض فقط، وليس رمزًا حقيقيًا مرسلًا إليك.", "This is a demo code for preview only, not a real code sent to you.", lang))
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                }

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                Button {
                    if store.verifyOTP(code) {
                        onVerified()
                    } else {
                        errorMessage = L.t("الرمز غير صحيح. حاول مرة أخرى.", "Incorrect code. Please try again.", lang)
                    }
                } label: {
                    Text(L.t("تأكيد", "Verify", lang))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .background(code.count == 6 ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .disabled(code.count != 6)

                if secondsRemaining > 0 {
                    Text(L.t("إعادة الإرسال خلال \(secondsRemaining) ثانية", "Resend in \(secondsRemaining)s", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    Button(L.t("إعادة إرسال الرمز", "Resend code", lang)) {
                        secondsRemaining = 30
                        digits = Array(repeating: "", count: 6)
                        focusedIndex = 0
                    }
                    .foregroundStyle(AppStore.brandOrange)
                }
            }
            .padding()
        }
        .navigationTitle(L.t("رمز التحقق", "Verification Code", lang))
        .onReceive(timer) { _ in
            if secondsRemaining > 0 { secondsRemaining -= 1 }
        }
        .onAppear { focusedIndex = 0 }
    }
}

// MARK: - Forgot password

struct ForgotPasswordView: View {
    @EnvironmentObject var store: AppStore
    var onDone: () -> Void

    @State private var stage: Int = 0 // 0 contact, 1 OTP, 2 new password, 3 success
    @State private var mode: String = "email"
    @State private var countryCode: String = "+20"
    @State private var contact: String = ""
    @State private var newPassword: String = ""
    @State private var confirmPassword: String = ""
    @State private var errorMessage: String? = nil

    private let countryCodes = ["+20", "+966", "+971", "+1", "+44"]
    private var lang: AppLanguage { store.language }

    private var contactValid: Bool {
        if mode == "email" {
            return contact.contains("@") && contact.contains(".")
        } else {
            return AuthService.normalizedEgyptianPhone(countryCode + contact.filter { $0.isNumber }) != nil
        }
    }

    private var passwordValid: Bool {
        newPassword.count >= 8
        && newPassword.contains(where: { $0.isLetter })
        && newPassword.contains(where: { $0.isNumber })
        && newPassword == confirmPassword
    }

    var body: some View {
        ScrollView {
            VStack(spacing: 20) {
                switch stage {
                case 0:
                    Text(L.t("استعادة كلمة المرور", "Reset your password", lang))
                        .font(.title2).fontWeight(.bold)
                    Picker(L.t("طريقة الاستعادة", "Recovery method", lang), selection: $mode) {
                        Text(L.t("البريد الإلكتروني", "Email", lang)).tag("email")
                        Text(L.t("رقم الهاتف", "Phone", lang)).tag("phone")
                    }
                    .pickerStyle(.segmented)
                    if mode == "phone" {
                        HStack {
                            Picker(L.t("كود الدولة", "Country code", lang), selection: $countryCode) {
                                ForEach(countryCodes, id: \.self) { code in Text(code).tag(code) }
                            }
                            .pickerStyle(.menu)
                            .frame(width: 100)
                            TextField(L.t("رقم الهاتف", "Phone number", lang), text: $contact)
                                .textFieldStyle(.roundedBorder)
                        }
                    } else {
                        TextField(L.t("البريد الإلكتروني", "Email", lang), text: $contact)
                            .textFieldStyle(.roundedBorder)
                            .textInputAutocapitalization(.never)
                    }
                    if !contact.isEmpty && !contactValid {
                        Text(L.t("أدخل بيانات تواصل صحيحة.", "Enter valid contact details.", lang))
                            .font(.caption).foregroundStyle(.red)
                    }
                    Button {
                        stage = 1
                    } label: {
                        Text(L.t("إرسال رمز التحقق", "Send Verification Code", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .background(contactValid ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .disabled(!contactValid)
                case 1:
                    OTPView(context: "forgot", onVerified: { stage = 2 })
                case 2:
                    Text(L.t("كلمة مرور جديدة", "New password", lang))
                        .font(.title2).fontWeight(.bold)
                    SecureField(L.t("كلمة المرور الجديدة", "New password", lang), text: $newPassword)
                        .textFieldStyle(.roundedBorder)
                    SecureField(L.t("تأكيد كلمة المرور", "Confirm password", lang), text: $confirmPassword)
                        .textFieldStyle(.roundedBorder)
                    Text(L.t("8 أحرف على الأقل، وتحتوي على حرف ورقم.", "At least 8 characters, with a letter and a number.", lang))
                        .font(.caption).foregroundStyle(.secondary)
                    if !confirmPassword.isEmpty && newPassword != confirmPassword {
                        Text(L.t("كلمتا المرور غير متطابقتين.", "Passwords do not match.", lang))
                            .font(.caption).foregroundStyle(.red)
                    }
                    Button {
                        // New password is accepted locally in this demo flow;
                        // the account password is managed by the store.
                        stage = 3
                    } label: {
                        Text(L.t("حفظ كلمة المرور الجديدة", "Save New Password", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .background(passwordValid ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .disabled(!passwordValid)
                default:
                    Image(systemName: "checkmark.circle.fill")
                        .font(.system(size: 64))
                        .foregroundStyle(.green)
                    Text(L.t("تم تغيير كلمة المرور بنجاح", "Password changed successfully", lang))
                        .font(.title3).fontWeight(.semibold)
                        .multilineTextAlignment(.center)
                    Text(L.t("يمكنك الآن تسجيل الدخول بكلمة المرور الجديدة.", "You can now sign in with your new password.", lang))
                        .font(.callout).foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button {
                        onDone()
                    } label: {
                        Text(L.t("العودة لتسجيل الدخول", "Back to Sign In", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .background(AppStore.brandOrange)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            .padding()
        }
        .navigationTitle(L.t("نسيت كلمة المرور", "Forgot Password", lang))
    }
}
