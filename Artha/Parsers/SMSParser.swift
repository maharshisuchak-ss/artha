// ============================================================
// SMSParser.swift
// Artha — Parsers
//
// PURPOSE:
//   Master entry point and traffic controller for ALL SMS parsing.
//   Does not parse directly — routes each SMS to the correct
//   bank-specific parser, then runs deduplication and categorisation.
//
// PIPELINE (order is fixed — do not reorder):
//   1. OTPFilter          → Silent discard if OTP. No record kept.
//   2. SenderRouter       → Find the right bank parser by sender ID
//   3. Bank Parser        → Extract raw data into ParsedSMS struct
//   4. DeduplicationEngine → Classify: expense / transfer / income / EMI
//   5. MerchantClassifier  → Assign category, detect wallet / subscription
//   6. Transaction factory → Build the final @Model and return it
//
// ADDING A NEW BANK (zero changes to this file):
//   1. Create HDFCParser.swift conforming to BankSMSParser
//   2. Add its sender IDs to `senderMap` below
//   That's it. The pipeline picks it up automatically.
//
// RESULT TYPES:
//   .transaction    → Ready to store in SwiftData
//   .requiresInput  → Ambiguous (round amount to hybrid app) — show UI
//   .ignored        → OTP or deliberately skipped
//   .failed         → Parser error — log but never crash
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

// ── Bank Parser Protocol ───────────────────────────────────────────────────

/// Every bank-specific parser must conform to this.
/// Conformance = plug-in to the Artha SMS pipeline automatically.
protocol BankSMSParser {
    /// Sender IDs this parser handles (case-insensitive)
    static var senderIDs: [String] { get }

    /// Parse the SMS text. Returns nil if this parser can't handle it.
    static func parse(text: String, sender: String, receivedAt: Date) -> ParsedSMS?
}

// ── ParsedSMS — Raw Extraction Result ─────────────────────────────────────
// Intermediate struct produced by bank parsers.
// DeduplicationEngine and MerchantClassifier work on top of this.

struct ParsedSMS {
    let amount: Decimal
    let currencyCode: String          // "INR" for domestic; "USD" etc. for foreign
    let transactionDate: Date
    let merchantRaw: String           // Exact merchant string from SMS
    let recipientName: String?        // P2P UPI: the person's name
    let accountLast4: String?         // Account that was debited or credited
    let availableBalance: Decimal?    // Balance after transaction (loan outstanding etc.)
    let upiReferenceID: String?       // UPI transaction reference
    let isDebit: Bool                 // true = money leaving, false = money arriving
    let rawText: String               // Full original SMS (always stored for audit)
    let sender: String                // SMS sender ID
    let parserHint: ParserHint        // Bank parser's best guess about transaction nature

    /// Classification hints from the bank-specific parser.
    /// The DeduplicationEngine uses this alongside merchant intelligence
    /// to make the final call.
    enum ParserHint {
        case likelyCCExpense           // Looks like a CC purchase
        case likelyUPIDebit            // UPI outgoing from savings
        case likelyCCBillPayment       // Auto-pay / manual CC bill settlement
        case likelyWalletTopUp         // Debit to Paytm/PhonePe/Amazon Pay
        case likelyLoanEMI             // NACH debit toward loan account
        case likelyIncome              // Credit to savings
        case likelySubscription        // AutoPay / mandate debit
        case requiresUserConfirmation  // Round amount to hybrid app — ask user
        case unknown
    }
}

// ── Parse Result ───────────────────────────────────────────────────────────

enum SMSParseResult {
    /// Fully classified — ready to insert into SwiftData
    case transaction(Transaction)

    /// Ambiguous (e.g. round ₹500 to Swiggy) — show user a 1-tap question
    case requiresUserInput(ParsedSMS)

    /// OTP or intentionally skipped — discard silently
    case ignored(reason: String)

    /// Parser error — log to console but never crash the app
    case failed(reason: String)
}

// ── Master Parser ──────────────────────────────────────────────────────────

struct SMSParser {

    // ── Sender → Parser Routing Map ───────────────────────────────
    // Key: lowercase sender ID.
    // Value: the BankSMSParser type that handles it.
    //
    // TO ADD A NEW BANK: add its sender IDs here. Nothing else changes.

