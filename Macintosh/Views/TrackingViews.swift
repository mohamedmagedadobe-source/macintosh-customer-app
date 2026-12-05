import SwiftUI

// MARK: - Tracking (tickets list)

struct TrackingView: View {
    @EnvironmentObject var store: AppStore

    private var lang: AppLanguage { store.language }

    var body: some View {
        NavigationStack {
            List {
                if store.tickets.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "wrench.and.screwdriver")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(L.t("لا توجد تذاكر صيانة بعد", "No repair tickets yet", lang))
                            .font(.headline)
                        Text(L.t("عند حجز صيانة ستظهر تذكرتك هنا وتتابع مراحلها.", "When you book a repair, your ticket will appear here with its stages.", lang))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(store.tickets) { ticket in
                        NavigationLink {
                            TicketDetailView(ticket: ticket)
                        } label: {
                            TicketRow(ticket: ticket)
                        }
                    }
                }
            }
            .navigationTitle(L.t("تتبع الصيانة", "Repair Tracking", lang))
        }
    }
}

struct TicketRow: View {
    @EnvironmentObject var store: AppStore
    var ticket: RepairTicket

    private var lang: AppLanguage { store.language }

    private var deviceName: String {
        store.devices.first(where: { $0.id == ticket.deviceId })?.displayName
            ?? L.t("جهاز", "Device", lang)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(deviceName)
                    .font(.headline)
                Spacer()
                Text(L.t("رقم \(String(String(describing: ticket.id).prefix(8)).uppercased())", "#\(String(String(describing: ticket.id).prefix(8)).uppercased())", lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospaced()
            }
            let stage = ticket.stage
            Text(store.language == .arabic ? stage.labelAr : stage.labelEn)
                .font(.callout)
                .fontWeight(.medium)
                .foregroundStyle(AppStore.brandOrange)
            ProgressView(value: Double(stage.index + 1), total: 9)
                .tint(AppStore.brandOrange)
            Text(L.t("المرحلة \(stage.index + 1) من 9", "Stage \(stage.index + 1) of 9", lang))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.vertical, 4)
    }
}

// MARK: - 9-stage vertical timeline

struct StageTimelineView: View {
    var currentStage: RepairStage
    var lang: AppLanguage

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            ForEach(Array(RepairStage.allCases.enumerated()), id: \.offset) { pair in
                let index = pair.offset
                let stage = pair.element
                let isDone = index < currentStage.index
                let isCurrent = index == currentStage.index
                HStack(alignment: .top, spacing: 12) {
                    VStack(spacing: 0) {
                        ZStack {
                            Circle()
                                .fill(isCurrent
                                      ? AppStore.brandOrange
                                      : isDone ? Color.green : Color.secondary.opacity(0.25))
                                .frame(width: 28, height: 28)
                            if isDone {
                                Image(systemName: "checkmark")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(.white)
                            } else {
                                Text("\(index + 1)")
                                    .font(.caption)
                                    .fontWeight(.bold)
                                    .foregroundStyle(isCurrent ? .white : .secondary)
                            }
                        }
                        if index < RepairStage.allCases.count - 1 {
                            Rectangle()
                                .fill(isDone ? Color.green : Color.secondary.opacity(0.25))
                                .frame(width: 2, height: 28)
                        }
                    }
                    Text(lang == .arabic ? stage.labelAr : stage.labelEn)
                        .font(.callout)
                        .fontWeight(isCurrent ? .bold : .regular)
                        .foregroundStyle(isCurrent ? .primary : (isDone ? .primary : .secondary))
                        .padding(.top, 4)
                    Spacer()
                    if isCurrent {
                        Text(L.t("المرحلة الحالية", "Current stage", lang))
                            .font(.caption2)
                            .fontWeight(.bold)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(AppStore.brandOrange.opacity(0.12))
                            .foregroundStyle(AppStore.brandOrange)
                            .clipShape(Capsule())
                            .padding(.top, 4)
                    }
                }
            }
        }
    }
}

// MARK: - Ticket detail

struct TicketDetailView: View {
    @EnvironmentObject var store: AppStore
    var ticket: RepairTicket

    private var lang: AppLanguage { store.language }

    private var deviceName: String {
        store.devices.first(where: { $0.id == ticket.deviceId })?.displayName
            ?? L.t("جهاز", "Device", lang)
    }

