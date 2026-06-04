import Foundation

public final class AppSettings: @unchecked Sendable {
    private let defaults: UserDefaults
    public init(defaults: UserDefaults = .standard) { self.defaults = defaults }

    private func double(_ key: String, _ fallback: Double) -> Double {
        defaults.object(forKey: key) == nil ? fallback : defaults.double(forKey: key)
    }

    public var tickInterval: TimeInterval {
        get { double("tickInterval", 30) }
        set { defaults.set(newValue, forKey: "tickInterval") }
    }
    public var watchdogDebounce: TimeInterval {
        get { double("watchdogDebounce", 20) }
        set { defaults.set(newValue, forKey: "watchdogDebounce") }
    }
    public var networkSettle: TimeInterval {
        get { double("networkSettle", 3) }
        set { defaults.set(newValue, forKey: "networkSettle") }
    }
}
