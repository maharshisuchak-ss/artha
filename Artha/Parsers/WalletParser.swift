// ============================================================
// WalletParser.swift
// Artha — Parsers
//
// PURPOSE:
//   Parses SMS messages from Tier 1 payment wallets:
//   Paytm, PhonePe, and Amazon Pay.
//
//   These wallets have their OWN spend SMS (unlike hybrid apps
//   such as Swiggy/Uber which don't send spend alerts for wallet spends).
//   That means: when money is spent from a wallet, the wallet itself
//   sends an SMS — Artha can record it as a real expense.
//
// THE DEDUPLICATION FLOW FOR WALLET SPENDING:
//   Step 1 — Top-up:    "ICICI debited ₹2000 to PhonePe"
//             → ICICIParser → hint: likelyWalletTopUp → TransactionType.transfer
//   Step 2 — Spend:     "PhonePe: ₹320 paid to ZOMATO"
//             → WalletParser → hint: likelyCCExpense → TransactionType.expense
//   Result: ₹2000 top-up is NOT an expense.  ₹320 spend IS an expense.  ✓
//
// TYPICAL SMS FORMATS:
//   Paytm:  "Payment of Rs. 320.00 to ZOMATO via Paytm. Avl Bal: Rs. 1680.00"
//           "You have paid Rs 500 to SWIGGY via Paytm."
//
//   PhonePe: "Rs.180 debited from PhonePe Wallet to BLINKIT on 13-Apr-26. Ref:12345"
//            "Payment of Rs.95 done to RAPIDO from your PhonePe Wallet."
//
//   Amazon Pay: "Rs. 249 paid to AMAZON via Amazon Pay. Bal: Rs. 751"
//               "Amazon Pay: Rs.149 debited for PRIME subscription."
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct WalletParser: BankSMSParser {

    static let senderIDs = ["paytm", "paytmb", "vm-paytm", "phonepe", "vm-phonepe", "amazonpay", "vm-amazonpay", "amznpay"]

    // ── Paytm Spend Pattern ────────────────────────────────────────────────
    private static let paytmSpendPattern = #"""
        (?:Payment\s+of\s+|You\s+have\s+paid\s+|Paid\s+)
        (?:Rs\.?|INR)\s*(?<amount>[\d,]+\.?\d*)\s+
        (?:to|for)\s+(?<merchant>[A-Z0-9 \.\&\-\']{2,40?})
        (?:\s+via\s+Paytm|\s+on\s+|\s*\.|\s*$)
        (?:.*?(?:Avl\s+Bal|Bal)\s*:\s*Rs\.?\s*(?<balance>[\d,]+\.?\d*))?
        """#

    // ── PhonePe Spend Pattern ──────────────────────────────────────────────
    private static let phonepeSpendPattern = #"""
        (?:Rs\.?|INR)\s*\.?\s*(?<amount>[\d,]+\.?\d*)\s+
        (?:debited\s+from\s+PhonePe\s+Wallet\s+to\s+|paid\s+to\s+|done\s+to\s+)
        (?<merchant>[A-Z0-9 \.\&\-\']{2,40?})
        (?:\s+on\s+(?<date>[\d\-A-Za-z]+))?
        (?:.*?Ref\s*:?\s*(?<ref>\d+))?
        """#

    // ── Amazon Pay Spend Pattern ───────────────────────────────────────────
    private static let amazonPaySpendPattern = #"""
        (?:Rs\.?|INR)\s*\.?\s*(?<amount>[\d,]+\.?\d*)\s+
        (?:paid\s+to\s+|debited\s+for\s+)
        (?<merchant>[A-Z0-9 \.\&\-\']{2,40?})
        (?:\s+via\s+Amazon\s+Pay|\s+subscription|\s*\.|\s*$)
        (?:.*?(?:Bal)\s*:\s*Rs\.?\s*(?<balance>[\d,]+\.?\d*))?
        """#

    // ── Generic Wallet Debit (fallback) ───────────────────────────────────
    /// Catches edge-case wallet SMS formats that don't match the above
    private static let genericWalletDebitPattern = #"""
        (?:Rs\.?|INR)\s*\.?\s*(?<amount>[\d,]+\.?\d*)\s+
        (?:debited|paid|deducted)\s+
        (?:from\s+(?:your\s+)?(?:Paytm|PhonePe|Amazon\s+Pay))?
        """#

    private static let compiledPatterns: [(regex: NSRegularExpression, walletName: String)] = {
        let defs: [(String, String)] = [
            (paytmSpendPattern,      "Paytm"),
            (phonepeSpendPattern,    "PhonePe"),
            (amazonPaySpendPattern,  "Amazon Pay"),
            (genericWalletDebitPattern, "Wallet"),
        ]
        return defs.compactMap { (raw, name) in
            guard let regex = try? NSRegularExpression(
                pattern: raw,
                options: [.caseInsensitive, .allowCommentsAndWhitespace]
            ) else { return nil }
            return (regex, name)
        }
    }()

    // ── Wallet Source Detection ────────────────────────────────────────────
    // Determines which wallet sent the SMS based on sender ID or body keywords.
    private static func walletSource(sender: String, text: String) -> String {
        let s = sender.lowercased()
        if s.contains("paytm")   { return "Paytm" }
        if s.contains("phonepe") { return "PhonePe" }
        if s.contains("amazon")  { return "Amazon Pay" }

        // Fallback: check message body
        let t = text.lowercased()
        if t.contains("paytm")   { return "Paytm" }
        if t.contains("phonepe") { return "PhonePe" }
        if t.contains("amazon pay") { return "Amazon Pay" }
        return "Wallet"
    }

    // ── BankSMSParser Conformance ──────────────────────────────────────────

    static func parse(text: String, sender: String, receivedAt: Date) -> ParsedSMS? {
        let range  = NSRange(text.startIndex..., in: text)
        let wallet = walletSource(sender: sender, text: text)

        // Ignore top-up confirmation SMS ("₹2000 added to your Paytm wallet")
        // These are handled by ICICIParser as wallet top-up Transfers.
        let lower = text.lowercased()
        let isTopupConfirmation = (lower.contains("added to") || lower.contains("recharged") || lower.contains("loaded"))
            && !lower.contains("paid") && !lower.contains("debited for")
        if isTopupConfirmation { return nil }

        for (regex, _) in compiledPatterns {
            guard let match = regex.firstMatch(in: text, options: [], range: range) else { continue }

            guard let amount = extractDecimal(text: text, match: match, group: "amount") else { continue }

            // Merchant name from SMS (or fallback to wallet name)
            let merchantRaw = extractString(text: text, match: match, group: "merchant")
                .map { $0.trimmingCharacters(in: .whitespaces) }
                ?? "\(wallet) Payment"

            let balanceStr = extractString(text: text, match: match, group: "balance")
            let refID      = extractString(text: text, match: match, group: "ref")

            let availableBalance: Decimal? = balanceStr.flatMap {
                Decimal(string: $0.replacingOccurrences(of: ",", with: ""))
            }

            // Date from SMS if present; fallback to received time
            let txDate: Date
            if let rawDate = extractString(text: text, match: match, group: "date") {
                txDate = DateParser.parseWallet(rawDate) ?? DateParser.parseICICI(rawDate) ?? receivedAt
            } else {
                txDate = receivedAt
            }

            return ParsedSMS(
                amount:           amount,
                currencyCode:     "INR",
                transactionDate:  txDate,
                merchantRaw:      merchantRaw,
                recipientName:    nil,
                accountLast4:     nil,               // Wallet SMS rarely shows last 4
                availableBalance: availableBalance,
                upiReferenceID:   refID,
                isDebit:          true,              // Wallet SMS in this parser = always a spend
                rawText:          text,
                sender:           sender,
                parserHint:       .likelyUPIDebit    // DeduplicationEngine will confirm as .expense
            )
        }

        return nil  // Not a recognized wallet spend SMS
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
