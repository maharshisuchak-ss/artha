// ============================================================
// AppTypography.swift
// Artha — Design System
//
// PURPOSE:
//   Complete type scale for Artha. Every text element must use
//   one of these named styles — no ad-hoc font sizes anywhere.
//
//   Built on SF Pro Rounded (system font) — no font files to
//   bundle. Rounded variant gives a friendly, modern feel that
//   matches Artha's "approachable finance" personality.
//
//   Respects iOS Dynamic Type (accessibility) automatically.
//
// USAGE:
//   Text("₹47,284").arthaStyle(.heroAmount)
//   Text("Food & Dining").arthaStyle(.label)
//   Text("May 4, 2026").arthaStyle(.caption)
//
// LAST UPDATED: April 2026
// ============================================================

import SwiftUI

// ── Type Scale ─────────────────────────────────────────────────────────────

enum ArthaTextStyle {

    // The large ₹ number on the dashboard hero card
    case heroAmount

    // Small all-caps section headers inside cards
    case sectionHeader

    // Transaction amount in list rows
    case transactionAmount

    // Merchant / payee name in list rows
    case merchantName

    // Supporting metadata: date, category, bank name
    case metadata

    // Small pill badge text (transaction type label)
    case badge

    // Fine print, timestamps, helper text
    case caption

    // Primary button labels
    case button

    // Tab bar labels
    case tabLabel

    // Onboarding step large title
    case onboardingTitle

    // Onboarding explanatory body text
    case onboardingBody

    // Settings screen row label
    case settingsRow
}

// ── Font Mapping ───────────────────────────────────────────────────────────

extension ArthaTextStyle {
    var font: Font {
        switch self {
        case .heroAmount:        return .system(size: 44, weight: .bold, design: .rounded)
        case .sectionHeader:     return .system(size: 12, weight: .semibold).uppercaseSmallCaps()
        case .transactionAmount: return .system(size: 17, weight: .semibold, design: .rounded)
        case .merchantName:      return .system(size: 15, weight: .medium)
        case .metadata:          return .system(size: 13, weight: .regular)
        case .badge:             return .system(size: 11, weight: .semibold)
        case .caption:           return .system(size: 12, weight: .regular)
        case .button:            return .system(size: 16, weight: .semibold, design: .rounded)
        case .tabLabel:          return .system(size: 10, weight: .medium)
        case .onboardingTitle:   return .system(size: 28, weight: .bold, design: .rounded)
        case .onboardingBody:    return .system(size: 16, weight: .regular)
        case .settingsRow:       return .system(size: 16, weight: .regular)
        }
    }
}

// ── ViewModifier ───────────────────────────────────────────────────────────

struct ArthaTextStyleModifier: ViewModifier {
    let style: ArthaTextStyle

    func body(content: Content) -> some View {
        content.font(style.font)
    }
}

extension View {
    /// Apply an ArthaTextStyle to any View.
    /// Example: Text("Artha").arthaStyle(.onboardingTitle)
    func arthaStyle(_ style: ArthaTextStyle) -> some View {
        modifier(ArthaTextStyleModifier(style: style))
    }
}

// ── Currency Formatting ────────────────────────────────────────────────────
// All money values must go through these formatters.
// Never format ₹ with manual string interpolation — it breaks
// for large numbers and ignores Indian grouping (1,47,000).

extension Decimal {

    /// Full Indian Rupee format: ₹1,47,284
    var inrFormatted: String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = "INR"
        formatter.currencySymbol = "₹"
        formatter.minimumFractionDigits = 0
        formatter.maximumFractionDigits = 2
        formatter.locale = Locale(identifier: "en_IN")  // Indian grouping
        return formatter.string(from: self as NSDecimalNumber) ?? "₹0"
    }

    /// Compact format for space-constrained UI: ₹1.47L, ₹47.3K, ₹2.1Cr
    var inrCompact: String {
        let value = NSDecimalNumber(decimal: self).doubleValue
        switch value {
        case 10_000_000...: return String(format: "₹%.1fCr", value / 10_000_000)
        case 100_000...:    return String(format: "₹%.2fL",  value / 100_000)
        case 1_000...:      return String(format: "₹%.1fK",  value / 1_000)
        default:            return "₹\(Int(value))"
        }
    }

    /// Absolute value formatted (for display without sign)
    var inrFormattedAbsolute: String {
        abs(self).inrFormatted
    }
}

extension Double {
    /// Foreign currency format: "USD 23.60", "EUR 45.00"
    func formatted(as currencyCode: String) -> String {
        let formatter = NumberFormatter()
        formatter.numberStyle = .currency
        formatter.currencyCode = currencyCode
        formatter.minimumFractionDigits = 2
        formatter.maximumFractionDigits = 2
        return formatter.string(from: NSNumber(value: self)) ?? "\(currencyCode) \(self)"
    }
}

// ── Date Formatting ────────────────────────────────────────────────────────
// Consistent date display across the app.

extension Date {

    /// Short date for transaction rows: "4 May" or "Today"
    var arthaShort: String {
        if Calendar.current.isDateInToday(self) { return "Today" }
        if Calendar.current.isDateInYesterday(self) { return "Yesterday" }
        let formatter = DateFormatter()
        formatter.dateFormat = "d MMM"
        return formatter.string(from: self)
    }

    /// Full date for detail screens: "4 May 2026, 3:45 PM"
    var arthaFull: String {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        return formatter.string(from: self)
    }

    /// Month + year for statements: "May 2026"
    var arthaMonthYear: String {
        let formatter = DateFormatter()
        formatter.dateFormat = "MMMM yyyy"
        return formatter.string(from: self)
    }

    /// Days remaining from today to this date
    var daysFromToday: Int {
        Calendar.current.dateComponents([.day], from: Date(), to: self).day ?? 0
    }
}
