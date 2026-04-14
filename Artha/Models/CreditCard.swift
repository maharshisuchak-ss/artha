// ============================================================
// CreditCard.swift
// Artha — Models
//
// PURPOSE:
//   Represents a credit card account in Artha.
//   Tracks: billing cycle, statement due date, auto-pay status,
//   outstanding liability, and monthly utilisation.
//
// MAHARSHI'S CREDIT CARDS:
//   ICICI XX4818 → Auto-pay ON  (no reminder needed; show confirmation)
//   ICICI XX4005 → Auto-pay OFF (escalating reminders: T-7, T-3, T-1)
//
// DEDUPLICATION ROLE:
//   When a CC bill payment SMS arrives, the Transaction's
//   `settlesStatementID` is linked to this card's current statement.
//   This prevents double-counting: the spend was already recorded
//   when each purchase SMS arrived.
//
// BILLING CYCLE LOGIC:
//   Most Indian CC billing cycles are fixed:
//     Statement closes:  e.g. 5th of every month
//     Payment due:       e.g. 25th of every month
//   These are stored as day-of-month integers (1–28 to avoid Feb edge cases).
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import SwiftData

// ── CC Statement Model ────────────────────────────────────────────────────

/// Represents one billing cycle for a credit card.
/// Auto-created at the end of each cycle; linked to all relevant Transactions.
@Model
final class CCStatement {

    var id: UUID
    var creditCardID: UUID            // Which card this statement belongs to
    var cycleStart: Date
    var cycleEnd: Date
    var dueDate: Date                 // Payment due date for this statement
    var totalAmount: Decimal          // Sum of all CC expenses in this cycle
    var paidAmount: Decimal           // How much has been paid toward this statement
    var isPaid: Bool                  // true once fully settled

    init(creditCardID: UUID, cycleStart: Date, cycleEnd: Date, dueDate: Date) {
        self.id           = UUID()
        self.creditCardID = creditCardID
        self.cycleStart   = cycleStart
        self.cycleEnd     = cycleEnd
        self.dueDate      = dueDate
        self.totalAmount  = 0
        self.paidAmount   = 0
        self.isPaid       = false
    }

    /// Amount still owed on this statement
    var outstandingAmount: Decimal { totalAmount - paidAmount }
}

// ── Auto-Pay Status ───────────────────────────────────────────────────────

enum AutoPayStatus: String, Codable {
    /// Auto-pay confirmed via SMS pattern detection
    case confirmed    = "confirmed"

    /// User says there is no auto-pay — send escalating reminders
    case notSet       = "not_set"

    /// User toggled off in settings (e.g. changed bank mandate)
    case disabled     = "disabled"

    var displayName: String {
        switch self {
        case .confirmed: return "Auto-Pay On"
        case .notSet:    return "Manual Payment"
        case .disabled:  return "Auto-Pay Off"
        }
    }

    var requiresReminder: Bool {
        self == .notSet || self == .disabled
    }
}

// ── Credit Card Model ─────────────────────────────────────────────────────

@Model
final class CreditCard {

    // ── Identity ──────────────────────────────────────────────────
    var id: UUID
    var createdAt: Date

    // ── Card Details ──────────────────────────────────────────────
    var bankName: String              // "ICICI", "HDFC"
    var cardLast4: String             // "4818", "4005" — matches SMS pattern
    var nickname: String              // "ICICI Cashback", "ICICI Travel"
    var creditLimit: Decimal?         // Optional — for utilisation calculation

    // ── Billing Cycle Config ───────────────────────────────────────
    /// Day of month when the statement closes (e.g. 5 = 5th of every month)
    var statementClosingDay: Int

    /// Day of month when payment is due (e.g. 25 = 25th of every month)
    var paymentDueDay: Int

    // ── Auto-Pay ──────────────────────────────────────────────────
    var autoPayStatus: AutoPayStatus

    /// Which savings account this card auto-pays from (for deduplication)
    var linkedSavingsAccountID: UUID?

    // ── Liability Tracking ────────────────────────────────────────
    /// Running total of unpaid CC spends this cycle
    var currentOutstanding: Decimal

    /// Statement ID that's currently accumulating charges
    var currentStatementID: UUID?

    // ── Flags ─────────────────────────────────────────────────────
    var isActive: Bool
    var isHidden: Bool                // User can hide cards they never use

    // ── Initialiser ───────────────────────────────────────────────

    init(
        bankName: String,
        cardLast4: String,
        nickname: String,
        statementClosingDay: Int = 5,
        paymentDueDay: Int = 25,
        autoPayStatus: AutoPayStatus = .notSet
    ) {
        self.id                    = UUID()
        self.createdAt             = Date()
        self.bankName              = bankName
        self.cardLast4             = cardLast4
        self.nickname              = nickname
        self.statementClosingDay   = statementClosingDay
        self.paymentDueDay         = paymentDueDay
        self.autoPayStatus         = autoPayStatus
        self.currentOutstanding    = 0
        self.isActive              = true
        self.isHidden              = false
    }
}

// ── Computed Helpers ───────────────────────────────────────────────────────

extension CreditCard {

    /// "ICICI ···4818"
    var maskedNumber: String { "\(bankName) ···\(cardLast4)" }

    /// Utilisation as a fraction 0.0–1.0 (nil if limit not set)
    var utilisationFraction: Double? {
        guard let limit = creditLimit, limit > 0 else { return nil }
        return Double(truncating: (currentOutstanding / limit) as NSDecimalNumber)
    }

    /// True when utilisation > 30% — recommended threshold for credit score
    var isHighUtilisation: Bool {
        guard let u = utilisationFraction else { return false }
        return u > 0.30
    }

    /// Next payment due date based on today and the due-day config.
    /// Always returns the upcoming due date, never a past one.
    var nextDueDate: Date? {
        let calendar = Calendar.current
        let today    = Date()
        var components = calendar.dateComponents([.year, .month], from: today)
        components.day = paymentDueDay

        guard let candidate = calendar.date(from: components) else { return nil }

        // If today is already past this month's due date, return next month's
        if candidate < today {
            guard let nextMonth = calendar.date(byAdding: .month, value: 1, to: candidate) else {
                return nil
            }
            return nextMonth
        }
        return candidate
    }

    /// Days until payment is due (nil if cannot be calculated)
    var daysUntilDue: Int? {
        guard let due = nextDueDate else { return nil }
        return Calendar.current.dateComponents([.day], from: Date(), to: due).day
    }
}