    private var proposal: RepairProposal? { ticket.proposal }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 20) {
                VStack(alignment: .leading, spacing: 6) {
                    Text(deviceName)
                        .font(.title3)
                        .fontWeight(.bold)
                    Text(L.t("رقم التذكرة: \(String(String(describing: ticket.id).prefix(8)).uppercased())", "Ticket: \(String(String(describing: ticket.id).prefix(8)).uppercased())", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .monospaced()
                    Text(L.t("أُنشئت في \(ticket.createdAt.formatted(date: .abbreviated, time: .omitted))", "Created \(ticket.createdAt.formatted(date: .abbreviated, time: .omitted))", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }

                // Stage timeline
                VStack(alignment: .leading, spacing: 12) {
                    Text(L.t("مراحل الصيانة", "Repair stages", lang))
                        .font(.headline)
                    StageTimelineView(currentStage: ticket.stage, lang: lang)
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Inspection notes
                if !ticket.inspectionNotes.isEmpty {
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L.t("ملاحظات الفحص", "Inspection notes", lang))
                            .font(.headline)
                        Text(ticket.inspectionNotes)
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }
                    .padding()
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 16))
                }

                // Proposal card
                VStack(alignment: .leading, spacing: 12) {
                    Text(L.t("عرض الإصلاح", "Repair proposal", lang))
                        .font(.headline)
                    if let proposal {
                        proposalRow(
                            kind: proposal.partKind,
                            priceText: L.t("\(proposal.priceEGP) ج.م", "EGP \(proposal.priceEGP)", lang),
                            warrantyMonths: proposal.warrantyMonths
                        )
                        if !proposal.notes.isEmpty {
                            Text(proposal.notes)
                                .font(.callout)
                                .foregroundStyle(.secondary)
                        }
                    } else {
                        Text(L.t("لم يصل عرض الإصلاح بعد — سيظهر هنا فور إرساله من الفني.", "No repair proposal yet — it will appear here once the technician sends it.", lang))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    // Approve Genuine vs Copy — only once a proposal exists.
                    if proposal != nil {
                        Text(L.t("اختر نوع القطعة للموافقة", "Choose the part kind to approve", lang))
                            .font(.callout)
                            .fontWeight(.semibold)
                        HStack(spacing: 12) {
                            approveButton(kind: .genuine)
                            approveButton(kind: .copy)
                        }
                    }

                    if let chosen = ticket.chosenPartKind {
                        Label(
                            L.t("تم اختيار: \(store.language == .arabic ? chosen.labelAr : chosen.labelEn)", "Chosen: \(store.language == .arabic ? chosen.labelAr : chosen.labelEn)", lang),
                            systemImage: "checkmark.circle.fill"
                        )
                        .font(.callout)
                        .foregroundStyle(.green)
                    }
                }
                .padding()
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16))

                // Delivery / warranty activation note
                VStack(alignment: .leading, spacing: 8) {
                    Text(L.t("الاستلام والضمان", "Delivery & warranty", lang))
                        .font(.headline)
                    Text(L.t("يبدأ ضمان قطعة الغيار من تاريخ الاستلام الفعلي للجهاز بعد الإصلاح.", "The spare-part warranty starts on the actual date you receive the device after repair.", lang))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    if ticket.stage == .delivered, let deliveredAt = ticket.deliveredAt {
                        Label(
                            L.t("تم التسليم في \(deliveredAt.formatted(date: .abbreviated, time: .omitted))", "Delivered on \(deliveredAt.formatted(date: .abbreviated, time: .omitted))", lang),
                            systemImage: "checkmark.seal.fill"
                        )
                        .font(.callout)
                        .foregroundStyle(.green)
                    } else if ticket.stage == .qualityCheck {
                        Button {
                            store.markDelivered(ticketId: ticket.id)
                        } label: {
                            Text(L.t("تأكيد الاستلام", "Confirm Delivery", lang))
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
                .background(Color.secondary.opacity(0.08))
                .clipShape(RoundedRectangle(cornerRadius: 16))
            }
            .padding()
        }
        .navigationTitle(L.t("تفاصيل التذكرة", "Ticket Details", lang))
    }

    private func proposalRow(kind: PartKind, priceText: String, warrantyMonths: Int) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(store.language == .arabic ? kind.labelAr : kind.labelEn)
                .font(.callout)
                .fontWeight(.bold)
            HStack {
                Text(L.t("السعر", "Price", lang)).foregroundStyle(.secondary)
                Spacer()
                Text(priceText).fontWeight(.semibold)
            }
            HStack {
                Text(L.t("الضمان", "Warranty", lang)).foregroundStyle(.secondary)
                Spacer()
                Text(L.t("\(warrantyMonths) أشهر", "\(warrantyMonths) months", lang)).fontWeight(.semibold)
            }
        }
        .font(.callout)
        .padding()
        .background(Color.secondary.opacity(0.08))
        .clipShape(RoundedRectangle(cornerRadius: 12))
    }

    private func approveButton(kind: PartKind) -> some View {
        let isChosen = ticket.chosenPartKind == kind
        let priceText: String = {
            if let proposal, proposal.partKind == kind {
                return L.t("\(proposal.priceEGP) ج.م", "EGP \(proposal.priceEGP)", lang)
            }
            return L.t("السعر حسب العرض", "Price per proposal", lang)
        }()
        return Button {
            store.approveProposal(ticketId: ticket.id, partKind: kind)
        } label: {
            VStack(spacing: 4) {
                Text(store.language == .arabic ? kind.labelAr : kind.labelEn)
                    .fontWeight(.semibold)
                Text(priceText)
                    .font(.caption)
                Text(L.t("ضمان \(kind.months) أشهر", "\(kind.months)-month warranty", lang))
                    .font(.caption2)
            }
            .frame(maxWidth: .infinity)
            .padding()
            .background(isChosen ? Color.green.opacity(0.15) : AppStore.brandOrange)
            .foregroundStyle(isChosen ? .green : .white)
            .clipShape(RoundedRectangle(cornerRadius: 14))
        }
    }
}

