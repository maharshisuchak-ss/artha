// ============================================================
// OnboardingView.swift
// Artha — Views / Onboarding
//
// PURPOSE:
//   The welcome and setup flow shown to the user on first launch.
//   Also accessible from Settings → "Setup Guide" at any time.
//
// DESIGN PHILOSOPHY:
//   • Each step is self-contained and friendly — not technical
//   • Visual progress indicator so user always knows where they are
//   • The Shortcuts setup step is the most important — it includes
//     a clear visual guide showing exactly what to tap in iOS
//   • No step is mandatory to skip — user can revisit from Settings
//
// STEPS:
//   1. Welcome  — what Artha does, privacy promise
//   2. Privacy  — on-device only, no server, data is yours
//   3. Accounts — banks and cards you use
//   4. Shortcuts — one-time SMS automation guide (most critical)
//   5. Test SMS — paste one SMS to verify parser works
//   6. Ready    — celebration, go to dashboard
//
// LAST UPDATED: April 2026
// ============================================================

import SwiftUI

// ── Onboarding Step Model ──────────────────────────────────────────────────

enum OnboardingStep: Int, CaseIterable {
    case welcome       = 0
    case privacy       = 1
    case accounts      = 2
    case shortcuts     = 3
    case testSMS       = 4
    case ready         = 5

    var title: String {
        switch self {
        case .welcome:   return "Meet Artha\nअर्थ"
        case .privacy:   return "Your data,\nyour device only"
        case .accounts:  return "Your banks\n& cards"
        case .shortcuts: return "Auto-read\nyour SMS"
        case .testSMS:   return "Let's test it"
        case .ready:     return "You're all set! 🎉"
        }
    }

    var subtitle: String {
        switch self {
        case .welcome:
            return "Track every rupee you spend — automatically, intelligently, and privately."
        case .privacy:
            return "All your financial data lives only on this phone. Nothing is sent to any server. Ever."
        case .accounts:
            return "Tell us which banks and credit cards you use so Artha can recognise your SMS correctly."
        case .shortcuts:
            return "Set up a one-time automation so Artha reads your bank SMS in the background — no tapping required."
        case .testSMS:
            return "Paste any bank SMS and watch Artha understand it instantly."
        case .ready:
            return "Your finance tracker is ready. Artha will now quietly work in the background for you."
        }
    }

    var iconName: String {
        switch self {
        case .welcome:   return "indianrupeesign.circle.fill"
        case .privacy:   return "lock.shield.fill"
        case .accounts:  return "building.columns.fill"
        case .shortcuts: return "wand.and.stars"
        case .testSMS:   return "text.bubble.fill"
        case .ready:     return "checkmark.seal.fill"
        }
    }

    var iconGradient: [Color] {
        switch self {
        case .welcome:   return [.arthaGradientStart, .arthaGradientEnd]
        case .privacy:   return [.green, .teal]
        case .accounts:  return [.blue, .indigo]
        case .shortcuts: return [.purple, .pink]
        case .testSMS:   return [.orange, .yellow]
        case .ready:     return [.arthaGradientStart, .arthaGradientEnd]
        }
    }
}

// ── Main Onboarding Container ──────────────────────────────────────────────

struct OnboardingView: View {

    @State private var currentStep: OnboardingStep = .welcome

    /// Called when the user completes or skips onboarding
    var onComplete: () -> Void

    var body: some View {
        ZStack {
            // App background (adapts automatically to Light / Dark Mode)
            Color.arthaBackground
                .ignoresSafeArea()

            VStack(spacing: 0) {

                // ── Progress Dots ───────────────────────────────
                progressIndicator
                    .padding(.top, 16)

                // ── Step Content ────────────────────────────────
                TabView(selection: $currentStep) {
                    ForEach(OnboardingStep.allCases, id: \.self) { step in
                        stepContent(for: step)
                            .tag(step)
                    }
                }
                .tabViewStyle(.page(indexDisplayMode: .never))
                .animation(.easeInOut(duration: 0.35), value: currentStep)

                // ── Navigation Buttons ──────────────────────────
                navigationButtons
                    .padding(.horizontal, 24)
                    .padding(.bottom, 40)
            }
        }
    }

    // ── Progress Indicator ─────────────────────────────────────────────────

    private var progressIndicator: some View {
        HStack(spacing: 8) {
            ForEach(OnboardingStep.allCases, id: \.self) { step in
                Capsule()
                    .fill(step == currentStep ? Color.arthaPrimary : Color.arthaDivider)
                    .frame(width: step == currentStep ? 24 : 8, height: 8)
                    .animation(.spring(response: 0.4, dampingFraction: 0.7), value: currentStep)
            }
        }
        .padding(.bottom, 24)
    }

    // ── Step Content Router ────────────────────────────────────────────────

