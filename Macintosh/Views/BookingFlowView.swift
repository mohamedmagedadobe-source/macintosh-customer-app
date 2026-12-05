import SwiftUI

struct BookingFlowView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var step: Int = 0 // 0 device, 1 service, 2 date & time, 3 fee, 4 review, 5 confirmation
    @State private var selectedDevice: CustomerDevice? = nil
    @State private var showAddDevice = false
    @State private var selectedService: String? = nil
    @State private var date: Date = Calendar.current.date(byAdding: .day, value: 1, to: Date()) ?? Date()
    @State private var timeSlot: String? = nil
    @State private var feeAgreed: Bool = false
    @State private var paymentMethod: String? = nil
    @State private var notes: String = ""
    @State private var createdBooking: Booking? = nil

    private var lang: AppLanguage { store.language }

    private var stepTitles: [String] {
        [
            L.t("الجهاز", "Device", lang),
            L.t("الخدمة", "Service", lang),
            L.t("التاريخ والوقت", "Date & Time", lang),
            L.t("رسوم الفحص", "Inspection Fee", lang),
            L.t("المراجعة", "Review", lang),
            L.t("التأكيد", "Confirmation", lang)
        ]
    }

    // (Arabic, English)
    private var services: [(String, String)] {
        [
            ("إصلاح الشاشة", "Screen Repair"),
            ("تغيير البطارية", "Battery Replacement"),
            ("إصلاح اللوحة الأم", "Logic Board Repair"),
            ("استعادة البيانات", "Data Recovery"),
            ("صيانة Mac", "Mac Service"),
            ("فحص شامل للجهاز", "Full Device Check"),
            ("أخرى", "Other")
        ]
    }

    private var isClosedSelectedDay: Bool { store.isBranchClosed(on: date) }
    private var slots: [String] { store.availableTimeSlots(on: date) }

    private var canContinue: Bool {
        switch step {
        case 0: return selectedDevice != nil
        case 1: return selectedService != nil
        case 2: return !isClosedSelectedDay && timeSlot != nil
        case 3: return feeAgreed && paymentMethod != nil
        case 4: return true
        default: return false
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            // Progress indicator
            VStack(spacing: 8) {
                HStack {
                    Text(L.t("الخطوة \(step + 1) من 6: \(stepTitles[step])", "Step \(step + 1) of 6: \(stepTitles[step])", lang))
                        .font(.callout)
                        .fontWeight(.semibold)
                    Spacer()
                    if step < 5 {
                        Button(L.t("إلغاء", "Cancel", lang)) { dismiss() }
                            .foregroundStyle(.secondary)
                    }
                }
                ProgressView(value: Double(step + 1), total: 6)
                    .tint(AppStore.brandOrange)
            }
            .padding()

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    switch step {
                    case 0: deviceStep
                    case 1: serviceStep
                    case 2: dateTimeStep
                    case 3: feeStep
                    case 4: reviewStep
                    default: confirmationStep
                    }
                }
                .padding()
            }

            // Bottom actions
            if step < 5 {
                HStack(spacing: 12) {
                    if step > 0 {
                        Button(L.t("رجوع", "Back", lang)) { step -= 1 }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.secondary.opacity(0.12))
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }
                    Button {
                        if step == 4 {
                            confirmBooking()
                        } else {
                            step += 1
                        }
                    } label: {
                        Text(step == 4
                             ? L.t("تأكيد الحجز", "Confirm Booking", lang)
                             : L.t("التالي", "Next", lang))
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                    }
                    .background(canContinue ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .disabled(!canContinue)
                }
                .padding()
            } else {
                Button(L.t("تم", "Done", lang)) { dismiss() }
                    .fontWeight(.semibold)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(AppStore.brandOrange)
                    .foregroundStyle(.white)
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                    .padding()
            }
        }
        .navigationTitle(L.t("احجز صيانة", "Book a Repair", lang))
        .sheet(isPresented: $showAddDevice) {
            NavigationStack { AddDeviceView() }
        }
    }

    // MARK: - Step 1: device

    private var deviceStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.t("اختر الجهاز", "Choose your device", lang))
                .font(.headline)
            if store.devices.isEmpty {
                Text(L.t("لا توجد أجهزة مسجلة بعد. أضف جهازك أولاً.", "No devices yet. Add your device first.", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(store.devices) { device in
                Button {
                    selectedDevice = device
                } label: {
                    HStack {
                        Image(systemName: device.family.icon)
                            .foregroundStyle(AppStore.brandOrange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.displayName)
                                .fontWeight(.medium)
                                .foregroundStyle(.primary)
                            if !device.nickname.isEmpty {
                                Text(device.nickname)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Text(device.serialNumber)
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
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
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            Button {
                showAddDevice = true
            } label: {
                Label(L.t("إضافة جهاز جديد", "Add a new device", lang), systemImage: "plus.circle")
                    .fontWeight(.medium)
                    .frame(maxWidth: .infinity)
                    .padding()
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
            }
        }
    }

    // MARK: - Step 2: service

    private var serviceStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.t("اختر الخدمة", "Choose a service", lang))
                .font(.headline)
            ForEach(services, id: \.1) { service in
                let label = store.language == .arabic ? service.0 : service.1
                Button {
                    selectedService = service.1
                } label: {
                    HStack {
                        Text(label)
                            .foregroundStyle(.primary)
                        Spacer()
                        if selectedService == service.1 {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(AppStore.brandOrange)
                        }
                    }
                    .padding()
                    .background(selectedService == service.1
                                ? AppStore.brandOrange.opacity(0.1)
                                : Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            TextField(L.t("ملاحظات (اختياري)", "Notes (optional)", lang), text: $notes, axis: .vertical)
                .textFieldStyle(.roundedBorder)
                .lineLimit(3...6)
        }
    }

    // MARK: - Step 3: date & time

    private var dateTimeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L.t("اختر التاريخ", "Choose a date", lang))
                .font(.headline)
            DatePicker(
                L.t("التاريخ", "Date", lang),
                selection: $date,
                in: Date()...(Calendar.current.date(byAdding: .day, value: 30, to: Date()) ?? Date()),
                displayedComponents: .date
            )
            .datePickerStyle(.graphical)
            .onChange(of: date) { _, _ in timeSlot = nil }

            if isClosedSelectedDay {
                HStack(spacing: 8) {
                    Image(systemName: "moon.zzz.fill")
                    Text(L.t("الفرع مغلق في هذا اليوم (الجمعة والسبت). اختر يومًا آخر.", "The branch is closed on this day (Friday & Saturday). Please choose another day.", lang))
                }
                .font(.callout)
                .foregroundStyle(.red)
                .padding()
                .background(Color.red.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 12))
            } else {
                Text(L.t("اختر الوقت", "Choose a time", lang))
                    .font(.headline)
                if slots.isEmpty {
                    Text(L.t("لا توجد مواعيد متاحة في هذا اليوم.", "No time slots available on this day.", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                } else {
                    LazyVGrid(columns: [GridItem(.adaptive(minimum: 90))], spacing: 10) {
                        ForEach(slots, id: \.self) { slot in
                            Button {
                                timeSlot = slot
                            } label: {
                                Text("\(slot)")
                                    .font(.callout)
                                    .fontWeight(.medium)
                                    .frame(maxWidth: .infinity)
                                    .padding(.vertical, 10)
                                    .background(timeSlot == slot
                                                ? AppStore.brandOrange
                                                : Color.secondary.opacity(0.12))
                                    .foregroundStyle(timeSlot == slot ? .white : .primary)
                                    .clipShape(RoundedRectangle(cornerRadius: 10))
                            }
                        }
                    }
                }
                Text(store.language == .arabic ? AppStore.branchHoursAr : AppStore.branchHoursEn)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
    }

    // MARK: - Step 4: inspection fee

    private var feeStep: some View {
        VStack(alignment: .leading, spacing: 16) {
            Text(L.t("رسوم الفحص", "Inspection Fee", lang))
                .font(.headline)
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(L.t("رسوم فحص الجهاز", "Device inspection fee", lang))
                    Spacer()
                    Text(L.t("\(AppStore.inspectionFeeEGP) ج.م", "EGP \(AppStore.inspectionFeeEGP)", lang))
                        .fontWeight(.bold)
                }
                Text(L.t("رسوم الفحص مدفوعة وتُخصم من تكلفة الإصلاح عند الموافقة على العرض. تُدفع في الفرع — لا يوجد دفع إلكتروني متصل حاليًا.", "The inspection fee is paid and deducted from the repair cost if you approve the proposal. Pay at the branch — no online payment is connected.", lang))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .padding()
            .background(Color.secondary.opacity(0.08))
            .clipShape(RoundedRectangle(cornerRadius: 14))

            Toggle(isOn: $feeAgreed) {
                Text(L.t("أوافق على رسوم الفحص (\(AppStore.inspectionFeeEGP) ج.م)", "I agree to the inspection fee (EGP \(AppStore.inspectionFeeEGP))", lang))
                    .fontWeight(.medium)
            }
            .toggleStyle(.checkbox)

            Text(L.t("طريقة الدفع (في الفرع)", "Payment method (at the branch)", lang))
                .font(.headline)
            ForEach(AppStore.paymentMethods, id: \.self) { method in
                Button {
                    paymentMethod = "\(method)"
                } label: {
                    HStack {
                        Text("\(method)")
                            .foregroundStyle(.primary)
                        Spacer()
                        if paymentMethod == "\(method)" {
                            Image(systemName: "checkmark.circle.fill")
                                .foregroundStyle(AppStore.brandOrange)
                        }
                    }
                    .padding()
                    .background(paymentMethod == "\(method)"
                                ? AppStore.brandOrange.opacity(0.1)
                                : Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 14))
                }
            }
            Text(L.t("الدفع في الفرع عند الاستلام — لا يوجد دفع إلكتروني متصل.", "Pay at the branch on drop-off — no online payment connected.", lang))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Step 5: review

    private var reviewStep: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L.t("مراجعة الحجز", "Review your booking", lang))
                .font(.headline)
            reviewRow(L.t("الجهاز", "Device", lang), value: selectedDevice?.displayName ?? "—")
            reviewRow(L.t("الرقم التسلسلي", "Serial number", lang), value: selectedDevice?.serialNumber ?? "—")
            reviewRow(L.t("الخدمة", "Service", lang), value: selectedService ?? "—")
            reviewRow(L.t("التاريخ", "Date", lang), value: date.formatted(date: .abbreviated, time: .omitted))
            reviewRow(L.t("الوقت", "Time", lang), value: timeSlot ?? "—")
            reviewRow(L.t("رسوم الفحص", "Inspection fee", lang), value: L.t("\(AppStore.inspectionFeeEGP) ج.م", "EGP \(AppStore.inspectionFeeEGP)", lang))
            reviewRow(L.t("طريقة الدفع", "Payment method", lang), value: paymentMethod ?? "—")
            if !notes.isEmpty {
                reviewRow(L.t("ملاحظات", "Notes", lang), value: notes)
            }
            Text(L.t("بالضغط على «تأكيد الحجز» سيتم إنشاء حجزك وإرسال طلب الفحص إلى الاستقبال.", "Tapping “Confirm Booking” creates your booking and sends the inspection request to reception.", lang))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func reviewRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium)
        }
        .padding()
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    // MARK: - Step 6: confirmation

    private var confirmationStep: some View {
        VStack(spacing: 16) {
            Image(systemName: "checkmark.circle.fill")
                .font(.system(size: 72))
                .foregroundStyle(.green)
            Text(L.t("تم تأكيد حجزك!", "Your booking is confirmed!", lang))
                .font(.title2)
                .fontWeight(.bold)
                .multilineTextAlignment(.center)
            if let booking = createdBooking {
                VStack(spacing: 8) {
                    Text(L.t("رقم الإيصال", "Receipt number", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Text(String(String(describing: booking.id).prefix(8)).uppercased())
                        .font(.title3)
                        .fontWeight(.bold)
                        .monospaced()
                    Divider()
                    reviewRow(L.t("الجهاز", "Device", lang), value: selectedDevice?.displayName ?? "—")
                    reviewRow(L.t("التاريخ", "Date", lang), value: booking.date.formatted(date: .abbreviated, time: .omitted))
                    reviewRow(L.t("الوقت", "Time", lang), value: "\(booking.timeSlot)")
                    reviewRow(L.t("رسوم الفحص", "Inspection fee", lang), value: L.t("\(AppStore.inspectionFeeEGP) ج.م", "EGP \(AppStore.inspectionFeeEGP)", lang))
                }
            }
            Text(L.t("سنراك في الفرع في الموعد المحدد. أحضر جهازك ورقم الإيصال.", "See you at the branch at your scheduled time. Bring your device and the receipt number.", lang))
                .font(.callout)
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
        }
    }

    // MARK: - Confirm

    private func confirmBooking() {
        guard let device = selectedDevice,
              let service = selectedService,
              let slot = timeSlot else { return }
        createdBooking = store.createBooking(
            device: device,
            service: service,
            date: date,
            timeSlot: slot,
            notes: notes
        )
        step = 5
    }
}
