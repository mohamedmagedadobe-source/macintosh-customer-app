import SwiftUI

// Brand orange shared by the customer views in this module.
extension Color {
    static let customerBrandOrange = AppStore.brandOrange
}

// RootView is the entry point owned by this file. The @main App struct
// (MacintoshApp.swift) is written by the parent and passes the AppStore
// in as an @EnvironmentObject.
struct RootView: View {
    @EnvironmentObject var store: AppStore
    @State private var showAssistant = false
    @State private var robotWaving = false

    var body: some View {
        Group {
            if !store.isAuthenticated {
                WelcomeView()
            } else {
                mainTabs
            }
        }
        .environment(\.locale, Locale(identifier: store.language == .arabic ? "ar" : "en"))
        .environment(\.layoutDirection, store.language == .arabic ? .rightToLeft : .leftToRight)
        .preferredColorScheme(store.theme == .dark ? .dark : .light)
    }

    private var mainTabs: some View {
        ZStack(alignment: .bottomTrailing) {
            TabView {
                HomeView()
                    .tabItem {
                        Label(L.t("الرئيسية", "Home", store.language), systemImage: "house")
                    }
                BookingsView()
                    .tabItem {
                        Label(L.t("حجوزاتي", "Bookings", store.language), systemImage: "calendar")
                    }
                DevicesView()
                    .tabItem {
                        Label(L.t("أجهزتي", "My Devices", store.language), systemImage: "iphone")
                    }
                ProfileView()
                    .tabItem {
                        Label(L.t("حسابي", "Profile", store.language), systemImage: "person")
                    }
            }
            .toolbarBackground(.ultraThinMaterial, for: .tabBar)

            // Floating robot assistant button — waves to invite a tap.
            Button {
                showAssistant = true
            } label: {
                Image("RobotAssistant")
                    .resizable()
                    .scaledToFit()
                    .frame(width: 56, height: 56)
                    .rotationEffect(.degrees(robotWaving ? -8 : 8))
                    .animation(.easeInOut(duration: 0.7).repeatForever(autoreverses: true), value: robotWaving)
                    .onAppear { robotWaving = true }
                    .background(Color.secondary.opacity(0.12))
                    .clipShape(Circle())
                    .shadow(radius: 4)
            }
            .padding(.trailing, 16)
            .padding(.bottom, 96)
            .accessibilityLabel(L.t("المساعد الذكي", "Smart Assistant", store.language))
        }
        .sheet(isPresented: $showAssistant) {
            AssistantView()
        }
    }
}
