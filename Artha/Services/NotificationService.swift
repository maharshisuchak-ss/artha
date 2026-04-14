// ============================================================
// NotificationService.swift
// Artha — Services
//
// PURPOSE:
//   Schedules and manages all local push notifications for Artha.
//   Currently handles: CC payment due date reminders.
//   Future: monthly backup reminders, loan milestone alerts.
//
// NOTIFICATION STRATEGY:
//   Only cards with autoPayStatus != .confirmed get reminders.
//   Auto-pay cards (ICICI XX4818) get a gentle FYI notification
//   confirming auto-pay ran — not an urgent reminder.
//
//   Reminder schedule for NON-auto-pay cards:
//     T-7 days:  "₹XX due in 7 days — don't forget"     (low urgency)
//     T-3 days:  "₹XX due in 3 days — pay now"           (medium urgency)
//     T-1 day:   "₹XX due TOMORROW — urgent"             (high urgency)
//     T-0:       "Payment due TODAY"                      (critical)
//
//   Auto-pay confirmation (XX4818):
//     After due date + 1 day: "Auto-pay of ₹XX confirmed for XX4818"
//     Only shown if the matching ccBillPayment Transaction arrived.
//
// IMPLEMENTATION:
//   All notifications are LOCAL (UNUserNotificationCenter).
//   No server. No push tokens. Fully private.
//   Notifications are re-scheduled every time the app enters foreground.
//
// PERMISSION:
//   Artha requests notification permission during onboarding (Step 4).
//   If denied: app still works, due dates shown in-app banner only.
//
// LAST UPDATED: April 2026
// ============================================================

import Foundation
import UserNotifications

// ── Notification Identifiers ────────────────────────────────────────────────
// Stable prefix-based IDs let us cancel and reschedule without orphan notifications.

private enum NotificationID {
    static func ccReminder(cardID: UUID, daysBefore: Int) -> String {
        "artha.cc.reminder.\(cardID.uuidString).d\(daysBefore)"
    }
    static func ccAutoPayConfirmation(cardID: UUID) -> String {
        "artha.cc.autopay.confirm.\(cardID.uuidString)"
    }
    static func backupReminder() -> String {
        "artha.backup.monthly"
    }
}

// ── Reminder Trigger Days ───────────────────────────────────────────────────

private let reminderDaysBefore = [7, 3, 1, 0]  // T-7, T-3, T-1, due-day itself

// ── Notification Service ────────────────────────────────────────────────────

final class NotificationService {

    static let shared = NotificationService()
    private init() {}

    private let center = UNUserNotificationCenter.current()

    // ── Permission Request ─────────────────────────────────────────────────

    /// Call during onboarding. Completion is called on main thread.
    func requestPermission(completion: @escaping (Bool) -> Void) {
        center.requestAuthorization(options: [.alert, .badge, .sound]) { granted, _ in
            DispatchQueue.main.async { completion(granted) }
        }
    }

    /// Check current permission status without prompting.
    func checkPermissionStatus(completion: @escaping (UNAuthorizationStatus) -> Void) {
        center.getNotificationSettings { settings in
            DispatchQueue.main.async { completion(settings.authorizationStatus) }
        }
    }

    // ── CC Due Date Reminders ──────────────────────────────────────────────

