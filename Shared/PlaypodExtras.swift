import SwiftUI

// MARK: - Shared models for the parent/kid features (both apps)
//
// Everything here travels inside `KidSnapshot.extras` (kid → parent) or a
// `ParentAction` (parent → kid) through the sync layer in Shared/PlaypodSync.

/// Downtime / bedtime for one weekday (1 = Sunday … 7 = Saturday), minutes after midnight.
/// `end` earlier than `start` means it runs past midnight.
struct DowntimeSlot: Codable, Equatable, Identifiable, Sendable {
    var weekday: Int
    var enabled: Bool
    var start: Int
    var end: Int

    var id: Int { weekday }

    static let weekdayNames = ["Sun", "Mon", "Tue", "Wed", "Thu", "Fri", "Sat"]
    var dayName: String { Self.weekdayNames[max(0, min(6, weekday - 1))] }

    static func defaults() -> [DowntimeSlot] {
        (1...7).map { DowntimeSlot(weekday: $0, enabled: false, start: 20 * 60, end: 7 * 60) }
    }

    /// True when `date` falls inside any enabled slot (yesterday's overnight slot included).
    static func isActive(_ slots: [DowntimeSlot], at date: Date = Date(), calendar: Calendar = .current) -> Bool {
        let weekday = calendar.component(.weekday, from: date)
        let minute = calendar.component(.hour, from: date) * 60 + calendar.component(.minute, from: date)
        let yesterday = weekday == 1 ? 7 : weekday - 1
        for s in slots where s.enabled {
            if s.start == s.end { continue }
            if s.start < s.end {
                if s.weekday == weekday && minute >= s.start && minute < s.end { return true }
            } else {
                if s.weekday == weekday && minute >= s.start { return true }
                if s.weekday == yesterday && minute < s.end { return true }
            }
        }
        return false
    }
}

/// A chore a parent adds; the kid marks it done in Pylls; the parent approves it for bonus minutes.
struct LinkedChore: Codable, Identifiable, Equatable, Sendable {
    var id: UUID = UUID()
    var title: String
    var minutes: Int
    /// "todo", "done" (kid says so, waiting for a grown-up), "approved", "declined"
    var state: String = "todo"
    var doneAt: Date? = nil
}

struct LinkedUsage: Codable, Identifiable, Equatable, Sendable {
    var name: String
    var kind: String
    var minutes: Int
    var id: String { kind + "|" + name }
}

/// Pyllot → Pylls: how this kid's Pylls looks and what's on.
struct KidCustomization: Codable, Equatable, Sendable {
    var kidName: String
    var ageGroup: String
    var themeColor: String
    var tileOrder: [UUID]
    var hiddenTiles: [UUID]
    var favoriteSubjects: [String]
    var readingLevel: String
    var welcomeMessage: String
    var liquidGlass: Bool
    var stickers: Bool
    var doodle: Bool
    var boredom: Bool
    var windDown: Bool

    static let subjects = ["Animals", "Space", "Math", "Reading", "Science", "Art", "Music", "Nature", "Words"]
    static let readingLevels = ["Any", "Pre-reader", "Early reader", "Chapter books", "Confident reader"]
}

/// Weekly report + feature state, published by Pylls inside `KidSnapshot.extras`.
struct KidExtras: Codable, Equatable, Sendable {
    var streak: Int = 0
    var stickersEarned: Int = 0
    var chores: [LinkedChore] = []
    var schedule: [DowntimeSlot] = []
    /// Minutes this week by kind: Apps, Games, Books, Websites, Learning, Other.
    var weekMinutesByKind: [String: Int] = [:]
    /// Minutes per day, last 7 days, oldest first (today last).
    var weekDays: [Int] = []
    var topItems: [LinkedUsage] = []
    var approvedThisWeek: Int = 0
    var deniedThisWeek: Int = 0
    var pausedUntil: Date? = nil
    var customization: KidCustomization? = nil
}

extension KidSnapshot {
    mutating func editExtras(_ change: (inout KidExtras) -> Void) {
        var e = extras ?? KidExtras()
        change(&e)
        extras = e
    }
}

/// Theme colors a parent can pick for Pylls.
enum PlaypodThemeColor {
    static let all: [(id: String, name: String, color: Color)] = [
        ("blue", "Blue", Color(red: 0.16, green: 0.45, blue: 0.95)),
        ("purple", "Purple", Color(red: 0.55, green: 0.36, blue: 0.95)),
        ("green", "Green", Color(red: 0.20, green: 0.68, blue: 0.38)),
        ("orange", "Orange", Color(red: 0.98, green: 0.55, blue: 0.16)),
        ("pink", "Pink", Color(red: 0.95, green: 0.36, blue: 0.62)),
        ("teal", "Teal", Color(red: 0.10, green: 0.66, blue: 0.70)),
    ]

    static func color(_ id: String) -> Color {
        all.first { $0.id == id }?.color ?? all[0].color
    }
}