    @ViewBuilder
    private func stepContent(for step: OnboardingStep) -> some View {
        switch step {
        case .welcome:   WelcomeStepView(step: step)
        case .privacy:   PrivacyStepView(step: step)
        case .accounts:  AccountsSetupStepView(step: step)
        case .shortcuts: ShortcutsSetupStepView(step: step)
        case .testSMS:   TestSMSStepView(step: step)
        case .ready:     ReadyStepView(step: step)
        }
    }

    // ── Navigation Buttons ─────────────────────────────────────────────────

    private var navigationButtons: some View {
        HStack {
            // Skip button (not shown on first and last step)
            if currentStep != .welcome && currentStep != .ready {
                Button("Skip") {
                    advanceStep()
                }
                .arthaStyle(.button)
                .foregroundStyle(Color.arthaTextSecondary)
            }

            Spacer()

            // Primary CTA
            Button(action: {
                if currentStep == .ready {
                    onComplete()
                } else {
                    advanceStep()
                }
            }) {
                HStack(spacing: 8) {
                    Text(currentStep == .ready ? "Go to Dashboard" : "Continue")
                        .arthaStyle(.button)
                    Image(systemName: currentStep == .ready ? "arrow.right.circle.fill" : "chevron.right")
                        .font(.system(size: 16, weight: .semibold))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 28)
                .padding(.vertical, 16)
                .background(
                    LinearGradient.arthaHero
                        .clipShape(Capsule())
                )
            }
            .sensoryFeedback(.impact(flexibility: .soft), trigger: currentStep)
        }
    }

    // ── Helper ─────────────────────────────────────────────────────────────

    private func advanceStep() {
        let allSteps = OnboardingStep.allCases
        if let idx = allSteps.firstIndex(of: currentStep), idx + 1 < allSteps.count {
            withAnimation(.easeInOut(duration: 0.35)) {
                currentStep = allSteps[idx + 1]
            }
        }
    }
}

// ── Shared Step Header ─────────────────────────────────────────────────────
// Consistent icon + title + subtitle used by every step.

struct OnboardingStepHeader: View {
    let step: OnboardingStep

    var body: some View {
        VStack(spacing: 20) {
            // Gradient icon circle
            ZStack {
                Circle()
                    .fill(
                        LinearGradient(
                            colors: step.iconGradient,
                            startPoint: .topLeading,
                            endPoint: .bottomTrailing
                        )
                    )
                    .frame(width: 100, height: 100)
                    .shadow(
                        color: step.iconGradient.first?.opacity(0.4) ?? .clear,
                        radius: 20, y: 8
                    )

                Image(systemName: step.iconName)
                    .font(.system(size: 44, weight: .medium))
                    .foregroundStyle(.white)
            }
            .padding(.bottom, 8)

            Text(step.title)
                .arthaStyle(.onboardingTitle)
                .foregroundStyle(Color.arthaTextPrimary)
                .multilineTextAlignment(.center)

            Text(step.subtitle)
                .arthaStyle(.onboardingBody)
                .foregroundStyle(Color.arthaTextSecondary)
                .multilineTextAlignment(.center)
                .padding(.horizontal, 16)
        }
        .padding(.top, 20)
    }
}

// ── Placeholder Step Views ─────────────────────────────────────────────────
// These are minimal stubs. Each should be expanded into its own file
// when the full onboarding UI is built in Phase 2.

struct WelcomeStepView: View {
    let step: OnboardingStep
    var body: some View {
        ScrollView {
            VStack { OnboardingStepHeader(step: step).frame(maxWidth: .infinity) }
        }
    }
}

struct PrivacyStepView: View {
    let step: OnboardingStep
    var body: some View {
        ScrollView {
            VStack(spacing: 24) {
                OnboardingStepHeader(step: step).frame(maxWidth: .infinity)

                InfoBannerView(
                    icon: "iphone",
                    text: "All data stays on this iPhone. Even Google Drive backup is encrypted — Google cannot read your financial data.",
                    color: .arthaIncome
                )
                .padding(.horizontal, 24)

                InfoBannerView(
                    icon: "eye.slash.fill",
                    text: "Artha has no account, no login, no analytics. It simply doesn't know you exist.",
                    color: .arthaPrimary
                )
                .padding(.horizontal, 24)
            }
        }
    }
}

struct AccountsSetupStepView: View {
    let step: OnboardingStep
    var body: some View {
        ScrollView {
            VStack { OnboardingStepHeader(step: step).frame(maxWidth: .infinity) }
        }
    }
}

struct TestSMSStepView: View {
    let step: OnboardingStep
    var body: some View {
        ScrollView {
            VStack { OnboardingStepHeader(step: step).frame(maxWidth: .infinity) }
        }
    }
}

struct ReadyStepView: View {
    let step: OnboardingStep
    var body: some View {
        ScrollView {
            VStack { OnboardingStepHeader(step: step).frame(maxWidth: .infinity) }
        }
    }
}

// ── Step 4: Shortcuts Setup — The Most Critical Step ──────────────────────

struct ShortcutsSetupStepView: View {
    let step: OnboardingStep

