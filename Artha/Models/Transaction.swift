// ============================================================
// Transaction.swift
// Artha — Models
//
// PURPOSE:
//   Core data model representing every financial event in Artha.
//   Sourced from SMS (automatic or pasted), manual entry, or
//   future Account Aggregator integration.
//
// DEDUPLICATION CONTRACT (READ CAREFULLY):
//   Only these types count toward "True Spending":
//     .expense, .benefitSpend, .subscription
//
//   These types NEVER add to expense totals:
//     .ccBillPayment  → settles CC liability, already counted when spent
//     .transfer       → internal movement, wealth unchanged
//     .loanEMI        → reduces loan balance, not a cost
//     .income         → money received
//     .benefitIncome  → Pluxee loaded by employer
//     .ignored        → OTPs, never stored
//
//   This contract is enforced via TransactionType.countsAsExpense.
//   No view or ViewModel should bypass this — always use that property.
//
// FOREIGN CURRENCY:
//   International transactions (e.g. OpenAI in USD) store both the
//   original foreign amount and an INR estimate. The INR estimate
//   can be updated once the actual forex debit is confirmed.
//
// AUDIT TRAIL:
//   rawSMSText is NEVER deleted. It is the ground truth that allows
//   debugging of parser mistakes months after the fact.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import SwiftData

// ── Transaction Type ───────────────────────────────────────────────────────

/// The financial nature of a transaction. Drives deduplication,
/// display colour, icon, and whether it counts as spending.
enum TransactionType: String, Codable, CaseIterable {

    // ── COUNTS toward True Spending ──────────────────────────────
    /// Direct payment to an external merchant (Zomato, petrol, doctor)
    case expense        = "expense"

    /// Spend from Pluxee/Sodexo — employer's money, but real cost incurred
    case benefitSpend   = "benefit_spend"

    /// Recurring auto-debit to a service (Netflix, Apple, OpenAI)
    case subscription   = "subscription"

    // ── Does NOT count toward spending ───────────────────────────
    /// Money received: salary, UPI transfers in, refunds, cashback
    case income         = "income"

    /// Employer loading Pluxee card — benefit received, no cash outflow
    case benefitIncome  = "benefit_income"

    /// Internal movement: bank → wallet top-up, bank A → bank B
    case transfer       = "transfer"

    /// CC bill auto-payment from savings — settles liability, not new cost
    case ccBillPayment  = "cc_bill_payment"

    /// Loan EMI deducted — reduces outstanding balance
    case loanEMI        = "loan_emi"

    /// OTP messages — discarded at parse time, never stored
    case ignored        = "ignored"

    // ── Derived Properties ────────────────────────────────────────

    /// THE deduplication gate. Only true if this type represents
    /// money genuinely spent from the user's financial universe.
    var countsAsExpense: Bool {
        switch self {
        case .expense, .benefitSpend, .subscription: return true
        default: return false
        }
    }

    var displayName: String {
        switch self {
        case .expense:       return "Expense"
        case .benefitSpend:  return "Benefit Used"
        case .subscription:  return "Subscription"
        case .income:        return "Income"
        case .benefitIncome: return "Benefit Loaded"
        case .transfer:      return "Transfer"
        case .ccBillPayment: return "CC Payment"
        case .loanEMI:       return "Loan EMI"
        case .ignored:       return "Ignored"
        }
    }

    var systemIcon: String {
        switch self {
        case .expense:       return "arrow.up.circle.fill"
        case .benefitSpend:  return "gift.circle.fill"
        case .subscription:  return "repeat.circle.fill"
        case .income:        return "arrow.down.circle.fill"
        case .benefitIncome: return "gift.fill"
        case .transfer:      return "arrow.left.arrow.right.circle.fill"
        case .ccBillPayment: return "creditcard.circle.fill"
        case .loanEMI:       return "building.columns.circle.fill"
        case .ignored:       return "xmark.circle.fill"
        }
    }
}

// ── Transaction Sub-Type ───────────────────────────────────────────────────

/// Finer classification for analytics and smart features.
enum TransactionSubType: String, Codable {
    case upiP2P          = "upi_p2p"           // UPI to a named person
    case upiMerchant     = "upi_merchant"       // UPI direct to merchant
    case ccSpendINR      = "cc_spend_inr"       // CC debit in ₹
    case ccSpendForeign  = "cc_spend_foreign"   // CC debit in foreign currency
    case walletTopUp     = "wallet_top_up"      // Loading Paytm/PhonePe/Amazon Pay
    case walletSpend     = "wallet_spend"       // Spending from a wallet balance
    case salaryCredit    = "salary_credit"      // Monthly employer salary
    case refund          = "refund"             // Merchant/bank refund
    case cashback        = "cashback"           // Reward or cashback credit
    case selfTransfer    = "self_transfer"      // Own account to own account
    case autoDebit       = "auto_debit"         // Bank-initiated (not EMI)
    case unknown         = "unknown"            // Unclassified — needs review
}

