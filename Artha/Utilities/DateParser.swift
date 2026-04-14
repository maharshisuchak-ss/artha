// ============================================================
// DateParser.swift
// Artha — Utilities
//
// PURPOSE:
//   Central utility for parsing all date strings produced by Indian
//   bank SMS messages. Each bank uses a slightly different format;
//   this file is the single source of truth for all conversions.
//
// BANK DATE FORMATS HANDLED:
//   ICICI:  "27-Sep-25"   → dd-MMM-yy   (abbreviated month, 2-digit year)
//           "04-May-25"   → dd-MMM-yy
//           "13-Aug-25"   → dd-MMM-yy
//           "03-May-25"   → dd-MMM-yy
//   BOI:    "01-01-2026"  → dd-MM-yyyy  (numeric month, 4-digit year)
//   Pluxee: "13/04/2026"  → dd/MM/yyyy  (slash separator)
//   Wallet: "13-04-26"    → dd-MM-yy    (Paytm / PhonePe SMS format)
//
// DESIGN:
//   All formatters are pre-compiled as static properties.
//   Parsing tries each format in priority order (most common first).
//   On total failure, returns nil — callers decide what to do.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct DateParser {

    // ── Pre-Compiled Formatters ────────────────────────────────────────────
    // Static DateFormatters are expensive to create — compute once, reuse forever.

    /// ICICI savings and CC format: "27-Sep-25", "04-May-25"
    private static let iciciBankFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat  = "dd-MMM-yy"
        f.locale      = Locale(identifier: "en_IN")
        f.timeZone    = TimeZone(identifier: "Asia/Kolkata")
        return f
    }()

    /// BOI loan format: "01-01-2026"
    private static let boiFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat  = "dd-MM-yyyy"
        f.locale      = Locale(identifier: "en_IN")
        f.timeZone    = TimeZone(identifier: "Asia/Kolkata")
        return f
    }()

    /// Pluxee / Sodexo format: "13/04/2026"
    private static let pluxeeFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat  = "dd/MM/yyyy"
        f.locale      = Locale(identifier: "en_IN")
        f.timeZone    = TimeZone(identifier: "Asia/Kolkata")
        return f
    }()

    /// Wallet SMS short format: "13-04-26" (Paytm, PhonePe)
    private static let walletShortFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat  = "dd-MM-yy"
        f.locale      = Locale(identifier: "en_IN")
        f.timeZone    = TimeZone(identifier: "Asia/Kolkata")
        return f
    }()

    /// Generic ISO-like: "2026-04-13"
    private static let isoFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat  = "yyyy-MM-dd"
        f.locale      = Locale(identifier: "en_IN")
        f.timeZone    = TimeZone(identifier: "Asia/Kolkata")
        return f
    }()

    // ── Bank-Specific Entry Points ─────────────────────────────────────────
    // Each bank parser calls its own function so intent is always clear.

    /// Parse ICICI date strings: "27-Sep-25", "04-May-25"
    static func parseICICI(_ raw: String) -> Date? {
        iciciBankFormatter.date(from: raw.trimmingCharacters(in: .whitespaces))
    }

    /// Parse BOI date strings: "01-01-2026"
    static func parseBOI(_ raw: String) -> Date? {
        boiFormatter.date(from: raw.trimmingCharacters(in: .whitespaces))
    }

    /// Parse Pluxee date strings: "13/04/2026"
    static func parsePluxee(_ raw: String) -> Date? {
        pluxeeFormatter.date(from: raw.trimmingCharacters(in: .whitespaces))
    }

    /// Parse wallet SMS date strings: "13-04-26" (Paytm/PhonePe)
    static func parseWallet(_ raw: String) -> Date? {
        walletShortFormatter.date(from: raw.trimmingCharacters(in: .whitespaces))
    }

    // ── Generic Fallback ───────────────────────────────────────────────────

    /// Try every known format in sequence, return the first match.
    /// Use this only when the sender-specific format is unknown.
    static func parseAny(_ raw: String) -> Date? {
        let cleaned = raw.trimmingCharacters(in: .whitespaces)
        return iciciBankFormatter.date(from: cleaned)
            ?? boiFormatter.date(from: cleaned)
            ?? pluxeeFormatter.date(from: cleaned)
            ?? walletShortFormatter.date(from: cleaned)
            ?? isoFormatter.date(from: cleaned)
    }
}
