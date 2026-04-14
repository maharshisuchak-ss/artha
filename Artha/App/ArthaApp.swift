// ============================================================
// ArthaApp.swift
// Artha — App
//
// PURPOSE:
//   Main entry point for the Artha iOS app.
//   Sets up the SwiftData ModelContainer with all @Model types.
//   Injects the container into the SwiftUI environment so every
//   view and ViewModel has access to the persistent store.
//
// SWIFTDATA CONTAINER DESIGN:
//   All @Model types are registered in a single ModelContainer.
//   This means all models live in one SQLite database file on-device.
//   Location: ~/Library/Application Support/<app-bundle>/default.store
//
// ON-DEVICE ONLY:
//   isStoredInMemoryOnly = false   → real persistent storage
//   cloudKitDatabase = .none       → no CloudKit sync, ever
//   Data stays on this iPhone.     → Google Drive backup is opt-in (Phase 5)
//
// FIRST LAUNCH:
//   The app checks if this is a first-ever launch (no accounts exist).
//   If so, it shows OnboardingView instead of the main dashboard.
//   Onboarding sets up the user's accounts and walks through Shortcuts setup.
//
// LAST UPDATED: April 2026
// ============================================================

import SwiftUI
import SwiftData

@main
struct ArthaApp: App {

    // ── SwiftData Container ────────────────────────────────────────────────
    // Single shared container for ALL Artha model types.
    // Built once at app launch; never recreated during the app session.

    let modelContainer: ModelContainer = {
        let schema = Schema([
            Transaction.self,
            Account.self,
            CreditCard.self,
            CCStatement.self,
            LoanAccount.self,
            Wallet.self,
            UserMerchantPreference.self,
            BenefitCard.self,
        ])

        let config = ModelConfiguration(
            schema: schema,
            isStoredInMemoryOnly: false,     // Persist to disk
            cloudKitDatabase: .none          // No sync — 100% on-device
        )

        do {
            return try ModelContainer(for: schema, configurations: [config])
        } catch {
            // A crashed ModelContainer means the app cannot function.
            // fatalError is correct here — this is a programming error, not user error.
            fatalError("Artha: Failed to create ModelContainer: \(error)")
        }
    }()

    // ── App Scene ─────────────────────────────────────────────────────────

    var body: some Scene {
        WindowGroup {
            AppRootView()
                .modelContainer(modelContainer)
        }
    }
}

// ── Root View — Onboarding vs. Main App ───────────────────────────────────
// Checks whether the user has completed first-time setup.
// Query runs immediately against SwiftData on first render.

struct AppRootView: View {

    @Query private var accounts: [Account]
    @State private var hasCompletedOnboarding = false

    var body: some View {
        Group {
            if accounts.isEmpty && !hasCompletedOnboarding {
                // First launch: guide user through setup
                OnboardingView(onComplete: {
                    hasCompletedOnboarding = true
                })
            } else {
                // Returning user: go straight to dashboard
                ContentView()
            }
        }
        .onAppear {
            // If accounts already exist, onboarding was done in a previous session
            hasCompletedOnboarding = !accounts.isEmpty
        }
    }
}

// ── ContentView — Tab Navigation ──────────────────────────────────────────
// Main tab bar shown after onboarding is complete.

struct ContentView: View {

    var body: some View {
        TabView {
            // Tab 1: Dashboard — net worth, recent activity, CC status
            Text("Dashboard")   // Placeholder → replaced by DashboardView in Phase 2
                .tabItem {
                    Label("Home", systemImage: "chart.bar.fill")
                }

            // Tab 2: Transactions — full chronological list
            Text("Transactions")  // Placeholder → TransactionListView in Phase 2
                .tabItem {
                    Label("Transactions", systemImage: "list.bullet.rectangle.fill")
                }

            // Tab 3: Credit Cards — CC management + billing cycles
            Text("Cards")         // Placeholder → CreditCardView in Phase 2
                .tabItem {
                    Label("Cards", systemImage: "creditcard.fill")
                }

            // Tab 4: Analytics — charts, categories, subscriptions
            Text("Analytics")     // Placeholder → AnalyticsView in Phase 3
                .tabItem {
                    Label("Analytics", systemImage: "chart.pie.fill")
                }

            // Tab 5: Settings — backup, preferences, SMS setup
            Text("Settings")      // Placeholder → SettingsView in Phase 5
                .tabItem {
                    Label("Settings", systemImage: "gear")
                }
        }
        .tint(Color("ArthaPrimary"))  // AppColors: deep indigo accent on tab bar
    }
}
