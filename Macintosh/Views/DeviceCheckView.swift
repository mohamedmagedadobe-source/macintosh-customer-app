import SwiftUI

struct DeviceCheckView: View {
    @EnvironmentObject var store: AppStore

    @State private var started: Bool = false
    @State private var selectedDevice: CustomerDevice? = nil
    @State private var items: [SelfCheckItem] = []
    @State private var showSummary: Bool = false
    @State private var sentToReception: Bool = false

    private var lang: AppLanguage { store.language }

    // What the app can access, stated honestly.
    private var permissionRows: [(String, String, String)] {
        [
            ("camera", "الكاميرا", "Camera"),
            ("mic", "الميكروفون", "Microphone"),
            ("speaker.wave.3", "الصوت والسماعات", "Sound & speakers"),
            ("iphone.radiowaves.left.and.right", "الاهتزاز", "Vibration"),
            ("battery.100", "البطارية", "Battery"),
            ("internaldrive", "التخزين", "Storage"),
            ("info.circle", "معلومات الجهاز", "Device info")
        ]
    }

    private var testedCount: Int { items.filter { $0.result != .notTested }.count }

    private var summaryCounts: [(CheckResult, Int)] {
        let all: [CheckResult] = [.pass, .fail, .damaged, .notWorking, .notTested, .notApplicable]
        return all.map { result in
            (result, items.filter { $0.result == result }.count)
        }
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                if !started {
                    explainerView
                } else if showSummary {
                    summaryView
                } else {
                    checklistView
                }
            }
            .padding()
        }
        .navigationTitle(L.t("فحص الجهاز", "Device Check", lang))
    }

    // MARK: - Permissions explainer

    private var explainerView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L.t("قبل أن نبدأ", "Before we start", lang))
                .font(.title2)
                .fontWeight(.bold)
            Text(L.t("سنرشدك خلال فحص بسيط لجهازك. التطبيق يقرأ فقط ما تسمح به Apple — لا نصل إلى أي بيانات دون إذنك، ولا ندّعي اختبارًا تلقائيًا للقطع الداخلية.", "We will guide you through a simple check of your device. The app only reads what Apple allows — it accesses nothing without your permission, and it does not claim to automatically test internal hardware.", lang))
                .font(.callout)
                .foregroundStyle(.secondary)

            VStack(alignment: .leading, spacing: 12) {
                ForEach(permissionRows, id: \.0) { row in
                    HStack(spacing: 12) {
                        Image(systemName: row.0)
                            .foregroundStyle(AppStore.brandOrange)
                            .frame(width: 28)
                        Text(store.language == .arabic ? row.1 : row.2)
                            .font(.callout)
                    }
                }
            }
            .padding()
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 16))

            Text(L.t("بعض الفحوصات تتم تلقائيًا من معلومات النظام (مثل البطارية والتخزين)، وبعضها يحتاج منك تجربة يدوية موجَّهة (مثل اللمس والكاميرا والصوت).", "Some checks are read automatically from system info (like battery and storage); others need a guided manual try from you (like touch, camera, and sound).", lang))
                .font(.callout)
                .foregroundStyle(.secondary)

            if !store.devices.isEmpty {
                Text(L.t("اختر الجهاز (اختياري)", "Choose a device (optional)", lang))
                    .font(.headline)
                ForEach(store.devices) { device in
                    Button {
                        selectedDevice = device
                    } label: {
                        HStack {
                            Text(device.displayName)
                                .foregroundStyle(.primary)
                            Spacer()
                            if selectedDevice?.id == device.id {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(AppStore.brandOrange)
                            }
                        }
                        .padding()
                        .background(selectedDevice?.id == device.id
                                    ? AppStore.brandOrange.opacity(0.1)
                                    : Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                }
            }

            Button {
                buildChecklist()
                started = true
            } label: {
                Text(L.t("ابدأ الفحص", "Start the Check", lang))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .background(AppStore.brandOrange)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: - Checklist

    private var checklistView: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack {
                Text(L.t("فحص موجَّه خطوة بخطوة", "Guided step-by-step check", lang))
                    .font(.headline)
                Spacer()
                Text(L.t("\(testedCount) من \(items.count)", "\(testedCount) of \(items.count)", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ProgressView(value: Double(testedCount), total: Double(max(items.count, 1)))
                .tint(AppStore.brandOrange)

            if items.isEmpty {
                Text(L.t("تعذّر إنشاء قائمة الفحص. حاول مرة أخرى.", "Could not build the check list. Please try again.", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }

            ForEach(items.indices, id: \.self) { index in
                SelfCheckRow(item: $items[index], lang: lang)
            }

            Button {
                showSummary = true
            } label: {
                Text(L.t("عرض الملخص", "Show Summary", lang))
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .background(AppStore.brandOrange)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }

    // MARK: - Summary

    private var summaryView: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L.t("ملخص الفحص", "Check summary", lang))
                .font(.title2)
                .fontWeight(.bold)
            Text(L.t("\(testedCount) من \(items.count) عناصر تم فحصها", "\(testedCount) of \(items.count) items checked", lang))
                .font(.callout)
                .foregroundStyle(.secondary)

            ForEach(summaryCounts, id: \.0) { pair in
                HStack {
                    Text(lang == .arabic ? pair.0.labelAr : pair.0.labelEn)
                    Spacer()
                    Text("\(pair.1)")
                        .fontWeight(.semibold)
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            }

            Text(L.t("هذا فحص ذاتي إرشادي، وليس تشخيصًا تلقائيًا للقطع الداخلية. النتيجة النهائية يحددها فني الفرع.", "This is a guided self-check, not automatic hardware diagnostics. The final result is determined by the branch technician.", lang))
                .font(.callout)
                .foregroundStyle(.secondary)

            Button {
                store.selfCheckItems = items
                sentToReception = true
            } label: {
                Label(L.t("إرسال إلى الاستقبال", "Send to Reception", lang), systemImage: "paperplane")
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding()
            }
            .background(AppStore.brandOrange)
            .foregroundStyle(.white)
            .clipShape(RoundedRectangle(cornerRadius: 14))

            if sentToReception {
                Label(
                    L.t("تم حفظ نتائج الفحص وإرسالها إلى الاستقبال.", "Check results saved and sent to reception.", lang),
                    systemImage: "checkmark.circle.fill"
                )
                .font(.callout)
                .foregroundStyle(.green)
            }

            Button(L.t("إعادة الفحص", "Check Again", lang)) {
                items = items.map { item in
                    SelfCheckItem(
                        titleAr: item.titleAr,
                        titleEn: item.titleEn,
                        category: item.category,
                        result: .notTested,
                        method: item.method,
                        note: ""
                    )
                }
                showSummary = false
                sentToReception = false
            }
            .foregroundStyle(AppStore.brandOrange)
        }
    }

    // MARK: - Build checklist

    private func buildChecklist() {
        let family = selectedDevice?.family ?? .iPhone
        let model = selectedDevice?.model ?? ModelCatalog.all.first
        guard let model else {
            items = fallbackItems()
            return
        }
        let generated = ChecklistGenerator.generate(family: family, model: model, issue: "general")
        if generated.isEmpty {
            items = fallbackItems()
            return
        }
        items = generated.map { item in
            let categoryText = "\(item.category)".lowercased()
            let auto = categoryText.contains("info")
                || categoryText.contains("battery")
                || categoryText.contains("storage")
                || categoryText.contains("device")
            return SelfCheckItem(
                titleAr: item.title,
                titleEn: item.titleEn,
                category: item.category,
                result: .notTested,
                method: auto ? "auto read" : "guided/manual",
                note: ""
            )
        }
    }

    private func fallbackItems() -> [SelfCheckItem] {
        [
            SelfCheckItem(titleAr: "الشاشة واللمس", titleEn: "Screen & touch", category: "screen", result: .notTested, method: "guided/manual", note: ""),
            SelfCheckItem(titleAr: "الكاميرا الأمامية والخلفية", titleEn: "Front & rear cameras", category: "camera", result: .notTested, method: "guided/manual", note: ""),
            SelfCheckItem(titleAr: "السماعات والصوت", titleEn: "Speakers & sound", category: "sound", result: .notTested, method: "guided/manual", note: ""),
            SelfCheckItem(titleAr: "الميكروفون", titleEn: "Microphone", category: "sound", result: .notTested, method: "guided/manual", note: ""),
            SelfCheckItem(titleAr: "البطارية", titleEn: "Battery", category: "battery", result: .notTested, method: "auto read", note: ""),
            SelfCheckItem(titleAr: "الأزرار", titleEn: "Buttons", category: "hardware", result: .notTested, method: "guided/manual", note: ""),
            SelfCheckItem(titleAr: "الاهتزاز", titleEn: "Vibration", category: "hardware", result: .notTested, method: "guided/manual", note: ""),
            SelfCheckItem(titleAr: "التخزين", titleEn: "Storage", category: "storage", result: .notTested, method: "auto read", note: "")
        ]
    }
}

// MARK: - One self-check row

struct SelfCheckRow: View {
    @Binding var item: SelfCheckItem
    var lang: AppLanguage

    private var resultOptions: [CheckResult] {
        [.pass, .fail, .damaged, .notWorking, .notTested, .notApplicable]
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(lang == .arabic ? item.titleAr : item.titleEn)
                        .fontWeight(.medium)
                    Text("\(item.category)")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Text(item.method == "auto read"
                     ? L.t("قراءة تلقائية", "Auto read", lang)
                     : L.t("يدوي موجَّه", "Guided / manual", lang))
                    .font(.caption2)
                    .fontWeight(.medium)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(Capsule())
            }
            Menu {
                ForEach(resultOptions, id: \.self) { option in
                    Button {
                        item.result = option
                    } label: {
                        if item.result == option {
                            Label(lang == .arabic ? option.labelAr : option.labelEn,
                                  systemImage: "checkmark")
                        } else {
                            Text(lang == .arabic ? option.labelAr : option.labelEn)
                        }
                    }
                }
            } label: {
                HStack {
                    Text(lang == .arabic ? item.result.labelAr : item.result.labelEn)
                        .foregroundStyle(.primary)
                    Spacer()
                    Image(systemName: "chevron.up.chevron.down")
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(resultColor.opacity(0.12))
                .clipShape(RoundedRectangle(cornerRadius: 10))
            }
            TextField(L.t("ملاحظة (اختياري)", "Note (optional)", lang), text: $item.note)
                .textFieldStyle(.roundedBorder)
        }
        .padding()
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 16))
    }

    private var resultColor: Color {
        switch item.result {
        case .pass: return .green
        case .fail, .damaged, .notWorking: return .red
        case .notTested, .notApplicable: return .secondary
        }
    }
}
