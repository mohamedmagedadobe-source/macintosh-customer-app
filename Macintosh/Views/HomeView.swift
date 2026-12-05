import SwiftUI

struct HomeView: View {
    @EnvironmentObject var store: AppStore
    @State private var showBooking = false
    @State private var showDeviceCheck = false
    @State private var showNotifications = false

    private var lang: AppLanguage { store.language }

    private var greetingName: String {
        if let name = store.currentUser?.name, !name.isEmpty {
            return name
        }
        return L.t("ضيفنا العزيز", "Guest", lang)
    }

    // (Arabic label, English label, SF Symbol)
    private var services: [(String, String, String)] {
        [
            ("إصلاح الشاشة", "Screen Repair", "iphone"),
            ("تغيير البطارية", "Battery Replacement", "battery.100"),
            ("إصلاح اللوحة الأم", "Logic Board Repair", "cpu"),
            ("استعادة البيانات", "Data Recovery", "externaldrive"),
            ("صيانة Mac", "Mac Service", "laptopcomputer"),
            ("فحص شامل للجهاز", "Full Device Check", "checkmark.shield")
        ]
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    // Header: logo physically left, bell + avatar physically right.
                    HStack {
                        Group {
                            if store.theme == .dark {
                                Image("LogoDark")
                            } else {
                                Image("LogoLight")
                            }
                        }
                        .resizable()
                        .scaledToFit()
                        .frame(height: 36)
                        Spacer()
                        Button { showNotifications = true } label: {
                            ZStack(alignment: .topTrailing) {
                                Image(systemName: "bell")
                                    .font(.title3)
                                    .foregroundStyle(.primary)
                                    .padding(8)
                                    .background(Color.secondary.opacity(0.12))
                                    .clipShape(Circle())
                                if !store.notifications.isEmpty {
                                    Text("\(store.notifications.count)")
                                        .font(.caption2)
                                        .fontWeight(.bold)
                                        .foregroundStyle(.white)
                                        .padding(4)
                                        .background(Color.red)
                                        .clipShape(Circle())
                                        .offset(x: 4, y: -4)
                                }
                            }
                        }
                        avatarCircle
                    }
                    .environment(\.layoutDirection, .leftToRight)

                    // Greeting
                    VStack(alignment: .leading, spacing: 4) {
                        Text(L.t("أهلاً، \(greetingName)", "Hello, \(greetingName)", lang))
                            .font(.title2)
                            .fontWeight(.bold)
                        Text(L.t("كيف يمكننا مساعدتك اليوم؟", "How can we help you today?", lang))
                            .font(.callout)
                            .foregroundStyle(.secondary)
                    }

                    // Demo-data badge
                    if !store.devices.isEmpty || !store.bookings.isEmpty {
                        HStack(spacing: 6) {
                            Image(systemName: "info.circle")
                            Text(L.t("بيانات تجريبية", "Demo data", lang))
                        }
                        .font(.caption)
                        .fontWeight(.medium)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(AppStore.brandOrange.opacity(0.12))
                        .foregroundStyle(AppStore.brandOrange)
                        .clipShape(Capsule())
                    } else {
                        Button {
                            store.seedDemoData()
                        } label: {
                            Label(L.t("عرض بيانات تجريبية", "Load demo data", lang), systemImage: "tray.full")
                                .font(.callout)
                                .fontWeight(.medium)
                        }
                        .buttonStyle(.bordered)
                    }

                    // Branch card
                    VStack(alignment: .leading, spacing: 10) {
                        HStack {
                            Image(systemName: "mappin.and.ellipse")
                                .foregroundStyle(AppStore.brandOrange)
                            Text(L.t("فرعنا", "Our Branch", lang))
                                .font(.headline)
                        }
                        Text("\(AppStore.branchAddress)")
                            .font(.callout)
                        HStack {
                            Image(systemName: "clock")
                                .foregroundStyle(.secondary)
                            Text(store.language == .arabic ? AppStore.branchHoursAr : AppStore.branchHoursEn)
                                .font(.callout)
                        }
                        Label(L.t("مغلق يومي الجمعة والسبت", "Closed Friday & Saturday", lang), systemImage: "moon.zzz")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding()
                    .background(Color.secondary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 16))

                    // Services
                    Text(L.t("خدماتنا", "Our Services", lang))
                        .font(.headline)
                    LazyVGrid(columns: [GridItem(.flexible()), GridItem(.flexible())], spacing: 12) {
                        ForEach(services, id: \.0) { service in
                            VStack(spacing: 8) {
                                Image(systemName: service.2)
                                    .font(.title2)
                                    .foregroundStyle(AppStore.brandOrange)
                                Text(store.language == .arabic ? service.0 : service.1)
                                    .font(.callout)
                                    .fontWeight(.medium)
                                    .multilineTextAlignment(.center)
                            }
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(Color.secondary.opacity(0.08))
                            .clipShape(RoundedRectangle(cornerRadius: 16))
                        }
                    }

                    // Book a Repair
                    Button {
                        showBooking = true
                    } label: {
                        Label(L.t("احجز صيانة", "Book a Repair", lang), systemImage: "wrench.and.screwdriver")
                            .fontWeight(.semibold)
                            .frame(maxWidth: .infinity)
                            .padding()
                            .background(AppStore.brandOrange)
                            .foregroundStyle(.white)
                            .clipShape(RoundedRectangle(cornerRadius: 14))
                    }

                    // Device Check shortcut
                    Button {
                        showDeviceCheck = true
                    } label: {
                        HStack {
                            Image(systemName: "checkmark.shield")
                                .foregroundStyle(AppStore.brandOrange)
                            VStack(alignment: .leading, spacing: 2) {
                                Text(L.t("فحص الجهاز", "Device Check", lang))
                                    .fontWeight(.semibold)
                                    .foregroundStyle(.primary)
                                Text(L.t("افحص جهازك بنفسك قبل زيارة الفرع", "Check your device yourself before visiting the branch", lang))
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right")
                                .foregroundStyle(.secondary)
                        }
                        .padding()
                        .background(Color.secondary.opacity(0.08))
                        .clipShape(RoundedRectangle(cornerRadius: 16))
                    }
                }
                .padding()
            }
            .navigationDestination(isPresented: $showBooking) {
                BookingFlowView()
            }
            .navigationDestination(isPresented: $showDeviceCheck) {
                DeviceCheckView()
            }
            .sheet(isPresented: $showNotifications) {
                NotificationsSheetView()
            }
        }
    }

    private var avatarCircle: some View {
        let initial = greetingName.first.map { String($0) } ?? "M"
        return ZStack {
            Circle()
                .fill(AppStore.brandOrange.opacity(0.15))
                .frame(width: 40, height: 40)
            Text(initial)
                .font(.headline)
                .fontWeight(.bold)
                .foregroundStyle(AppStore.brandOrange)
        }
    }
}

// Small notifications sheet used from Home — shows each notification's
// real title, body and date.
struct NotificationsSheetView: View {
    @EnvironmentObject var store: AppStore
    @Environment(\.dismiss) private var dismiss

    private var lang: AppLanguage { store.language }

    var body: some View {
        NavigationStack {
            List {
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
            .navigationTitle(L.t("الإشعارات", "Notifications", lang))
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button(L.t("تم", "Done", lang)) { dismiss() }
                }
            }
        }
    }
}
