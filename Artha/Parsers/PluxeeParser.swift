// ============================================================
// PluxeeParser.swift
// Artha — Parsers
//
// PURPOSE:
//   Parses SMS messages from Pluxee (formerly Sodexo) benefit cards.
//   Two distinct event types:
//     1. LOAD   — Employer credits benefit allowance → benefitIncome
//     2. SPEND  — Employee uses card at food merchant → benefitSpend
//
// PLUXEE SMS PATTERNS (typical Indian format):
//   Load:  "Dear Customer, INR 2500.00 has been loaded to your
//            Pluxee Meal Card XXXX1234 on 01/04/2026. Avl Bal: INR 2500.00"
//
//   Spend: "Dear Customer, INR 180.00 has been debited from your
//            Pluxee Meal Card XXXX1234 on 13/04/2026 at FASSOS.
//            Avl Bal: INR 2320.00"
//
//   Low Balance: "Your Pluxee card balance is INR 50.00. Recharge soon."
//            → Not a transaction, ignored.
//
// CLASSIFICATION:
//   Load event  → parserHint: .likelyIncome (benefitIncome)
//   Spend event → parserHint: .likelyCCExpense (benefitSpend via DeduplicationEngine)
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct PluxeeParser: BankSMSParser {

    static let senderIDs = ["pluxee", "sodexo", "vm-pluxee", "vm-sodexo", "pluxee-in"]

    // ── Pattern: Employer loads benefit allowance ──────────────────────────
    /// "INR 2500.00 has been loaded to your Pluxee Meal Card XXXX1234 on 01/04/2026. Avl Bal: INR 2500.00"
    private static let loadPattern = #"""
        (?:INR|Rs\.?)\s*(?<amount>[\d,]+\.?\d*)\s+has\s+been\s+loaded\s+to\s+your\s+
        (?:Pluxee|Sodexo)[^X]*XXXX(?<card>\d{4})
        (?:.*?on\s+(?<date>[\d/\-]+))?
        (?:.*?(?:Avl\s+Bal|Available\s+Balance)\s*:?\s*(?:INR|Rs\.?)?\s*(?<balance>[\d,]+\.?\d*))?
        """#

    // ── Pattern: Employee spends from card at a merchant ──────────────────
    /// "INR 180.00 has been debited from your Pluxee Meal Card XXXX1234 on 13/04/2026 at FASSOS."
    private static let spendPattern = #"""
        (?:INR|Rs\.?)\s*(?<amount>[\d,]+\.?\d*)\s+has\s+been\s+debited\s+from\s+your\s+
        (?:Pluxee|Sodexo)[^X]*XXXX(?<card>\d{4})\s+
        (?:on\s+(?<date>[\d/\-]+)\s+)?
        at\s+(?<merchant>[A-Z0-9 \.\&\-\']{2,40})
        (?:\.|\s+Avl|\s+Available|\s*$)
        """#

    // ── Pattern: Generic debit (no merchant name in SMS) ──────────────────
    /// Fallback for spend SMS that omit "at <merchant>"
    private static let genericDebitPattern = #"""
        (?:INR|Rs\.?)\s*(?<amount>[\d,]+\.?\d*)\s+has\s+been\s+debited\s+from\s+your\s+
        (?:Pluxee|Sodexo)[^X]*XXXX(?<card>\d{4})
        """#

    private static let compiledPatterns: [(regex: NSRegularExpression, isLoad: Bool, hasMerchant: Bool)] = {
        let defs: [(String, Bool, Bool)] = [
            (loadPattern,         true,  false),   // Load: benefitIncome
            (spendPattern,        false, true),    // Spend with merchant name
            (genericDebitPattern, false, false),   // Spend without merchant name
        ]
        return defs.compactMap { (raw, isLoad, hasMerchant) in
            guard let regex = try? NSRegularExpression(
                pattern: raw,
                options: [.caseInsensitive, .allowCommentsAndWhitespace]
            ) else { return nil }
            return (regex, isLoad, hasMerchant)
        }
    }()

    // ── BankSMSParser Conformance ──────────────────────────────────────────

    static func parse(text: String, sender: String, receivedAt: Date) -> ParsedSMS? {
        let range = NSRange(text.startIndex..., in: text)

        // Ignore low-balance alerts — they contain no transaction data
        if text.lowercased().contains("balance is") && !text.lowercased().contains("debited") && !text.lowercased().contains("loaded") {
            return nil
        }

        for (regex, isLoad, hasMerchant) in compiledPatterns {
            guard let match = regex.firstMatch(in: text, options: [], range: range) else { continue }

            guard let amount = extractDecimal(text: text, match: match, group: "amount") else { continue }

            // Date parsing: try extracting from SMS; fall back to receivedAt
            let txDate: Date
            if let rawDate = extractString(text: text, match: match, group: "date") {
                txDate = DateParser.parsePluxee(rawDate) ?? receivedAt
            } else {
                txDate = receivedAt
            }

            let cardLast4       = extractString(text: text, match: match, group: "card")
            let balanceStr      = extractString(text: text, match: match, group: "balance")
            let merchantRaw     = hasMerchant
                ? (extractString(text: text, match: match, group: "merchant")?.trimmingCharacters(in: .whitespaces) ?? "Pluxee")
                : (isLoad ? "Pluxee Load" : "Pluxee Spend")

            let availableBalance: Decimal? = balanceStr.flatMap {
                Decimal(string: $0.replacingOccurrences(of: ",", with: ""))
            }

            return ParsedSMS(
                amount:           amount,
                currencyCode:     "INR",
                transactionDate:  txDate,
                merchantRaw:      merchantRaw,
                recipientName:    nil,
                accountLast4:     cardLast4,
                availableBalance: availableBalance,
                upiReferenceID:   nil,
                isDebit:          !isLoad,   // Load = credit; Spend = debit
                rawText:          text,
                sender:           sender,
                parserHint:       isLoad ? .likelyIncome : .likelyCCExpense
                // DeduplicationEngine turns .likelyCCExpense → .benefitSpend
                // when it sees the sender is Pluxee (benefit card tier)
            )
        }

        return nil  // Not a recognized Pluxee transaction SMS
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
}