    /// Schedule all CC reminders for a given card.
    /// Call this:
    ///   - After the user configures a card in settings
    ///   - Every time the app comes to foreground (reschedules ensure accuracy)
    func scheduleCCReminders(for card: CreditCard) {
        // Remove stale reminders for this card before rescheduling
        cancelCCReminders(for: card.id)

        guard card.isActive, let dueDate = card.nextDueDate else { return }

        // Auto-pay cards: no urgent reminders — just a calm FYI (handled by SMS parse)
        guard card.autoPayStatus.requiresReminder else { return }

        let outstanding = card.currentOutstanding
        guard outstanding > 0 else { return }   // Nothing owed, no need to remind

        for daysBefore in reminderDaysBefore {
            guard let triggerDate = Calendar.current.date(byAdding: .day, value: -daysBefore, to: dueDate) else { continue }

            // Don't schedule reminders for dates already in the past
            guard triggerDate > Date() else { continue }

            let content         = UNMutableNotificationContent()
            content.categoryIdentifier = "CC_PAYMENT"
            content.sound       = daysBefore == 0 ? .defaultCritical : .default
            content.badge       = 1

            switch daysBefore {
            case 7:
                content.title = "\(card.maskedNumber) — Due in 7 Days"
                content.body  = "\(outstanding.inrFormatted) due on \(dueDate.arthaShort). Pay before it's overdue."
                content.interruptionLevel = .passive

            case 3:
                content.title = "\(card.maskedNumber) — Due in 3 Days"
                content.body  = "\(outstanding.inrFormatted) due \(dueDate.arthaShort). Tap to pay now."
                content.interruptionLevel = .active

            case 1:
                content.title = "⚠️ \(card.maskedNumber) — Due Tomorrow"
                content.body  = "Pay \(outstanding.inrFormatted) before tomorrow to avoid charges."
                content.interruptionLevel = .timeSensitive

            case 0:
                content.title = "🔴 \(card.maskedNumber) — Due TODAY"
                content.body  = "\(outstanding.inrFormatted) is due today. Pay now to avoid interest."
                content.interruptionLevel = .critical

            default:
                continue
            }

            // Use calendar trigger so it fires at 9 AM on the target date
            var triggerComponents   = Calendar.current.dateComponents([.year, .month, .day], from: triggerDate)
            triggerComponents.hour  = 9
            triggerComponents.minute = 0
            let trigger             = UNCalendarNotificationTrigger(dateMatching: triggerComponents, repeats: false)

            let request = UNNotificationRequest(
                identifier: NotificationID.ccReminder(cardID: card.id, daysBefore: daysBefore),
                content:    content,
                trigger:    trigger
            )

            center.add(request)  // Fire-and-forget; errors logged by system
        }
    }

    /// Cancel all pending reminders for a specific card (e.g. after payment confirmed).
    func cancelCCReminders(for cardID: UUID) {
        let ids = reminderDaysBefore.map { NotificationID.ccReminder(cardID: cardID, daysBefore: $0) }
        center.removePendingNotificationRequests(withIdentifiers: ids)
    }

    /// Reschedule reminders for ALL active CC cards.
    /// Call this every time the app enters foreground.
    func rescheduleAllCCReminders(cards: [CreditCard]) {
        for card in cards where card.isActive {
            scheduleCCReminders(for: card)
        }
    }

    // ── Auto-Pay Confirmation ──────────────────────────────────────────────

    /// Schedule a "auto-pay ran" confirmation notification for info-only cards.
    /// This fires the day AFTER the due date if we detected the payment in SMS.
    func scheduleAutoPayConfirmation(for card: CreditCard, amount: Decimal) {
        guard card.autoPayStatus == .confirmed, let dueDate = card.nextDueDate else { return }

        guard let confirmDate = Calendar.current.date(byAdding: .day, value: 1, to: dueDate) else { return }
        guard confirmDate > Date() else { return }

        let content         = UNMutableNotificationContent()
        content.title       = "✅ Auto-Pay Confirmed — \(card.maskedNumber)"
        content.body        = "\(amount.inrFormatted) debited automatically. No action needed."
        content.sound       = .default
        content.interruptionLevel = .passive

        var comps       = Calendar.current.dateComponents([.year, .month, .day], from: confirmDate)
        comps.hour      = 10
        comps.minute    = 0
        let trigger     = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)

        let request = UNNotificationRequest(
            identifier: NotificationID.ccAutoPayConfirmation(cardID: card.id),
            content:    content,
            trigger:    trigger
        )
        center.add(request)
    }

    // ── Monthly Backup Reminder ────────────────────────────────────────────

    /// Schedule a monthly reminder to back up Artha data to Google Drive.
    /// Only shown if the user hasn't backed up in > 30 days.
    func scheduleMonthlyBackupReminder() {
        // Cancel any existing backup reminder before rescheduling
        center.removePendingNotificationRequests(withIdentifiers: [NotificationID.backupReminder()])

        let content         = UNMutableNotificationContent()
        content.title       = "Artha Backup Due"
        content.body        = "Your last backup was over a month ago. Tap to back up to Google Drive."
        content.sound       = .default
        content.interruptionLevel = .passive

        // Trigger: 30 days from now at 11 AM
        var comps   = Calendar.current.dateComponents([.year, .month, .day, .hour, .minute], from: Date())
        comps.day   = (comps.day ?? 1) + 30
        comps.hour  = 11
        comps.minute = 0

        let trigger = UNCalendarNotificationTrigger(dateMatching: comps, repeats: false)

        let request = UNNotificationRequest(
            identifier: NotificationID.backupReminder(),
            content:    content,
            trigger:    trigger
        )
        center.add(request)
    }
}

// arthaShort and inrFormatted are defined globally in AppTypography.swift —
// no local redeclaration needed here.