    private static let senderMap: [String: BankSMSParser.Type] = [

        // ICICI Bank — savings, UPI, credit cards
        "icicibk":     ICICIParser.self,
        "icicicb":     ICICIParser.self,
        "imobile":     ICICIParser.self,
        "icici":       ICICIParser.self,
        "vm-icici":    ICICIParser.self,

        // Bank of India — loan account (NACH EMI)
        "boi":         BOIParser.self,
        "vm-boiind":   BOIParser.self,
        "boiind":      BOIParser.self,

        // Pluxee / Sodexo — employer benefit card
        "pluxee":      PluxeeParser.self,
        "sodexo":      PluxeeParser.self,
        "vm-pluxee":   PluxeeParser.self,
        "vm-sodexo":   PluxeeParser.self,

        // Payment wallets (Tier 1 — have their own spend SMS)
        "paytm":       WalletParser.self,
        "paytmb":      WalletParser.self,
        "phonepe":     WalletParser.self,
        "amazonpay":   WalletParser.self,

        // ── Future banks — uncomment as needed ─────────────────────
        // "hdfcbk":   HDFCParser.self,
        // "sbiinb":   SBIParser.self,
        // "axisbk":   AxisParser.self,
        // "kotakbk":  KotakParser.self,
    ]

    // ── Main Entry Point ───────────────────────────────────────────

    /// Parse a raw SMS through the complete Artha pipeline.
    ///
    /// - Parameters:
    ///   - text:       Raw SMS body text
    ///   - sender:     SMS sender ID (e.g. "ICICIBK")
    ///   - receivedAt: When the SMS was received (defaults to now)
    /// - Returns:      SMSParseResult with the outcome
    static func parse(
        text: String,
        sender: String,
        receivedAt: Date = Date()
    ) -> SMSParseResult {

        // ── STEP 1: OTP Gate — ALWAYS FIRST, NO EXCEPTIONS ────────
        // An OTP message must be discarded before anything else runs.
        // Rationale: OTPs contain amounts but represent pending (not
        // confirmed) transactions. The actual debit SMS arrives later.
        guard !OTPFilter.isOTP(text) else {
            return .ignored(reason: "OTP message — discarded to prevent double counting")
        }

        // ── STEP 2: Route to the correct bank parser ───────────────
        let normalizedSender = sender.lowercased().trimmingCharacters(in: .whitespaces)

        guard let parserType = senderMap[normalizedSender] else {
            // Unknown sender: log it so we can add support later.
            // Do NOT crash or show an error to the user for this.
            return .failed(reason: "Unknown sender '\(sender)'. Add to SMSParser.senderMap to support.")
        }

        // ── STEP 3: Bank-specific extraction ──────────────────────
        guard let parsed = parserType.parse(text: text, sender: sender, receivedAt: receivedAt) else {
            return .failed(reason: "\(parserType) could not parse SMS from '\(sender)'.")
        }

        // ── STEP 4: Deduplication + Classification ─────────────────
        let classified = DeduplicationEngine.classify(parsed: parsed)

        // Ambiguous transactions (round amount to hybrid apps like Swiggy)
        // need a one-tap user confirmation before being stored.
        if case .ambiguous = classified {
            return .requiresUserInput(parsed)
        }

        guard case let .resolved(txType, txSubType) = classified else {
            return .failed(reason: "DeduplicationEngine returned unexpected state.")
        }

        // ── STEP 5: Category assignment ────────────────────────────
        let category = MerchantClassifier.categorise(
            merchantRaw: parsed.merchantRaw,
            transactionType: txType,
            amount: parsed.amount
        )

        // ── STEP 6: Build the Transaction model ────────────────────
        let transaction = Transaction(
            transactionDate: parsed.transactionDate,
            type:            txType,
            subType:         txSubType,
            category:        category,
            source:          .smsAutomatic,
            amount:          parsed.amount,
            currencyCode:    parsed.currencyCode,
            amountINR:       parsed.currencyCode == "INR" ? parsed.amount : nil,
            merchantName:    MerchantClassifier.cleanDisplayName(parsed.merchantRaw),
            merchantRaw:     parsed.merchantRaw,
            rawSMSText:      parsed.rawText,
            smsSender:       parsed.sender
        )

        transaction.payeeName        = parsed.recipientName
        transaction.upiReferenceID   = parsed.upiReferenceID
        transaction.needsReview      = parsed.parserHint == .requiresUserConfirmation

        return .transaction(transaction)
    }
}