    private let setupSteps: [(number: Int, icon: String, title: String, detail: String)] = [
        (1, "app.badge",           "Open Shortcuts App",      "The orange Shortcuts app comes pre-installed on your iPhone."),
        (2, "plus.circle.fill",    "Tap the + button",        "Tap + at the top right corner to create a new automation."),
        (3, "message.fill",        "Choose 'Message'",        "Select 'Message' as the trigger. Choose 'Message contains' and enter: ICICIBK"),
        (4, "square.and.arrow.up", "Add 'Open App' action",   "Search for Artha and add it as the action to perform."),
        (5, "checkmark.circle",    "Turn on & save",          "Enable 'Run Immediately' (no confirmation needed). Save. Repeat for each bank sender ID below."),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 0) {
                OnboardingStepHeader(step: step)
                    .frame(maxWidth: .infinity)
                    .padding(.bottom, 32)

                InfoBannerView(
                    icon: "info.circle.fill",
                    text: "iOS doesn't let apps read SMS directly. Shortcuts is Apple's built-in automation that bridges this — safely, on your device.",
                    color: .arthaPrimary
                )
                .padding(.horizontal, 24)
                .padding(.bottom, 24)

                Text("ONE-TIME SETUP")
                    .arthaStyle(.sectionHeader)
                    .foregroundStyle(Color.arthaTextSecondary)
                    .padding(.horizontal, 24)
                    .padding(.bottom, 12)

                ForEach(setupSteps, id: \.number) { item in
                    ShortcutSetupRow(
                        number: item.number,
                        icon:   item.icon,
                        title:  item.title,
                        detail: item.detail
                    )
                    .padding(.horizontal, 24)
                    .padding(.bottom, 16)
                }

                SenderIDReferenceCard()
                    .padding(.horizontal, 24)
                    .padding(.bottom, 24)

                InfoBannerView(
                    icon: "checkmark.shield.fill",
                    text: "The Shortcut only passes the SMS text to Artha. Your messages are never sent anywhere else.",
                    color: .arthaIncome
                )
                .padding(.horizontal, 24)
                .padding(.bottom, 40)
            }
        }
    }
}

// ── Shortcuts Setup Sub-components ────────────────────────────────────────

struct ShortcutSetupRow: View {
    let number: Int
    let icon: String
    let title: String
    let detail: String

    var body: some View {
        HStack(alignment: .top, spacing: 16) {
            ZStack {
                Circle()
                    .fill(Color.arthaPrimary.opacity(0.12))
                    .frame(width: 40, height: 40)
                Text("\(number)")
                    .arthaStyle(.transactionAmount)
                    .foregroundStyle(Color.arthaPrimary)
            }

            VStack(alignment: .leading, spacing: 4) {
                HStack(spacing: 6) {
                    Image(systemName: icon)
                        .font(.system(size: 13))
                        .foregroundStyle(Color.arthaPrimary)
                    Text(title)
                        .arthaStyle(.merchantName)
                        .foregroundStyle(Color.arthaTextPrimary)
                }
                Text(detail)
                    .arthaStyle(.metadata)
                    .foregroundStyle(Color.arthaTextSecondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

struct SenderIDReferenceCard: View {
    // Sender IDs the user needs to configure in iOS Shortcuts
    private let senderIDs = [
        ("ICICIBK",  "ICICI Bank savings & UPI"),
        ("ICICICB",  "ICICI Credit Cards"),
        ("BOI",      "Bank of India (loan account)"),
        ("PLUXEE",   "Pluxee benefit card"),
    ]

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("SENDER IDs TO SET UP IN SHORTCUTS")
                .arthaStyle(.sectionHeader)
                .foregroundStyle(Color.arthaTextSecondary)

            ForEach(senderIDs, id: \.0) { id, description in
                HStack {
                    Text(id)
                        .arthaStyle(.badge)
                        .foregroundStyle(Color.arthaPrimary)
                        .padding(.horizontal, 10)
                        .padding(.vertical, 5)
                        .background(
                            Color.arthaPrimary.opacity(0.1),
                            in: RoundedRectangle(cornerRadius: 6)
                        )

                    Text(description)
                        .arthaStyle(.metadata)
                        .foregroundStyle(Color.arthaTextSecondary)

                    Spacer()
                }
            }

            Text("Add more sender IDs as you discover new banks or services.")
                .arthaStyle(.caption)
                .foregroundStyle(Color.arthaTextTertiary)
        }
        .padding(16)
        .background(Color.arthaCardSurface, in: RoundedRectangle(cornerRadius: 16))
        .shadow(color: .black.opacity(0.04), radius: 8, y: 2)
    }
}

struct InfoBannerView: View {
    let icon: String
    let text: String
    let color: Color

    var body: some View {
        HStack(alignment: .top, spacing: 12) {
            Image(systemName: icon)
                .font(.system(size: 16))
                .foregroundStyle(color)
                .padding(.top, 1)

            Text(text)
                .arthaStyle(.metadata)
                .foregroundStyle(Color.arthaTextSecondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(16)
        .background(color.opacity(0.08), in: RoundedRectangle(cornerRadius: 12))
    }
}