// ── Transaction Source ─────────────────────────────────────────────────────

/// How this transaction entered Artha. Used for audit and parser debugging.
enum TransactionSource: String, Codable {
    case smsAutomatic  = "sms_auto"    // Via Shortcuts automation (background)
    case smsShared     = "sms_shared"  // User shared SMS from Messages app
    case smsPasted     = "sms_pasted"  // User pasted raw SMS text manually
    case manualEntry   = "manual"      // Fully typed in by user
    case aaFramework   = "aa"          // Account Aggregator (future integration)
}

// ── Main Transaction Model ─────────────────────────────────────────────────

@Model
final class Transaction {

    // ── Identity ──────────────────────────────────────────────────
    var id: UUID
    var createdAt: Date            // When Artha created this record
    var transactionDate: Date      // Actual financial date (from SMS or user input)

    // ── Classification ────────────────────────────────────────────
    var type: TransactionType
    var subType: TransactionSubType
    var category: String           // "Food & Dining", "Travel", "Groceries" etc.
    var source: TransactionSource

    // ── Amount ────────────────────────────────────────────────────
    /// Amount in the transaction's own currency
    var amount: Decimal

    /// ISO 4217 code: "INR" domestic, "USD"/"EUR" for international CC
    var currencyCode: String

    /// INR equivalent (equals `amount` for domestic; estimate for foreign)
    var amountINR: Decimal

    // ── Parties ───────────────────────────────────────────────────
    /// Cleaned merchant name shown in UI: "Zomato", "Agoda.com"
    var merchantName: String

    /// Exact merchant string from SMS — kept for parser debugging
    var merchantRaw: String

    /// For UPI P2P: the person's name as it appeared in the SMS
    var payeeName: String?

    // ── Account Links ─────────────────────────────────────────────
    /// Account debited or credited (ICICI savings XX461, ICICI CC XX4005)
    var accountID: UUID?

    /// For transfers: destination account (CC being paid, wallet receiving top-up)
    var destinationAccountID: UUID?

    // ── Statement & Deduplication Links ───────────────────────────
    /// CC expense → links to its monthly statement
    var statementID: UUID?

    /// CC bill payment → links to the statement this payment settled.
    /// This is the deduplication anchor: the statement's transactions
    /// were already counted as expenses when they occurred.
    var settlesStatementID: UUID?

    // ── Audit Trail ───────────────────────────────────────────────
    /// Complete raw SMS text. NEVER delete. Ground truth for debugging.
    var rawSMSText: String?

    /// SMS sender ID: "ICICIBK", "BOI", "VM-PLUXEE" etc.
    var smsSender: String?

    // ── User Annotations ──────────────────────────────────────────
    var userNote: String?
    var isRecurring: Bool          // Auto-flagged when same pattern appears monthly
    var isVerified: Bool           // User confirmed this classification is correct
    var needsReview: Bool          // Parser was uncertain — prompt user to check

    // ── Reference IDs ─────────────────────────────────────────────
    var upiReferenceID: String?    // UPI ref number for dispute tracking
    var tags: [String]             // User-defined tags: "work", "family", "tax"

    // ── Initialiser ───────────────────────────────────────────────

    init(
        transactionDate: Date,
        type: TransactionType,
        subType: TransactionSubType = .unknown,
        category: String,
        source: TransactionSource,
        amount: Decimal,
        currencyCode: String = "INR",
        amountINR: Decimal? = nil,
        merchantName: String,
        merchantRaw: String = "",
        rawSMSText: String? = nil,
        smsSender: String? = nil
    ) {
        self.id              = UUID()
        self.createdAt       = Date()
        self.transactionDate = transactionDate
        self.type            = type
        self.subType         = subType
        self.category        = category
        self.source          = source
        self.amount          = amount
        self.currencyCode    = currencyCode
        self.amountINR       = amountINR ?? amount  // INR ≡ amount for domestic
        self.merchantName    = merchantName
        self.merchantRaw     = merchantRaw.isEmpty ? merchantName : merchantRaw
        self.rawSMSText      = rawSMSText
        self.smsSender       = smsSender
        self.isRecurring     = false
        self.isVerified      = false
        self.needsReview     = false
        self.tags            = []
    }
}

// ── Computed Helpers ───────────────────────────────────────────────────────

extension Transaction {

    /// True when this transaction was charged in a non-INR currency
    var isForeignCurrency: Bool { currencyCode != "INR" }

    /// UI-ready amount string, handling foreign currency display
    var displayAmount: String {
        if isForeignCurrency {
            let foreignAmt = Double(truncating: amount as NSDecimalNumber)
            let foreign = foreignAmt.formatted(as: currencyCode)
            return "\(foreign)  (~\(amountINR.inrCompact))"
        }
        return amount.inrFormatted
    }

    /// Signed amount for ledger display: positive = income, negative = expense
    var signedAmountINR: Decimal {
        switch type {
        case .income, .benefitIncome: return  amountINR
        default:                      return -amountINR
        }
    }
}
