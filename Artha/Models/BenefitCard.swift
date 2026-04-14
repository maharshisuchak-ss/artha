// ============================================================
// BenefitCard.swift
// Artha — Models
//
// PURPOSE:
//   Represents an employer-issued benefit card (Pluxee/Sodexo).
//   Distinct from savings/CC because:
//     1. Loaded by employer (not personal income)
//     2. Usable only at specific merchants (food, groceries)
//     3. Tracked separately from out-of-pocket spending
//
// PLUXEE CONTEXT (MAHARSHI'S CARD):
//   Employer loads a fixed amount monthly (e.g. ₹2,500 food allowance).
//   Load event  → TransactionType.benefitIncome (money arriving from employer)
//   Spend event → TransactionType.benefitSpend  (real cost, shown separately)
//
//   WHY SEPARATE FROM .expense:
//   The money spent from Pluxee does NOT come from Maharshi's pocket.
//   Showing it mixed with regular expenses misrepresents true out-of-pocket
//   spending. Analytics show: "Total Spent", "Out of Pocket", "Benefit Used".
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import SwiftData

// ── Benefit Card Model ─────────────────────────────────────────────────────

@Model
final class BenefitCard {

    // ── Identity ──────────────────────────────────────────────────
    var id: UUID
    var createdAt: Date

    // ── Card Details ──────────────────────────────────────────────
    var providerName: String          // "Pluxee", "Sodexo"
    var providerID: String            // MerchantDB ID: "pluxee"
    var nickname: String              // "Work Meal Card"
    var employerName: String?         // Optional — "SmartSense Solutions"

    // ── Allowance Config ──────────────────────────────────────────
    /// Monthly allowance amount loaded by employer
    var monthlyAllowance: Decimal?

    /// Day of month when employer typically loads (e.g. 1 = 1st of month)
    var typicalLoadDay: Int?

    // ── Balance Tracking ──────────────────────────────────────────
    var lastKnownBalance: Decimal?
    var balanceLastUpdatedAt: Date?

    // ── Monthly Summary ───────────────────────────────────────────
    /// Total benefit loaded this month
    var currentMonthLoaded: Decimal

    /// Total benefit spent this month
    var currentMonthSpent: Decimal

    // ── Flags ─────────────────────────────────────────────────────
    var isActive: Bool

    // ── Initialiser ───────────────────────────────────────────────

    init(
        providerName: String,
        providerID: String,
        nickname: String,
        employerName: String? = nil,
        monthlyAllowance: Decimal? = nil
    ) {
        self.id                  = UUID()
        self.createdAt           = Date()
        self.providerName        = providerName
        self.providerID          = providerID
        self.nickname            = nickname
        self.employerName        = employerName
        self.monthlyAllowance    = monthlyAllowance
        self.currentMonthLoaded  = 0
        self.currentMonthSpent   = 0
        self.isActive            = true
    }
}

// ── Computed Helpers ───────────────────────────────────────────────────────

extension BenefitCard {

    /// Remaining benefit balance this month (loaded - spent)
    var remainingThisMonth: Decimal { currentMonthLoaded - currentMonthSpent }

    /// True when all loaded benefit has been used
    var isFullyUtilised: Bool { currentMonthSpent >= currentMonthLoaded && currentMonthLoaded > 0 }

    /// Utilisation fraction 0.0–1.0 (nil if nothing loaded yet)
    var utilisationFraction: Double? {
        guard currentMonthLoaded > 0 else { return nil }
        return Double(truncating: (currentMonthSpent / currentMonthLoaded) as NSDecimalNumber)
    }
}
