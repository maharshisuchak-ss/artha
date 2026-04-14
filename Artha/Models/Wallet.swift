// ============================================================
// Wallet.swift
// Artha — Models
//
// PURPOSE:
//   Represents a digital payment wallet in Artha.
//   Covers Tier 1 wallets (Paytm, PhonePe, Amazon Pay) that have
//   their own balance and send spend SMS notifications.
//
// WALLET TAXONOMY:
//   Tier 1 (tracked):     Paytm, PhonePe, Amazon Pay
//     → Has own balance; sends spend alerts
//     → Top-up from savings = Transfer (not expense)
//     → Spend from wallet = Expense (captured via wallet SMS)
//
//   Hybrid (heuristic):   Swiggy, Uber, Ola, BBDaily, BigBasket
//     → May be per-order OR wallet top-up
//     → Round amount (≥ threshold) → ask user once; remember forever
//     → See MerchantDB.json for per-merchant thresholds
//
//   Direct (transparent): Zomato, Blinkit, Rapido
//     → Always per-order CC/UPI; no wallet ambiguity
//
// DEDUPLICATION NOTE:
//   Top-up: ICICI savings → Paytm ₹2,000
//     → ICICI SMS → TransactionType.transfer (walletTopUp)
//     → Paytm spends → later recorded as .expense via Paytm SMS
//   This ensures the ₹2,000 is counted ONCE, when actually spent.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import SwiftData

// ── Wallet Tier ────────────────────────────────────────────────────────────

enum WalletTier: String, Codable {
    /// Full wallet with balance; own spend SMS — Paytm, PhonePe, Amazon Pay
    case tier1   = "wallet_tier1"

    /// Hybrid: could be order or top-up; round-amount heuristic applies
    case hybrid  = "hybrid"

    /// Always direct per-order; no wallet confusion
    case direct  = "direct"
}

// ── Wallet Model ───────────────────────────────────────────────────────────

@Model
final class Wallet {

    // ── Identity ──────────────────────────────────────────────────
    var id: UUID
    var createdAt: Date

    // ── Wallet Info ───────────────────────────────────────────────
    var walletName: String            // "Paytm", "PhonePe", "Amazon Pay"
    var providerID: String            // MerchantDB merchant ID: "paytm_wallet"
    var tier: WalletTier
    var sfSymbol: String              // SF Symbol from MerchantDB

    // ── Balance Tracking (Tier 1 only) ────────────────────────────
    /// Last known wallet balance (derived from wallet spend SMS, if available)
    var lastKnownBalance: Decimal?
    var balanceLastUpdatedAt: Date?

    // ── Top-Up Tracking ───────────────────────────────────────────
    /// Running total added to this wallet this month (from ICICI transfer SMS)
    var currentMonthTopUp: Decimal

    // ── Flags ─────────────────────────────────────────────────────
    var isActive: Bool

    // ── Initialiser ───────────────────────────────────────────────

    init(
        walletName: String,
        providerID: String,
        tier: WalletTier,
        sfSymbol: String = "wallet.pass.fill"
    ) {
        self.id                  = UUID()
        self.createdAt           = Date()
        self.walletName          = walletName
        self.providerID          = providerID
        self.tier                = tier
        self.sfSymbol            = sfSymbol
        self.currentMonthTopUp   = 0
        self.isActive            = true
    }
}

// ── UserMerchantPreference ─────────────────────────────────────────────────
// Remembers how the user classified a round-amount hybrid transaction.
// "₹500 to Swiggy" → user says "Top-up" → saved here → auto-classified forever.

@Model
final class UserMerchantPreference {

    var id: UUID
    var merchantProviderID: String   // "swiggy", "uber", "ola"
    var amountBucket: String         // "500", "1000" (String to avoid Decimal Codable issues)
    var isTopUp: Bool                // true = top-up; false = direct order
    var learnedAt: Date

    init(merchantProviderID: String, amount: Decimal, isTopUp: Bool) {
        self.id                 = UUID()
        self.merchantProviderID = merchantProviderID
        // Bucket to nearest ₹100 — minor variations like ₹501 match ₹500
        var divided = amount / 100
        var bucketUnit = Decimal()
        NSDecimalRound(&bucketUnit, &divided, 0, .plain)
        self.amountBucket       = "\(bucketUnit * 100)"
        self.isTopUp            = isTopUp
        self.learnedAt          = Date()
    }
}
