import SwiftUI

// MARK: - Devices list

struct DevicesView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAddDevice = false

    private var lang: AppLanguage { store.language }

    var body: some View {
        NavigationStack {
            List {
                if store.devices.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "iphone.slash")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(L.t("لا توجد أجهزة بعد", "No devices yet", lang))
                            .font(.headline)
                        Text(L.t("أضف جهاز Apple الخاص بك لمتابعة صيانته وضمانه.", "Add your Apple device to track its repairs and warranty.", lang))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                        Button {
                            showAddDevice = true
                        } label: {
                            Label(L.t("إضافة جهاز", "Add Device", lang), systemImage: "plus.circle")
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(AppStore.brandOrange)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(store.devices) { device in
                        NavigationLink {
                            DeviceDetailView(device: device)
                        } label: {
                            DevicePassportRow(device: device)
                        }
                    }
                }
            }
            .navigationTitle(L.t("أجهزتي", "My Devices", lang))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button {
                        showAddDevice = true
                    } label: {
                        Image(systemName: "plus")
                    }
                }
            }
            .sheet(isPresented: $showAddDevice) {
                NavigationStack { AddDeviceView() }
            }
        }
    }
}

// MARK: - Device Passport card (row)

struct DevicePassportRow: View {
    @EnvironmentObject var store: AppStore
    var device: CustomerDevice

