// ============================================================
// AppColors.swift
// Artha — Design System
//
// PURPOSE:
//   Central colour palette for the entire Artha app.
//   All views must use these semantic tokens — never hardcode
//   hex or RGB values anywhere else in the codebase.
//   Supports Light and Dark mode automatically via colour sets
//   defined in Assets.xcassets.
//
// HOW TO ADD A NEW COLOUR:
//   1. Add the colour set in Assets.xcassets (Light + Dark variants)
//   2. Add a static property here following the existing pattern
//   3. Use in views as: Color.arthaPrimary, Color.arthaExpense, etc.
//
// BRAND NOTE:
//   Artha (अर्थ) = wealth, meaning, purpose — one of the four
//   Purusharthas in Hindu philosophy. The visual identity reflects
//   this: deep, trustworthy Indigo/Violet with warm gold accents.
//
// LAST UPDATED: April 2026
// ============================================================

import SwiftUI

extension Color {

    // ── Brand Colours ──────────────────────────────────────────
    /// Primary accent: Deep Indigo — CTAs, highlights, interactive elements
    static let arthaPrimary      = Color("ArthaPrimary")

    /// Secondary accent: Soft Violet — supporting highlights, badges
    static let arthaSecondary    = Color("ArthaSecondary")

    /// Gold accent: used for premium touches, loan/wealth indicators
    static let arthaGold         = Color("ArthaGold")

    /// Gradient pair — hero cards and the dashboard header
    static let arthaGradientStart = Color("ArthaGradientStart")   // Deep Indigo
    static let arthaGradientEnd   = Color("ArthaGradientEnd")     // Royal Purple

    // ── Semantic / Transaction Type Colours ────────────────────
    // These carry meaning — always use them for their intended type.

    /// Expense: real money leaving your pocket to an external merchant
    static let arthaExpense      = Color("ArthaExpense")      // Warm Coral #E8614A

    /// Income: money entering your financial universe
    static let arthaIncome       = Color("ArthaIncome")       // Mint Green #34C759

    /// Transfer: internal movement (CC payment, wallet top-up)
    static let arthaTransfer     = Color("ArthaTransfer")     // Steel Blue #5B8DB8

    /// Loan EMI: reduces outstanding, shown separately from expenses
    static let arthaLoan         = Color("ArthaLoan")         // Amber #F5A623

    /// Subscription: recurring auto-debits (Netflix, Apple, OpenAI)
    static let arthaSubscription = Color("ArthaSubscription") // Lavender #9B72CF

    /// Benefit: Pluxee/Sodexo — employer money, not your pocket
    static let arthaBenefit      = Color("ArthaBenefit")      // Teal #32ADE6

    /// Warning: CC due soon, unusual spend, low balance alert
    static let arthaWarning      = Color("ArthaWarning")      // Orange #FF9500

    // ── Surface Colours ────────────────────────────────────────
    /// Primary screen background
    static let arthaBackground   = Color("ArthaBackground")

    /// Elevated card surface (white in Light, dark gray in Dark)
    static let arthaCardSurface  = Color("ArthaCardSurface")

    /// Very subtle divider / separator line
    static let arthaDivider      = Color("ArthaDivider")

    // ── Text Colours ───────────────────────────────────────────
    /// Titles, amounts, key data
    static let arthaTextPrimary   = Color("ArthaTextPrimary")

    /// Labels, subtitles, metadata
    static let arthaTextSecondary = Color("ArthaTextSecondary")

    /// Hints, timestamps, fine print
    static let arthaTextTertiary  = Color("ArthaTextTertiary")
}

// ── Gradient Shortcuts ─────────────────────────────────────────────────────

extension LinearGradient {

    /// Hero gradient: dashboard header card background
    static var arthaHero: LinearGradient {
        LinearGradient(
            colors: [.arthaGradientStart, .arthaGradientEnd],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Warm gold gradient: used for loan and investment cards
    static var arthaGoldGradient: LinearGradient {
        LinearGradient(
            colors: [Color("ArthaGoldStart"), Color("ArthaGoldEnd")],
            startPoint: .topLeading,
            endPoint: .bottomTrailing
        )
    }

    /// Subtle card gradient: soft depth on white cards
    static var arthaCardSubtle: LinearGradient {
        LinearGradient(
            colors: [Color.arthaCardSurface, Color.arthaCardSurface.opacity(0.7)],
            startPoint: .top,
            endPoint: .bottom
        )
    }
}

// ── Transaction Type → Colour Mapping ─────────────────────────────────────
// Single source of truth for type colours.
// All views call this — never map colours in individual views.

extension Color {

    /// Returns the semantic colour for a given transaction type.
    /// Used in transaction rows, badges, and chart segments.
    static func forTransactionType(_ type: TransactionType) -> Color {
        switch type {
        case .expense:       return .arthaExpense
        case .income:        return .arthaIncome
        case .transfer:      return .arthaTransfer
        case .loanEMI:       return .arthaLoan
        case .ccBillPayment: return .arthaTransfer
        case .subscription:  return .arthaSubscription
        case .benefitIncome: return .arthaBenefit
        case .benefitSpend:  return .arthaBenefit
        case .ignored:       return .arthaTextTertiary
        }
    }
}
