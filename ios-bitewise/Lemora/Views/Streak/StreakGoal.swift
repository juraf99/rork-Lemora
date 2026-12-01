import Foundation

extension Notification.Name {
    /// Posted when the swipe that reaches today's goal completes the streak day. userInfo: "from", "to" (days).
    static let lemoraStreakCelebrate = Notification.Name("lemora.streakCelebrate")
    /// Asks the tab bar to go back to Discover (the streak page's "Keep swiping").
    static let lemoraShowDiscover = Notification.Name("lemora.showDiscover")
}

/// The daily streak: swipe 10 recipes in a day (left or right) to keep it.
extension AppStore {
    /// Recipes to swipe today. Capped by the daily swipe limit when there is one, so the streak always stays reachable.
    var streakSwipeGoal: Int {
        has(.unlimitedSwipes) ? 10 : max(1, min(10, config.dailySwipeLimit))
    }

    /// Every swipe made today, taste calibration included.
    var streakSwipesToday: Int {
        data.swipes.filter { Calendar.current.isDateInToday($0.timestamp) }.count
    }

    /// Called after each swipe. The swipe that reaches today's goal marks the day and starts the celebration.
    func registerStreakSwipe() {
        guard !streakTodayDone, streakSwipesToday >= streakSwipeGoal else { return }
        let before = wiseStreakDays
        markActive()
        guard streakTodayDone else { return }   // needs a signed-in account
        let after = wiseStreakDays
        track("streak_day_completed", ["days": String(after), "goal": String(streakSwipeGoal)])
        NotificationCenter.default.post(name: .lemoraStreakCelebrate, object: nil, userInfo: ["from": before, "to": after])
    }
}

/// What the celebration shows: yesterday's count rolling to today's, on this week.
struct StreakCelebration: Identifiable {
    let id = UUID()
    let from: Int
    let to: Int
    let dayLabels: [String]
    let todayIndex: Int
}
