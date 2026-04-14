// ============================================================
// BOIParser.swift
// Artha — Parsers
//
// PURPOSE:
//   Parses SMS messages from Bank of India (BOI).
//   Primary use case: loan EMI tracking via NACH debit alerts.
//
// LOAN ACCOUNT CONTEXT:
//   Maharshi's BOI account (XXXX0009) is a loan account.
//   The "Avl Bal" in BOI SMS shows a NEGATIVE number = outstanding
//   loan principal remaining (e.g. -6427623.29 = ₹64.27L outstanding).
//   A "Credited (NACH DR OW)" message means an EMI was received
//   by the loan account — reducing the outstanding balance.
//
// REAL SMS EXAMPLES FROM MAHARSHI:
//   "BOI - Rs 15810.00 has been Credited (NACH DR OW) in your
//    account XXXX0009 on 01-01-2026. Avl Bal -6427623.29"
//
//   "BOI - Rs 36891.00 has been Credited (NACH DR OW) in your
//    account XXXX0009 on 01-01-2026. Avl Bal -6443433.29"
//
// CLASSIFICATION:
//   All NACH DR OW messages → TransactionType.loanEMI
//   These do NOT count as expenses. They reduce loan liability.
//   The outstanding balance is extracted and stored for the
//   loan tracker display.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct BOIParser: BankSMSParser {

    static let senderIDs = ["boi", "vm-boiind", "boiind"]

    // ── Pattern: NACH EMI Credit to Loan Account ───────────────────────────
    /// "BOI - Rs 15810.00 has been Credited (NACH DR OW) in your account XXXX0009 on 01-01-2026. Avl Bal -6427623.29"
    private static let nachEMIPattern = #"""
        BOI\s*-\s*Rs\s+(?<amount>[\d,]+\.?\d*)\s+has\s+been\s+Credited\s+
        \(NACH\s+DR\s+OW\)\s+in\s+your\s+account\s+XXXX(?<account>\d{4})\s+on\s+
        (?<date>[\d\-]+)\.\s*Avl\s+Bal\s+(?<balance>-?[\d,]+\.?\d*)
        """#

    // ── Pattern: Generic BOI Credit (savings account) ──────────────────────
    /// Catches non-loan BOI credit messages if the user has a BOI savings account
    private static let genericCreditPattern = #"""
        BOI\s*-\s*Rs\s+(?<amount>[\d,]+\.?\d*)\s+has\s+been\s+Credited\s+
        in\s+your\s+account\s+XXXX(?<account>\d{4})\s+on\s+(?<date>[\d\-]+)
        """#

    private static let compiledPatterns: [(regex: NSRegularExpression, isLoanEMI: Bool)] = {
        let defs: [(String, Bool)] = [
            (nachEMIPattern,      true),   // Loan EMI — classified first
            (genericCreditPattern, false), // Generic credit — income
        ]
        return defs.compactMap { (raw, isLoan) in
            guard let regex = try? NSRegularExpression(
                pattern: raw,
                options: [.caseInsensitive, .allowCommentsAndWhitespace]
            ) else { return nil }
            return (regex, isLoan)
        }
    }()

    // ── BankSMSParser Conformance ──────────────────────────────────────────

    static func parse(text: String, sender: String, receivedAt: Date) -> ParsedSMS? {
        let range = NSRange(text.startIndex..., in: text)

        for (regex, isLoanEMI) in compiledPatterns {
            guard let match = regex.firstMatch(in: text, options: [], range: range) else { continue }

            guard
                let amount = extractDecimal(text: text, match: match, group: "amount"),
                let date   = extractDate(text: text, match: match, group: "date")
            else { continue }

            let accountLast4    = extractString(text: text, match: match, group: "account")
            let balanceString   = extractString(text: text, match: match, group: "balance")

            // Convert balance string to Decimal (may be negative for loan outstanding)
            let availableBalance: Decimal? = balanceString.flatMap {
                Decimal(string: $0.replacingOccurrences(of: ",", with: ""))
            }

            // For loan accounts, the "available balance" is the outstanding principal
            // (shown as a negative number in BOI SMS)
            let merchantName = isLoanEMI
                ? "BOI Loan EMI"
                : "BOI Account Credit"

            return ParsedSMS(
                amount:          amount,
                currencyCode:    "INR",
                transactionDate: date,
                merchantRaw:     merchantName,
                recipientName:   nil,
                accountLast4:    accountLast4,
                availableBalance: availableBalance,  // Loan outstanding (negative value)
                upiReferenceID:  nil,
                isDebit:         false,              // Credit to loan account
                rawText:         text,
                sender:          sender,
                parserHint:      isLoanEMI ? .likelyLoanEMI : .likelyIncome
            )
        }

        return nil  // SMS not recognised by BOI parser
    }

    // ── Extraction Helpers ─────────────────────────────────────────────────

    private static func extractString(text: String, match: NSTextCheckingResult, group: String) -> String? {
        let r = match.range(withName: group)
        guard r.location != NSNotFound, let range = Range(r, in: text) else { return nil }
        return String(text[range]).trimmingCharacters(in: .whitespaces)
    }

    private static func extractDecimal(text: String, match: NSTextCheckingResult, group: String) -> Decimal? {
        guard let raw = extractString(text: text, match: match, group: group) else { return nil }
        return Decimal(string: raw.replacingOccurrences(of: ",", with: ""))
    }

    private static func extractDate(text: String, match: NSTextCheckingResult, group: String) -> Date? {
        guard let raw = extractString(text: text, match: match, group: group) else { return nil }
        return DateParser.parseBOI(raw)  // Handles "01-01-2026" format
    }
}
