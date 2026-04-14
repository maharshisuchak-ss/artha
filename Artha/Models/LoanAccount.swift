// ============================================================
// LoanAccount.swift
// Artha — Models
//
// PURPOSE:
//   Represents a loan account (home loan, personal loan, vehicle loan).
//   In Artha's context this is Maharshi's BOI home loan (XXXX0009).
//
// KEY INSIGHT — WHY LOAN EMI ≠ EXPENSE:
//   An EMI payment reduces a liability on Maharshi's personal balance sheet.
//   The money was "spent" at loan origination (purchase of property).
//   Monthly EMIs are balance sheet events — not income statement events.
//   Showing them as expenses would massively overstate monthly spending.
//
// BOI LOAN SPECIFICS:
//   Account:      XXXX0009
//   Bank:         Bank of India
//   Type:         Home Loan (inferred from amount ~₹64L)
//   EMI Mechanism: NACH DR OW (National Automated Clearing House)
//   SMS Pattern:  "BOI - Rs 15810.00 has been Credited (NACH DR OW)
//                  in your account XXXX0009 on 01-01-2026. Avl Bal -6427623.29"
//
// OUTSTANDING BALANCE:
//   BOI SMS shows "Avl Bal -6427623.29" — the negative value is the
//   remaining loan principal. Artha stores this as a positive Decimal
//   (outstandingPrincipal = 6427623.29) for display purposes.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import SwiftData

// ── Loan Type ─────────────────────────────────────────────────────────────

enum LoanType: String, Codable, CaseIterable {
    case home        = "home"         // Home / property loan
    case personal    = "personal"     // Personal loan
    case vehicle     = "vehicle"      // Car / two-wheeler loan
    case education   = "education"    // Education loan
    case gold        = "gold"         // Gold loan
    case other       = "other"

    var displayName: String {
        switch self {
        case .home:       return "Home Loan"
        case .personal:   return "Personal Loan"
        case .vehicle:    return "Vehicle Loan"
        case .education:  return "Education Loan"
        case .gold:       return "Gold Loan"
        case .other:      return "Loan"
        }
    }

    var systemIcon: String {
        switch self {
        case .home:       return "house.fill"
        case .personal:   return "person.fill"
        case .vehicle:    return "car.fill"
        case .education:  return "graduationcap.fill"
        case .gold:       return "circle.filled.pattern.diagonalline.rectangle"
        case .other:      return "building.columns.fill"
        }
    }
}

// ── Loan Account Model ─────────────────────────────────────────────────────

@Model
final class LoanAccount {

    // ── Identity ──────────────────────────────────────────────────
    var id: UUID
    var createdAt: Date

    // ── Loan Details ──────────────────────────────────────────────
    var bankName: String             // "Bank of India"
    var accountLast4: String         // "0009"
    var loanType: LoanType
    var nickname: String             // "BOI Home Loan"

    // ── Original Terms ────────────────────────────────────────────
    var originalPrincipal: Decimal?  // Total loan amount (if known)
    var monthlyEMI: Decimal          // Typical EMI deducted via NACH
    var interestRate: Double?        // Annual % (optional, for info only)
    var tenureMonths: Int?           // Total tenure (optional)
    var disbursalDate: Date?         // When the loan was originally taken

    // ── Current Status ────────────────────────────────────────────
    /// Remaining principal (positive value — we negate the BOI SMS balance).
    /// Updated every time a BOI NACH SMS is parsed.
    var outstandingPrincipal: Decimal

    /// When the outstanding was last updated (from SMS)
    var outstandingLastUpdatedAt: Date?

    /// Total EMI paid so far (sum of all recorded loan_emi transactions)
    var totalPaidToDate: Decimal

    // ── NACH Status ───────────────────────────────────────────────
    var isNACHActive: Bool            // Whether auto-debit mandate is active

    // ── Flags ─────────────────────────────────────────────────────
    var isActive: Bool                // false once fully repaid

    // ── Initialiser ───────────────────────────────────────────────

    init(
        bankName: String,
        accountLast4: String,
        loanType: LoanType = .home,
        nickname: String,
        monthlyEMI: Decimal,
        outstandingPrincipal: Decimal
    ) {
        self.id                       = UUID()
        self.createdAt                = Date()
        self.bankName                 = bankName
        self.accountLast4             = accountLast4
        self.loanType                 = loanType
        self.nickname                 = nickname
        self.monthlyEMI               = monthlyEMI
        self.outstandingPrincipal     = outstandingPrincipal
        self.totalPaidToDate          = 0
        self.isNACHActive             = true
        self.isActive                 = true
    }
}

// ── Computed Helpers ───────────────────────────────────────────────────────

extension LoanAccount {

    /// "Bank of India ···0009"
    var maskedNumber: String { "\(bankName) ···\(accountLast4)" }

    /// Compact outstanding: "₹64.27L", "₹8.5L"
    var outstandingCompact: String { outstandingPrincipal.inrCompact }

    /// Repayment progress as fraction 0.0–1.0 (nil if original principal unknown)
    var repaymentProgress: Double? {
        guard let original = originalPrincipal, original > 0 else { return nil }
        let paid = original - outstandingPrincipal
        return Double(truncating: (paid / original) as NSDecimalNumber).clamped(to: 0...1)
    }
}

// ── Double Clamping Helper ────────────────────────────────────────────────

private extension Double {
    func clamped(to range: ClosedRange<Double>) -> Double {
        min(max(self, range.lowerBound), range.upperBound)
    }
}
