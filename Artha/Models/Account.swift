// ============================================================
// Account.swift
// Artha — Models
//
// PURPOSE:
//   Base representation of any financial account in Artha.
//   Specific account types (CreditCard, LoanAccount, Wallet,
//   BenefitCard) are separate @Model classes — each has behaviour
//   that doesn't belong in a generic base.
//
//   This file covers: Bank Savings Accounts (ICICI XX461, etc.)
//   These are the primary debit sources — salary lands here, UPI
//   pays from here, wallet top-ups deduct from here.
//
// MAHARSHI'S SAVINGS ACCOUNTS:
//   ICICI Savings  → accountLast4: "0461", bankName: "ICICI"
//   (BOI is a loan account — see LoanAccount.swift)
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import SwiftData

// ── AccountType ───────────────────────────────────────────────────────────

enum AccountType: String, Codable, CaseIterable {
    case savings      = "savings"     // ICICI XX461
    case current      = "current"     // Business current accounts
    case nre          = "nre"         // NRE accounts (future)
    case fd           = "fd"          // Fixed deposit (future)
}

// ── Savings / Current Account ─────────────────────────────────────────────

@Model
final class Account {

    // ── Identity ──────────────────────────────────────────────────
    var id: UUID
    var createdAt: Date

    // ── Account Details ───────────────────────────────────────────
    var bankName: String             // "ICICI", "SBI", "HDFC"
    var accountType: AccountType
    var accountLast4: String         // Last 4 digits shown in SMS: "0461"
    var nickname: String             // User-facing: "ICICI Savings", "Salary Account"

    // ── Balance Tracking ──────────────────────────────────────────
    /// Last known balance from SMS (updated every time an SMS reports it)
    var lastKnownBalance: Decimal?

    /// When the balance was last observed via SMS
    var balanceLastUpdatedAt: Date?

    // ── Flags ─────────────────────────────────────────────────────
    var isActive: Bool               // Archived accounts remain for history
    var isPrimary: Bool              // The main salary + debit account

    // ── Initialiser ───────────────────────────────────────────────

    init(
        bankName: String,
        accountType: AccountType = .savings,
        accountLast4: String,
        nickname: String,
        isPrimary: Bool = false
    ) {
        self.id                 = UUID()
        self.createdAt          = Date()
        self.bankName           = bankName
        self.accountType        = accountType
        self.accountLast4       = accountLast4
        self.nickname           = nickname
        self.isActive           = true
        self.isPrimary          = isPrimary
    }
}

// ── Computed Helpers ───────────────────────────────────────────────────────

extension Account {

    /// Display string: "ICICI ···0461"
    var maskedNumber: String { "\(bankName) ···\(accountLast4)" }
}
