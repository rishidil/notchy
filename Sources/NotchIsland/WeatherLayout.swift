import CoreGraphics

/// How the Weather tab fills the room it has: the left column (now), then the hourly and daily forecast. Pure, so the
/// numbers are tested at every panel width (Medium's content is 424–524 pt wide, Large's 592–692 pt) instead of
/// only looking right in one.
enum WeatherLayout {
    struct Metrics: Equatable {
        var leftWidth: CGFloat
        var columnGap: CGFloat
        var hours: Int
        var days: Int
        /// Days are drawn as two lines (name and icon, then the temperatures) so more of them fit across.
        var stackedDays: Bool
        /// Smaller type for the big temperature in the narrow layout.
        var compact: Bool

        /// The width left for the forecast column.
        func forecastWidth(contentWidth: CGFloat) -> CGFloat {
            max(0, contentWidth - leftWidth - 2 * columnGap - 1)
        }
    }

    /// Content at least this wide gets the roomy layout (Large); anything narrower is Medium's compact one.
    static let roomyFrom: CGFloat = 540
    static let hourCell: CGFloat = 44
    /// One day on a single line: "Today", the icon and "72° / 54°".
    static let inlineDayCell: CGFloat = 106
    /// One day on two lines: the wider of "Today ☀" and "72° / 54°".
    static let stackedDayCell: CGFloat = 66
    static let daySpacing: CGFloat = 6
    /// The most the service keeps.
    static let maxHours = 8
    static let maxDays = 4

    static func metrics(contentWidth: CGFloat) -> Metrics {
        let roomy = contentWidth >= roomyFrom
        let left: CGFloat = roomy ? 176 : 128
        let gap: CGFloat = roomy ? 16 : 12
        let forecast = max(0, contentWidth - left - 2 * gap - 1)
        let cell = roomy ? inlineDayCell : stackedDayCell
        let days = Int(((forecast + daySpacing) / (cell + daySpacing)).rounded(.down))
        let hours = Int((forecast / hourCell).rounded(.down))
        return Metrics(leftWidth: left, columnGap: gap,
                       hours: min(maxHours, max(4, hours)),
                       days: min(maxDays, max(3, days)),
                       stackedDays: !roomy, compact: !roomy)
    }
}
