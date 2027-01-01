import Foundation

public enum Dates {
    /// "2027-01-04" → "Jan 4", with the year only when it isn't this one.
    public static func short(_ day: String, today: String) -> String {
        let p = day.split(separator: "-").compactMap { Int($0) }
        guard p.count == 3, (1...12).contains(p[1]) else { return day }
        let month = ["Jan", "Feb", "Mar", "Apr", "May", "Jun", "Jul", "Aug", "Sep", "Oct", "Nov", "Dec"][p[1] - 1]
        return "\(month) \(p[2])" + (today.hasPrefix("\(p[0])") ? "" : ", \(p[0])")
    }

    public static func ago(days: Int) -> String { days <= 0 ? "today" : days == 1 ? "yesterday" : "\(days)d ago" }
}
