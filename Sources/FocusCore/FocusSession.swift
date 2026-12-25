import Foundation

public struct FocusSession: Equatable {
    public let task: String
    public let duration: TimeInterval
    public let deadline: Date

    public init?(task: String, minutes: Int, now: Date = Date()) {
        let clean = task.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !clean.isEmpty, (1...720).contains(minutes) else { return nil }
        self.task = clean
        self.duration = Double(minutes * 60)
        self.deadline = now.addingTimeInterval(duration)
    }

    public func remaining(at now: Date) -> Int {
        Int(ceil(max(0, min(duration, deadline.timeIntervalSince(now)))))
    }

    public func progress(at now: Date) -> Double {
        min(1, max(0, 1 - deadline.timeIntervalSince(now) / duration))
    }

    public static func displayTime(_ seconds: Int) -> String {
        let value = max(0, seconds)
        return String(format: "%02d:%02d", value / 60, value % 60)
    }
}
