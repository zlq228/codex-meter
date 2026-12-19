import Foundation

@main struct TopicAlertSettingsTests {
    static func main() {
        typealias Settings = TopicAlertSettings
        let suite = "test.codexmeter.topicAlerts." + UUID().uuidString
        let store = UserDefaults(suiteName: suite)!
        defer { store.removePersistentDomain(forName: suite) }
        func check(_ value: Bool, _ label: String) {
            precondition(value, label)
            print("✓", label)
        }
        func restart() -> UserDefaults {
            let next = UserDefaults(suiteName: suite)!
            Settings.configure(in: next) { fatalError("repeated setup prompt") }
            return next
        }

        check(!store.bool(forKey: Settings.enabled), "no monitoring before a choice")
        Settings.configure(in: store) { false }
        check(!restart().bool(forKey: Settings.enabled), "decline survives restart")
        Settings.toggle(Settings.enabled, in: store)
        check(restart().bool(forKey: Settings.enabled), "enable later from the menu")
        Settings.toggle(Settings.complete, in: store)
        Settings.toggle(Settings.enabled, in: store)
        check(!restart().bool(forKey: Settings.enabled), "master switch disables alerts")
        Settings.toggle(Settings.enabled, in: store)
        let resumed = restart()
        check(resumed.bool(forKey: Settings.question) && !resumed.bool(forKey: Settings.complete), "preserve individual settings")
        Settings.toggle(Settings.question, in: store)
        check(!restart().bool(forKey: Settings.enabled), "last alert off stops the monitor")
        Settings.toggle(Settings.enabled, in: store)
        check(store.bool(forKey: Settings.question) && store.bool(forKey: Settings.complete), "re-enable after both events were disabled")

        store.removePersistentDomain(forName: suite)
        Settings.configure(in: store) { true }
        let accepted = restart()
        check(accepted.bool(forKey: Settings.enabled) && accepted.bool(forKey: Settings.question) &&
              accepted.bool(forKey: Settings.complete), "accept once and keep both alerts enabled")
    }
}
