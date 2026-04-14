// ============================================================
// MerchantClassifier.swift
// Artha — Intelligence
//
// PURPOSE:
//   Two jobs:
//     1. Category assignment — maps a raw merchant string from
//        SMS to a human-readable category ("Food & Dining", "Travel")
//        using MerchantDB.json as the lookup source.
//
//     2. Display name cleaning — turns raw SMS merchant text
//        ("ZOMATO LTD", "AGODA.COM HOLID") into clean names
//        ("Zomato", "Agoda") for the transaction list.
//
// DESIGN DECISIONS:
//   - Uses MerchantDB.json via the MerchantDB helper (in-memory lookup).
//   - Unknown merchants get category "General" and needsReview=true.
//   - No network calls. No ML. 100% deterministic, 100% on-device.
//   - First-time unknown merchants are flagged; user can reclassify once.
//     That reclassification is persisted and auto-applied forever after.
//
// CATEGORY LIST (aligned with MerchantDB.json):
//   Food & Dining | Groceries | Travel | Shopping | Subscriptions
//   Health & Medical | Fuel | Utilities | Entertainment | Education
//   Wallet | People | Loan | Benefit | General
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct MerchantClassifier {

    // ── Default Category ───────────────────────────────────────────────────
    // Applied when the merchant is not in MerchantDB and has no user preference.
    private static let unknownCategory = "General"

    // ── Category Overrides by TransactionType ─────────────────────────────
    // Some types always map to a specific category regardless of merchant.
    private static let typeCategoryOverrides: [TransactionType: String] = [
        .ccBillPayment: "CC Payment",
        .loanEMI:       "Loan",
        .transfer:      "Transfer",
        .income:        "Income",
        .benefitIncome: "Benefit",
        .benefitSpend:  "Food & Dining",  // Pluxee = meal benefit; typically food
    ]

    // ── Main Categorisation Entry Point ───────────────────────────────────

    /// Returns the category string for storage in Transaction.category.
    static func categorise(
        merchantRaw: String,
        transactionType: TransactionType,
        amount: Decimal
    ) -> String {
        // Type-level overrides apply first — no merchant lookup needed
        if let override = typeCategoryOverrides[transactionType] {
            return override
        }

        // Subscription type: check MerchantDB for merchant-specific category
        // (Apple → "Subscriptions", Netflix → "Subscriptions", OpenAI → "Subscriptions")
        if transactionType == .subscription {
            return MerchantDB.lookup(keyword: merchantRaw)?.category ?? "Subscriptions"
        }

        // General case: look up by merchant keyword
        if let entry = MerchantDB.lookup(keyword: merchantRaw) {
            return entry.category
        }

        return unknownCategory
    }

    // ── Display Name Cleaning ──────────────────────────────────────────────

    /// Converts raw SMS merchant strings to clean display names.
    /// "ZOMATO LTD" → "Zomato",  "AGODA.COM HOLID" → "Agoda"
    static func cleanDisplayName(_ raw: String) -> String {
        let cleaned = raw.trimmingCharacters(in: .whitespaces)

        // If MerchantDB has a clean name, always use it
        if let entry = MerchantDB.lookup(keyword: cleaned) {
            return entry.displayName
        }

        // Otherwise: title-case the raw string and remove junk suffixes
        let junkSuffixes = [" LTD", " LIMITED", " PVT", " INC", " INDIA", " TECHNOLOGIES", " SERVICES", ".COM"]
        var result = cleaned
        for suffix in junkSuffixes {
            if result.uppercased().hasSuffix(suffix) {
                result = String(result.dropLast(suffix.count))
            }
        }

        // Title case: "AGODA.COM" → "Agoda.com"
        return result
            .lowercased()
            .capitalized
            .replacingOccurrences(of: ".com", with: ".com")
    }
}

// ── MerchantDB — In-Memory Lookup ─────────────────────────────────────────
// Loads MerchantDB.json once at startup. All lookups are O(n) over merchant
// count (currently ~20), which is negligible vs. any I/O cost.

struct MerchantDB {

    // Decoded representation of one entry in MerchantDB.json
    struct MerchantEntry: Decodable {
        let id: String
        let smsKeywords: [String]
        let displayName: String
        let category: String
        let subcategory: String?
        let sfSymbol: String?
        let tier: String
        let roundAmountIsTopup: Bool?
        let roundAmountThreshold: Int?
        let isSubscriptionPossible: Bool?
        let subscriptionName: String?
        let alwaysTransfer: Bool?
        let foreignCurrency: Bool?
        let note: String?
    }

    struct DBRoot: Decodable {
        let merchants: [MerchantEntry]
    }

    // ── Shared In-Memory Database ──────────────────────────────────────────
    // Loaded once from the bundle; never mutated at runtime.
    private static let allMerchants: [MerchantEntry] = {
        guard
            let url  = Bundle.main.url(forResource: "MerchantDB", withExtension: "json"),
            let data = try? Data(contentsOf: url),
            let root = try? JSONDecoder().decode(DBRoot.self, from: data)
        else {
            // MerchantDB missing = parser still works, just no enrichment
            return []
        }
        return root.merchants
    }()

    // ── Lookup ─────────────────────────────────────────────────────────────

    /// Find the first merchant entry whose smsKeywords appear in the raw text.
    /// Case-insensitive substring match — "AGODA.COM HOLID" matches "AGODA".
    static func lookup(keyword raw: String) -> MerchantEntry? {
        let upper = raw.uppercased()
        return allMerchants.first { entry in
            entry.smsKeywords.contains { keyword in
                upper.contains(keyword.uppercased())
            }
        }
    }

    /// Find entry by its merchant ID (e.g. "zomato", "paytm_wallet")
    static func lookupByID(_ id: String) -> MerchantEntry? {
        allMerchants.first { $0.id == id }
    }
}