    private var lang: AppLanguage { store.language }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Image(systemName: device.family.icon)
                    .font(.title2)
                    .foregroundStyle(AppStore.brandOrange)
                VStack(alignment: .leading, spacing: 2) {
                    Text(device.displayName)
                        .font(.headline)
                    if !device.nickname.isEmpty {
                        Text(device.nickname)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
                Spacer()
                warrantyBadge
            }
            Text(L.t("الرقم التسلسلي: \(device.serialNumber)", "Serial: \(device.serialNumber)", lang))
                .font(.caption)
                .foregroundStyle(.secondary)
            if let warranty = device.warranty {
                Text(warranty.isActive
                     ? L.t("الضمان سارٍ حتى \(warranty.endsAt.formatted(date: .abbreviated, time: .omitted))", "Warranty active until \(warranty.endsAt.formatted(date: .abbreviated, time: .omitted))", lang)
                     : L.t("الضمان منتهٍ", "Warranty expired", lang))
                    .font(.caption)
                    .foregroundStyle(warranty.isActive ? .green : .secondary)
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private var warrantyBadge: some View {
        if let warranty = device.warranty {
            Text(warranty.isActive
                 ? L.t("ضمان سارٍ", "Warranty Active", lang)
                 : L.t("الضمان منتهٍ", "Expired", lang))
                .font(.caption2)
                .fontWeight(.bold)
                .padding(.horizontal, 8)
                .padding(.vertical, 4)
                .background(warranty.isActive ? Color.green.opacity(0.15) : Color.secondary.opacity(0.15))
                .foregroundStyle(warranty.isActive ? .green : .secondary)
                .clipShape(Capsule())
        }
    }
}

// MARK: - Add device

struct AddDeviceView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    @State private var family: DeviceFamily = .iPhone
    @State private var selectedModel: DeviceModel? = nil
    @State private var otherSelected: Bool = false
    @State private var serial: String = ""
    @State private var nickname: String = ""
    @State private var errorMessage: String? = nil

    private var lang: AppLanguage { store.language }

    private var models: [DeviceModel] { ModelCatalog.models(for: family) }

    private var familyLabel: String {
        switch family {
        case .iPhone: return "iPhone"
        case .iPad: return "iPad"
        case .mac: return "Mac"
        }
    }

    private var canSave: Bool {
        (selectedModel != nil || otherSelected) && !serial.trimmingCharacters(in: .whitespaces).isEmpty
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("نوع الجهاز", "Device type", lang))
                        .font(.headline)
                    Picker(L.t("نوع الجهاز", "Device type", lang), selection: $family) {
                        Text("iPhone").tag(DeviceFamily.iPhone)
                        Text("iPad").tag(DeviceFamily.iPad)
                        Text("Mac").tag(DeviceFamily.mac)
                    }
                    .pickerStyle(.segmented)
                    .onChange(of: family) { _, _ in
                        selectedModel = nil
                        otherSelected = false
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("الموديل", "Model", lang))
                        .font(.headline)
                    ForEach(models) { model in
                        Button {
                            selectedModel = model
                            otherSelected = false
                        } label: {
                            HStack {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(model.displayName)
                                        .foregroundStyle(.primary)
                                    Text("\(model.chip) • \(model.year)")
                                        .font(.caption)
                                        .foregroundStyle(.secondary)
                                }
                                Spacer()
                                if selectedModel?.id == model.id {
                                    Image(systemName: "checkmark.circle.fill")
                                        .foregroundStyle(AppStore.brandOrange)
                                }
                            }
                            .padding()
                            .background(selectedModel?.id == model.id
                                        ? AppStore.brandOrange.opacity(0.1)
                                        : Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 12))
                        }
                    }
                    Button {
                        selectedModel = nil
                        otherSelected = true
                    } label: {
                        HStack {
                            Text(L.t("أخرى / الموديل غير موجود في القائمة", "Other / model not listed", lang))
                                .foregroundStyle(.primary)
                            Spacer()
                            if otherSelected {
                                Image(systemName: "checkmark.circle.fill")
                                    .foregroundStyle(AppStore.brandOrange)
                            }
                        }
                        .padding()
                        .background(otherSelected
                                    ? AppStore.brandOrange.opacity(0.1)
                                    : Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 12))
                    }
                    if otherSelected {
                        Text(L.t("سيتم تأكيد موديل جهازك مع الاستقبال عند زيارة الفرع.", "Your model will be confirmed with reception when you visit the branch.", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("الرقم التسلسلي", "Serial number", lang))
                        .font(.headline)
                    TextField(L.t("أدخل الرقم التسلسلي يدويًا", "Enter the serial number manually", lang), text: $serial)
                        .textFieldStyle(.roundedBorder)
                        .textInputAutocapitalization(.characters)
                    TextField(L.t("اسم للجهاز (اختياري)", "Nickname for the device (optional)", lang), text: $nickname)
                        .textFieldStyle(.roundedBorder)
                }

                VStack(alignment: .leading, spacing: 6) {
                    Label(L.t("الضمان", "Warranty", lang), systemImage: "shield.checkered")
                        .font(.headline)
                    Text(L.t("الضمان يُحدَّد من النظام حسب قطعة الغيار وتاريخ التركيب — لا نطلب منك تاريخ شراء.", "Warranty is set by the system based on the part and installation date — we do not ask for a purchase date.", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 14))

                if let errorMessage {
                    Text(errorMessage)
                        .font(.callout)
                        .foregroundStyle(.red)
                }

                Button {
                    // "Other" saves with no listed model — the model is
                    // confirmed with reception at the branch visit.
                    let trimmedSerial = serial.trimmingCharacters(in: .whitespaces)
                    guard !trimmedSerial.isEmpty else {
                        errorMessage = L.t("أدخل الرقم التسلسلي.", "Please enter the serial number.", lang)
                        return
                    }
                    _ = store.addDevice(family: family, model: selectedModel, serial: trimmedSerial)
                    dismiss()
                } label: {
                    Text(L.t("حفظ الجهاز", "Save Device", lang))
                        .fontWeight(.semibold)
                        .frame(maxWidth: .infinity)
                        .padding()
                }
                .background(canSave ? AppStore.brandOrange : Color.secondary.opacity(0.4))
                .foregroundStyle(.white)
                .clipShape(RoundedRectangle(cornerRadius: 14))
                .disabled(!canSave)
            }
            .padding()
        }
        .navigationTitle(L.t("إضافة جهاز", "Add Device", lang))
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(L.t("إلغاء", "Cancel", lang)) { dismiss() }
            }
        }
    }
}

