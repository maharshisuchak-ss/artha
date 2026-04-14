// ============================================================
// OTPFilter.swift
// Artha — Parsers
//
// PURPOSE:
//   First and highest-priority gate in Artha's SMS pipeline.
//   OTP messages are silently discarded before any bank parser
//   or deduplication logic ever sees the text.
//
// WHY THIS IS THE FIRST CHECK:
//   An OTP SMS contains an amount but represents a PENDING
//   transaction. The actual debit confirmation SMS arrives
//   separately after the OTP is used. Recording the OTP too
//   would double-count every CC purchase.
//
//   Real example from your SMS:
//     "670747 is OTP for txn of INR 511.00 at BLINKIT on ICICI CC"
//     → DISCARD. Do nothing.
//   Later SMS:
//     "Rs 511.00 spent on ICICI Bank Card XX4005 at BLINKIT"
//     → RECORD this. This is the confirmed transaction.
//
// GUARANTEE:
//   SMSParser calls OTPFilter.isOTP(text) BEFORE anything else.
//   If it returns true: message is dropped, nothing stored,
//   no notification shown, no review queue entry created.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation

struct OTPFilter {

    // ── Detection Patterns ─────────────────────────────────────────────────
    // Covers all major Indian bank OTP formats seen in the wild.
    // Ordered from most-specific to least-specific for reliability.

    private static let rawPatterns: [String] = [

        // ICICI, HDFC, Kotak: "{6digits} is OTP for txn of INR X at MERCHANT"
        #"^\d{4,8}\s+is\s+(your\s+)?(OTP|One\s*Time\s*Password)"#,

        // SBI, Axis: "OTP for your transaction is {6digits}"
        #"OTP\s+for\s+your\s+(transaction|txn|request)\s+is\s+\d{4,8}"#,

        // Generic: "Your OTP is {6digits}" / "The OTP is {6digits}"
        #"(Your|The)\s+OTP\s+(for.{0,40})is\s+\d{4,8}"#,

        // Amazon Pay, PhonePe: "Use {6digits} as OTP"
        #"Use\s+\d{4,8}\s+as\s+(your\s+)?OTP"#,

        // ICICI signature line: always present in ICICI OTPs
        #"OTPs are SECRET"#,

        // Broad safety catch: OTP keyword + secrecy warning in same message
        #"(OTP|One.Time.Password).{1,300}(never share|do not share|keep it secret|Bank NEVER asks)"#,

        // Alternate secrecy phrasing
        #"DO NOT (disclose|share|reveal).{0,100}OTP"#,
    ]

    // Compiled once at app start — not re-compiled per SMS.
    // NSRegularExpression compilation is expensive; caching it here
    // ensures minimal overhead even on rapid SMS ingestion.
    private static let compiledPatterns: [NSRegularExpression] = {
        rawPatterns.compactMap { pattern in
            try? NSRegularExpression(
                pattern: pattern,
                options: [.caseInsensitive, .dotMatchesLineSeparators]
            )
        }
    }()

    // ── Public API ─────────────────────────────────────────────────────────

    /// Returns true if the SMS text is an OTP message and should be discarded.
    ///
    /// This is the ONLY method that needs to be called externally.
    /// Usage in SMSParser:
    ///   guard !OTPFilter.isOTP(text) else { return .ignored(reason: "OTP") }
    ///
    /// - Parameter text: Raw SMS body
    /// - Returns: true → discard. false → continue parsing.
    static func isOTP(_ text: String) -> Bool {
        let range = NSRange(text.startIndex..., in: text)
        return compiledPatterns.contains { regex in
            regex.firstMatch(in: text, options: [], range: range) != nil
        }
    }

    /// Debug helper: returns which pattern matched and why.
    /// Only used in debug builds and the "SMS Review" dev screen.
    static func matchReason(for text: String) -> String? {
        let range = NSRange(text.startIndex..., in: text)
        for (index, regex) in compiledPatterns.enumerated() {
            if regex.firstMatch(in: text, options: [], range: range) != nil {
                return "OTP pattern #\(index + 1) matched: \(rawPatterns[index])"
            }
        }
        return nil
    }
}
