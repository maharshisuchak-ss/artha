// ============================================================
// ICICIParser.swift
// Artha — Parsers
//
// PURPOSE:
//   Parses all SMS messages sent by ICICI Bank senders.
//   Handles: savings account debits/credits, credit card spends
//   (INR and foreign currency), CC auto-pay, subscription mandates,
//   and UPI payments to people and merchants.
//
// ICICI SENDER IDs HANDLED:
//   ICICIBK  — savings account transactions
//   ICICICB  — credit card transactions
//   iMobile  — app-initiated transactions
//
// SUPPORTED SMS PATTERNS (with real examples from Maharshi's messages):
//
//   1. UPI Debit (savings → person or merchant):
//      "ICICI Bank Acct XX461 debited for Rs 20000.00 on 27-Sep-25;
//       GHUMAN HARDEEP credited. UPI:527087291769."
//
//   2. CC Spend (INR):
//      "Rs 7,828.84 spent on ICICI Bank Card XX4005 on 04-May-25
//       at AGODA.COM HOLID. Avl Lmt: Rs 6,07,728.85."
//
//   3. CC Spend (Foreign Currency):
//      "USD 23.60 spent using ICICI Bank Card XX4005 on 13-Aug-25
//       on OPENAI *CHATGPT. Avl Limit: INR 7,12,018.92."
//
//   4. CC Bill Auto-Pay:
//      "thank you for your payment of INR 33,815.65 towards ICICI
//       Bank Credit Card Account XX4818 through Auto Debit from
//       Account XX0461 on 03-May-25"
//
//   5. Subscription / AutoPay Mandate:
//      "Your account will be debited with Rs 1499.00 on 04-May-25
//       towards APPLE MEDIA SERVICES for AutoPay Create Mandate"
//
//   6. UPI Credit (incoming):
//      "Dear Customer, Acct XX461 is credited with Rs 120.00 on
//       25-Apr-25 from BHARGAV GOPALKA. UPI:548123190288-ICICI Bank."
//
// NOTE: OTP messages are already filtered by OTPFilter before this
//       parser is ever called. No OTP handling needed here.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct ICICIParser: BankSMSParser {

    static let senderIDs = ["icicibk", "icicicb", "imobile", "icici", "vm-icici"]

    // ── Regex Patterns ─────────────────────────────────────────────────────
    // Each pattern is named after the SMS type it matches.
    // Capture group names match the ParsedSMS field they populate.

    /// Pattern 1: UPI debit from savings (to person or merchant)
    /// Example: "ICICI Bank Acct XX461 debited for Rs 20000.00 on 27-Sep-25; GHUMAN HARDEEP credited."
    private static let upiDebitPattern = #"""
        ICICI\s+Bank\s+Acct\s+XX(?<account>\d{3,4})\s+debited\s+for\s+Rs\s+
        (?<amount>[\d,]+\.?\d*)\s+on\s+(?<date>[\d\-A-Za-z]+);\s*
        (?<recipient>.+?)\s+credited\.\s+UPI:(?<upiRef>\d+)
        """#

    /// Pattern 2: CC spend in Indian Rupees
    /// Example: "Rs 7,828.84 spent on ICICI Bank Card XX4005 on 04-May-25 at AGODA.COM HOLID."
    private static let ccSpendINRPattern = #"""
        Rs\s+(?<amount>[\d,]+\.?\d*)\s+spent\s+on\s+ICICI\s+Bank\s+Card\s+XX(?<card>\d{4})
        \s+on\s+(?<date>[\d\-A-Za-z]+)\s+at\s+(?<merchant>.+?)\.\s+Avl\s+Lmt
        """#

    /// Pattern 3: CC spend in foreign currency
    /// Example: "USD 23.60 spent using ICICI Bank Card XX4005 on 13-Aug-25 on OPENAI *CHATGPT."
    private static let ccSpendForeignPattern = #"""
        (?<currency>[A-Z]{3})\s+(?<amount>[\d,]+\.?\d*)\s+spent\s+using\s+ICICI\s+Bank\s+Card\s+
        XX(?<card>\d{4})\s+on\s+(?<date>[\d\-A-Za-z]+)\s+on\s+(?<merchant>.+?)\.\s+Avl\s+Limit
        """#

    /// Pattern 4: CC bill auto-payment from savings
    /// Example: "thank you for your payment of INR 33,815.65 towards ICICI Bank Credit Card Account XX4818..."
    private static let ccBillPaymentPattern = #"""
        payment\s+of\s+(?:INR|Rs\.?)\s+(?<amount>[\d,]+\.?\d*)\s+towards\s+ICICI\s+Bank\s+
        Credit\s+Card\s+Account\s+XX(?<card>\d{4})\s+through\s+Auto\s+Debit\s+from\s+
        Account\s+XX(?<sourceAccount>\d{4})\s+on\s+(?<date>[\d\-A-Za-z]+)
        """#

    /// Pattern 5: Subscription / AutoPay mandate debit
    /// Example: "Your account will be debited with Rs 1499.00 on 04-May-25 towards APPLE MEDIA SERVICES for AutoPay"
    private static let subscriptionPattern = #"""
        account\s+will\s+be\s+debited\s+with\s+Rs\s+(?<amount>[\d,]+\.?\d*)\s+on\s+
        (?<date>[\d\-A-Za-z]+)\s+towards\s+(?<merchant>.+?)\s+for\s+AutoPay
        """#

    /// Pattern 6: UPI credit (incoming money)
    /// Example: "Acct XX461 is credited with Rs 120.00 on 25-Apr-25 from BHARGAV GOPALKA. UPI:548123190288"
    private static let upiCreditPattern = #"""
        Acct\s+XX(?<account>\d{3,4})\s+is\s+credited\s+with\s+Rs\s+(?<amount>[\d,]+\.?\d*)
        \s+on\s+(?<date>[\d\-A-Za-z]+)\s+from\s+(?<sender>.+?)\.\s+UPI:(?<upiRef>[\d]+)
        """#

    // Pre-compiled regex objects (expensive to compile, so done once)
    private static let compiledPatterns: [(pattern: NSRegularExpression, type: PatternType)] = {
        let defs: [(String, PatternType)] = [
            (upiDebitPattern,       .upiDebit),
            (ccSpendINRPattern,     .ccSpendINR),
            (ccSpendForeignPattern, .ccSpendForeign),
            (ccBillPaymentPattern,  .ccBillPayment),
            (subscriptionPattern,   .subscription),
            (upiCreditPattern,      .upiCredit),
        ]
        return defs.compactMap { (raw, type) in
            guard let regex = try? NSRegularExpression(
                pattern: raw,
                options: [.caseInsensitive, .allowCommentsAndWhitespace, .dotMatchesLineSeparators]
            ) else { return nil }
            return (regex, type)
        }
    }()

    private enum PatternType {
        case upiDebit, ccSpendINR, ccSpendForeign, ccBillPayment, subscription, upiCredit
    }

    // ── BankSMSParser Conformance ──────────────────────────────────────────

    static func parse(text: String, sender: String, receivedAt: Date) -> ParsedSMS? {
        let range = NSRange(text.startIndex..., in: text)

        for (regex, patternType) in compiledPatterns {
            guard let match = regex.firstMatch(in: text, options: [], range: range) else { continue }

            switch patternType {
            case .upiDebit:
                return parseUPIDebit(text: text, match: match, sender: sender)

            case .ccSpendINR:
                return parseCCSpendINR(text: text, match: match, sender: sender)

            case .ccSpendForeign:
                return parseCCSpendForeign(text: text, match: match, sender: sender)

            case .ccBillPayment:
                return parseCCBillPayment(text: text, match: match, sender: sender)

            case .subscription:
                return parseSubscription(text: text, match: match, sender: sender)

            case .upiCredit:
                return parseUPICredit(text: text, match: match, sender: sender)
            }
        }

        return nil  // This parser can't handle this SMS
    }

    // ── Individual Pattern Parsers ─────────────────────────────────────────

    private static func parseUPIDebit(text: String, match: NSTextCheckingResult, sender: String) -> ParsedSMS? {
        guard
            let amount    = extractDecimal(from: text, match: match, group: "amount"),
            let recipient = extractString(from: text, match: match, group: "recipient"),
            let date      = extractDate(from: text, match: match, group: "date")
        else { return nil }

        let upiRef      = extractString(from: text, match: match, group: "upiRef")
        let accountLast4 = extractString(from: text, match: match, group: "account")

        // Determine if this UPI debit is to a wallet (Transfer) or a person/merchant (Expense)
        // The DeduplicationEngine will make the final call using MerchantDB.
        // Here we provide the hint based on known wallet recipient names.
        let hint: ParsedSMS.ParserHint = WalletRecipients.isWallet(recipient)
            ? .likelyWalletTopUp
            : .likelyUPIDebit

        return ParsedSMS(
            amount:          amount,
            currencyCode:    "INR",
            transactionDate: date,
            merchantRaw:     recipient,
            recipientName:   hint == .likelyUPIDebit ? recipient : nil,
            accountLast4:    accountLast4,
            availableBalance: nil,
            upiReferenceID:  upiRef,
            isDebit:         true,
            rawText:         text,
            sender:          sender,
            parserHint:      hint
        )
    }

    private static func parseCCSpendINR(text: String, match: NSTextCheckingResult, sender: String) -> ParsedSMS? {
        guard
            let amount   = extractDecimal(from: text, match: match, group: "amount"),
            let merchant = extractString(from: text, match: match, group: "merchant"),
            let date     = extractDate(from: text, match: match, group: "date")
        else { return nil }

        return ParsedSMS(
            amount:          amount,
            currencyCode:    "INR",
            transactionDate: date,
            merchantRaw:     merchant,
            recipientName:   nil,
            accountLast4:    extractString(from: text, match: match, group: "card"),
            availableBalance: nil,
            upiReferenceID:  nil,
            isDebit:         true,
            rawText:         text,
            sender:          sender,
            parserHint:      .likelyCCExpense
        )
    }

    private static func parseCCSpendForeign(text: String, match: NSTextCheckingResult, sender: String) -> ParsedSMS? {
        guard
            let amount   = extractDecimal(from: text, match: match, group: "amount"),
            let currency = extractString(from: text, match: match, group: "currency"),
            let merchant = extractString(from: text, match: match, group: "merchant"),
            let date     = extractDate(from: text, match: match, group: "date")
        else { return nil }

        return ParsedSMS(
            amount:          amount,
            currencyCode:    currency,   // e.g. "USD"
            transactionDate: date,
            merchantRaw:     merchant,
            recipientName:   nil,
            accountLast4:    extractString(from: text, match: match, group: "card"),
            availableBalance: nil,
            upiReferenceID:  nil,
            isDebit:         true,
            rawText:         text,
            sender:          sender,
            parserHint:      .likelyCCExpense
        )
    }

    private static func parseCCBillPayment(text: String, match: NSTextCheckingResult, sender: String) -> ParsedSMS? {
        guard
            let amount = extractDecimal(from: text, match: match, group: "amount"),
            let date   = extractDate(from: text, match: match, group: "date")
        else { return nil }

        let ccLast4     = extractString(from: text, match: match, group: "card") ?? ""
        let sourceLast4 = extractString(from: text, match: match, group: "sourceAccount") ?? ""

        return ParsedSMS(
            amount:          amount,
            currencyCode:    "INR",
            transactionDate: date,
            merchantRaw:     "ICICI CC XX\(ccLast4) Bill Payment",
            recipientName:   nil,
            accountLast4:    sourceLast4,       // savings account being debited
            availableBalance: nil,
            upiReferenceID:  nil,
            isDebit:         true,
            rawText:         text,
            sender:          sender,
            parserHint:      .likelyCCBillPayment
        )
    }

    private static func parseSubscription(text: String, match: NSTextCheckingResult, sender: String) -> ParsedSMS? {
        guard
            let amount   = extractDecimal(from: text, match: match, group: "amount"),
            let merchant = extractString(from: text, match: match, group: "merchant"),
            let date     = extractDate(from: text, match: match, group: "date")
        else { return nil }

        return ParsedSMS(
            amount:          amount,
            currencyCode:    "INR",
            transactionDate: date,
            merchantRaw:     merchant,
            recipientName:   nil,
            accountLast4:    nil,
            availableBalance: nil,
            upiReferenceID:  nil,
            isDebit:         true,
            rawText:         text,
            sender:          sender,
            parserHint:      .likelySubscription
        )
    }

    private static func parseUPICredit(text: String, match: NSTextCheckingResult, sender: String) -> ParsedSMS? {
        guard
            let amount  = extractDecimal(from: text, match: match, group: "amount"),
            let sender_ = extractString(from: text, match: match, group: "sender"),
            let date    = extractDate(from: text, match: match, group: "date")
        else { return nil }

        return ParsedSMS(
            amount:          amount,
            currencyCode:    "INR",
            transactionDate: date,
            merchantRaw:     sender_,
            recipientName:   sender_,   // The person who sent the money
            accountLast4:    extractString(from: text, match: match, group: "account"),
            availableBalance: nil,
            upiReferenceID:  extractString(from: text, match: match, group: "upiRef"),
            isDebit:         false,     // Money coming IN
            rawText:         text,
            sender:          sender,
            parserHint:      .likelyIncome
        )
    }

    // ── Extraction Helpers ─────────────────────────────────────────────────

    private static func extractString(from text: String, match: NSTextCheckingResult, group: String) -> String? {
        let range = match.range(withName: group)
        guard range.location != NSNotFound,
              let swiftRange = Range(range, in: text) else { return nil }
        return String(text[swiftRange]).trimmingCharacters(in: .whitespaces)
    }

    private static func extractDecimal(from text: String, match: NSTextCheckingResult, group: String) -> Decimal? {
        guard let raw = extractString(from: text, match: match, group: group) else { return nil }
        // Remove commas used as thousands separators: "7,828.84" → "7828.84"
        let cleaned = raw.replacingOccurrences(of: ",", with: "")
        return Decimal(string: cleaned)
    }

    private static func extractDate(from text: String, match: NSTextCheckingResult, group: String) -> Date? {
        guard let raw = extractString(from: text, match: match, group: group) else { return nil }
        return DateParser.parseICICI(raw)  // Handles "27-Sep-25", "04-May-25" etc.
    }
}

// ── Wallet Recipient Detection ─────────────────────────────────────────────
// Identifies Tier 1 wallet recipients in UPI debit SMS.
// When the UPI recipient is a wallet, the transaction is a Transfer.

private struct WalletRecipients {
    private static let known: Set<String> = [
        "paytm payments bank", "paytm", "phonepe", "phone pe",
        "amazon pay", "amazonpay", "freecharge", "mobikwik",
    ]

    static func isWallet(_ recipientName: String) -> Bool {
        let normalized = recipientName.lowercased()
        return known.contains(where: { normalized.contains($0) })
    }
}