// MARK: - Device detail

struct DeviceDetailView: View {
    @EnvironmentObject var store: AppStore
    var device: CustomerDevice

    private var lang: AppLanguage { store.language }

    private var linkedTicket: RepairTicket? {
        store.tickets.first(where: { $0.deviceId == device.id })
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                // Passport
                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Image(systemName: device.family.icon)
                            .font(.largeTitle)
                            .foregroundStyle(AppStore.brandOrange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(device.displayName)
                                .font(.title3)
                                .fontWeight(.bold)
                            if !device.modelDetailText.isEmpty {
                                Text(device.modelDetailText)
                                    .font(.callout)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                    Divider()
                    detailRow(L.t("الرقم التسلسلي", "Serial number", lang), value: device.serialNumber)
                    if !device.nickname.isEmpty {
                        detailRow(L.t("الاسم", "Nickname", lang), value: device.nickname)
                    }
                    detailRow(L.t("أُضيف في", "Added on", lang), value: device.addedAt.formatted(date: .abbreviated, time: .omitted))
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Diagnostics summary
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("ملخص التشخيص", "Diagnostics summary", lang))
                        .font(.headline)
                    Text(device.diagnostics.summaryText)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Warranty card
                if let warranty = device.warranty {
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: warranty.isActive ? "shield.checkered" : "shield.slash")
                                .foregroundStyle(warranty.isActive ? .green : .secondary)
                            Text(L.t("الضمان", "Warranty", lang))
                                .font(.headline)
                            Spacer()
                            Text(warranty.isActive
                                 ? L.t("سارٍ", "Active", lang)
                                 : L.t("منتهٍ", "Expired", lang))
                                .font(.callout)
                                .fontWeight(.bold)
                                .foregroundStyle(warranty.isActive ? .green : .secondary)
                        }
                        detailRow(L.t("نوع القطعة", "Part kind", lang),
                                  value: store.language == .arabic ? warranty.partKind.labelAr : warranty.partKind.labelEn)
                        detailRow(L.t("من", "From", lang), value: warranty.startsAt.formatted(date: .abbreviated, time: .omitted))
                        detailRow(L.t("إلى", "Until", lang), value: warranty.endsAt.formatted(date: .abbreviated, time: .omitted))
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L.t("لا يوجد ضمان مسجل لهذا الجهاز بعد.", "No warranty recorded for this device yet.", lang))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                        Text(L.t("يبدأ الضمان عند تركيب قطعة غيار في الفرع.", "Warranty starts when a spare part is installed at the branch.", lang))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                // Linked ticket
                if let ticket = linkedTicket {
                    VStack(alignment: .leading, spacing: 8) {
                        Text(L.t("تذكرة الصيانة المرتبطة", "Linked repair ticket", lang))
                            .font(.headline)
                        let stage = ticket.stage
                        Text(store.language == .arabic ? stage.labelAr : stage.labelEn)
                            .fontWeight(.medium)
                            .foregroundStyle(AppStore.brandOrange)
                        if !ticket.inspectionNotes.isEmpty {
                            Text(L.t("ملاحظات الفحص", "Inspection notes", lang))
                                .font(.callout)
                                .fontWeight(.semibold)
                            Text(ticket.inspectionNotes)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                        NavigationLink {
                            TicketDetailView(ticket: ticket)
                        } label: {
                            Text(L.t("عرض التذكرة", "View Ticket", lang))
                                .fontWeight(.medium)
                                .foregroundStyle(AppStore.brandOrange)
                        }
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }
            }
            .padding()
        }
        .navigationTitle(device.displayName)
    }

    private func detailRow(_ label: String, value: String) -> some View {
        HStack {
            Text(label).foregroundStyle(.secondary)
            Spacer()
            Text(value).fontWeight(.medium)
        }
        .font(.callout)
    }
}
