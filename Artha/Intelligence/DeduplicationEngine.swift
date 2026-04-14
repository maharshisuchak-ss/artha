// ============================================================
// DeduplicationEngine.swift
// Artha — Intelligence
//
// PURPOSE:
//   The brain of Artha's deduplication logic.
//   Takes a ParsedSMS (raw extraction from a bank parser) and
//   makes the FINAL call on TransactionType + TransactionSubType.
//
// WHY THIS EXISTS SEPARATELY FROM PARSERS:
//   Bank parsers only know what the SMS says. They do NOT know:
//   - Whether "ICICI debited ₹500 to SWIGGY" is food or top-up
//   - Whether the UPI recipient is a wallet (transfer) or a person (expense)
//   - Whether "Pluxee debited" is benefit spend or something else
//   Parsers give a `parserHint`. This engine makes the final decision
//   using MerchantDB, sender context, and amount-pattern intelligence.
//
// RESOLUTION OUTPUT:
//   .resolved(type, subType) → store as a Transaction
//   .ambiguous               → show user a 1-tap clarification question
//
// DECISION PRIORITY (applied in order):
//   1. parserHint: .likelyLoanEMI       → .loanEMI
//   2. parserHint: .likelyCCBillPayment → .ccBillPayment
//   3. parserHint: .likelyWalletTopUp   → .transfer (.walletTopUp)
//   4. parserHint: .likelyIncome        → .income or .benefitIncome
//   5. Sender is a Tier 1 wallet        → .expense (.walletSpend)
//   6. Sender is Pluxee                 → .benefitSpend
//   7. Merchant in MerchantDB as hybrid + round amount → .ambiguous
//   8. parserHint: .likelySubscription  → .subscription
//   9. parserHint: .likelyCCExpense     → .expense (.ccSpendINR or .ccSpendForeign)
//  10. parserHint: .likelyUPIDebit      → .expense (.upiMerchant or .upiP2P)
//  11. Default                          → .expense with needsReview flag
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct DeduplicationEngine {

    // ── Classification Result ──────────────────────────────────────────────

    enum ClassificationResult {
        case resolved(TransactionType, TransactionSubType)
        case ambiguous  // Round amount to hybrid app — needs 1-tap user input
    }

    // ── Wallet Tier 1 Sender IDs ───────────────────────────────────────────
    // When the SMS comes FROM one of these senders, it is a wallet-side spend.
    private static let walletTier1Senders: Set<String> = [
        "paytm", "paytmb", "vm-paytm",
        "phonepe", "vm-phonepe",
        "amazonpay", "vm-amazonpay", "amznpay"
    ]

    // ── Pluxee Sender IDs ──────────────────────────────────────────────────
    private static let pluxeeSenders: Set<String> = [
        "pluxee", "sodexo", "vm-pluxee", "vm-sodexo", "pluxee-in"
    ]

    // ── Round Amount Threshold ─────────────────────────────────────────────
    // Amounts that are exact multiples of this are "suspicious" for hybrid apps.
    private static let roundAmountDivisor: Decimal = 100

    // ── Main Entry Point ───────────────────────────────────────────────────

    static func classify(parsed: ParsedSMS) -> ClassificationResult {
        let sender  = parsed.sender.lowercased().trimmingCharacters(in: .whitespaces)
        let hint    = parsed.parserHint
        let amount  = parsed.amount
        let merchant = parsed.merchantRaw.uppercased()

        // ── Rule 1: Loan EMI ──────────────────────────────────────────────
        if hint == .likelyLoanEMI {
            return .resolved(.loanEMI, .autoDebit)
        }

        // ── Rule 2: CC Bill Payment (Auto-Pay) ────────────────────────────
        if hint == .likelyCCBillPayment {
            return .resolved(.ccBillPayment, .autoDebit)
        }

        // ── Rule 3: Explicit Wallet Top-Up ────────────────────────────────
        // ICICI parser already detected the UPI recipient is a Tier 1 wallet.
        if hint == .likelyWalletTopUp {
            return .resolved(.transfer, .walletTopUp)
        }

        // ── Rule 4: Income ─────────────────────────────────────────────────
        if hint == .likelyIncome {
            // If coming from Pluxee = employer benefit load
            if pluxeeSenders.contains(sender) {
                return .resolved(.benefitIncome, .unknown)
            }
            // Regular credit: salary, UPI received, refund
            return .resolved(.income, .unknown)
        }

        // ── Rule 5: Wallet Tier 1 — spend from wallet balance ────────────
        // SMS originated FROM the wallet app → money leaving the wallet.
        if walletTier1Senders.contains(sender) {
            return .resolved(.expense, .walletSpend)
        }

        // ── Rule 6: Pluxee benefit spend ──────────────────────────────────
        if pluxeeSenders.contains(sender) && parsed.isDebit {
            return .resolved(.benefitSpend, .unknown)
        }

        // ── Rule 7: Hybrid app round-amount ambiguity ─────────────────────
        // E.g. ₹500 to Swiggy — could be Swiggy Money top-up OR food order.
        if hint == .likelyCCExpense || hint == .likelyUPIDebit {
            if let merchantEntry = MerchantDB.lookup(keyword: merchant),
               merchantEntry.tier == "hybrid",
               merchantEntry.roundAmountIsTopup == true {
                let threshold = Decimal(merchantEntry.roundAmountThreshold ?? 200)
                // Round if divisible by 100 AND meets merchant's own threshold
                if amount >= threshold && amount.truncatingRemainder(dividingBy: roundAmountDivisor) == 0 {
                    return .ambiguous
                }
            }
        }

        // ── Rule 8: Subscription ──────────────────────────────────────────
        if hint == .likelySubscription {
            return .resolved(.subscription, .autoDebit)
        }

        // ── Rule 9: CC Spend ──────────────────────────────────────────────
        if hint == .likelyCCExpense {
            let subType: TransactionSubType = parsed.currencyCode == "INR"
                ? .ccSpendINR
                : .ccSpendForeign
            return .resolved(.expense, subType)
        }

        // ── Rule 10: UPI Debit ────────────────────────────────────────────
        if hint == .likelyUPIDebit {
            // UPI to a named person (not a merchant) → P2P
            if parsed.recipientName != nil {
                return .resolved(.expense, .upiP2P)
            }
            return .resolved(.expense, .upiMerchant)
        }

        // ── Rule 11: Unknown / Default ────────────────────────────────────
        // Fall through — mark for user review rather than silently miscategorise.
        return .resolved(.expense, .unknown)
    }
}

// ── Decimal Modulo Helper ──────────────────────────────────────────────────
// NSDecimalNumber doesn't support % natively on Decimal — this fills the gap.

private extension Decimal {
    func truncatingRemainder(dividingBy divisor: Decimal) -> Decimal {
        let quotient = (self / divisor).rounded(.towardZero)
        return self - quotient * divisor
    }

    func rounded(_ rule: FloatingPointRoundingRule) -> Decimal {
        var result = Decimal()
        var copy   = self
        NSDecimalRound(&result, &copy, 0, rule == .towardZero ? .down : .plain)
        return result
    }
}