// MARK: - Bookings

struct BookingsView: View {
    @EnvironmentObject var store: AppStore
    @State private var bookingToCancel: Booking? = nil

    private var lang: AppLanguage { store.language }

    private var statuses: [BookingStatus] { [.upcoming, .inProgress, .completed, .cancelled] }

    private func statusLabel(_ status: BookingStatus) -> String {
        switch status {
        case .upcoming: return L.t("القادمة", "Upcoming", lang)
        case .inProgress: return L.t("جارية", "In Progress", lang)
        case .completed: return L.t("مكتملة", "Completed", lang)
        case .cancelled: return L.t("ملغاة", "Cancelled", lang)
        }
    }

    var body: some View {
        NavigationStack {
            List {
                if store.bookings.isEmpty {
                    VStack(spacing: 12) {
                        Image(systemName: "calendar.badge.clock")
                            .font(.largeTitle)
                            .foregroundStyle(.secondary)
                        Text(L.t("لا توجد حجوزات بعد", "No bookings yet", lang))
                            .font(.headline)
                        Text(L.t("احجز صيانتك من الرئيسية وستظهر حجوزاتك هنا.", "Book a repair from Home and your bookings will appear here.", lang))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                            .multilineTextAlignment(.center)
                    }
                    .frame(maxWidth: .infinity)
                    .padding(.vertical, 24)
                    .listRowBackground(Color.clear)
                } else {
                    ForEach(statuses, id: \.self) { status in
                        let filtered = store.bookings.filter { $0.status == status }
                        if !filtered.isEmpty {
                            Section(statusLabel(status)) {
                                ForEach(filtered) { booking in
                                    BookingRow(booking: booking, onCancel: {
                                        bookingToCancel = booking
                                    })
                                }
                            }
                        }
                    }
                }
            }
            .navigationTitle(L.t("حجوزاتي", "My Bookings", lang))
            .alert(
                L.t("إلغاء الحجز؟", "Cancel this booking?", lang),
                isPresented: Binding(
                    get: { bookingToCancel != nil },
                    set: { if !$0 { bookingToCancel = nil } }
                )
            ) {
                Button(L.t("إلغاء الحجز", "Cancel Booking", lang), role: .destructive) {
                    if let booking = bookingToCancel,
                       let index = store.bookings.firstIndex(where: { $0.id == booking.id }) {
                        store.bookings[index].status = .cancelled
                    }
                    bookingToCancel = nil
                }
                Button(L.t("تراجع", "Keep Booking", lang), role: .cancel) {
                    bookingToCancel = nil
                }
            } message: {
                Text(L.t("سيتم إلغاء هذا الحجز. يمكنك حجز موعد جديد في أي وقت.", "This booking will be cancelled. You can book a new appointment anytime.", lang))
            }
        }
    }
}

struct BookingRow: View {
    @EnvironmentObject var store: AppStore
    var booking: Booking
    var onCancel: () -> Void

    private var lang: AppLanguage { store.language }

    private var deviceName: String {
        store.devices.first(where: { $0.id == booking.deviceId })?.displayName
            ?? L.t("جهاز", "Device", lang)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text(deviceName)
                    .font(.headline)
                Spacer()
                Text(L.t("رقم \(String(String(describing: booking.id).prefix(8)).uppercased())", "#\(String(String(describing: booking.id).prefix(8)).uppercased())", lang))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospaced()
            }
            Text("\(booking.service)")
                .font(.callout)
            HStack {
                Image(systemName: "calendar")
                Text(booking.date.formatted(date: .abbreviated, time: .omitted))
                Text("•")
                Text("\(booking.timeSlot)")
            }
            .font(.callout)
            .foregroundStyle(.secondary)
            if booking.feeAgreed {
                Label(L.t("تمت الموافقة على رسوم الفحص (\(AppStore.inspectionFeeEGP) ج.م)", "Inspection fee agreed (EGP \(AppStore.inspectionFeeEGP))", lang), systemImage: "checkmark.circle")
                    .font(.caption)
                    .foregroundStyle(.green)
            }
            if !booking.notes.isEmpty {
                Text(booking.notes)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            if booking.status == .upcoming {
                Button(L.t("إلغاء الحجز", "Cancel Booking", lang), role: .destructive) {
                    onCancel()
                }
                .font(.callout)
            }
        }
        .padding(.vertical, 4)
    }
}
