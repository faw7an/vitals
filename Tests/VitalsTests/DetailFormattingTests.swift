import Testing
@testable import Vitals

@MainActor
struct DetailFormattingTests {
    @Test func durationUsesHoursForLongRanges() {
        #expect(DetailView.durationText(30) == "30 s")
        #expect(DetailView.durationText(1_200) == "20 min")
        #expect(DetailView.durationText(3_600) == "1 h")
        #expect(DetailView.durationText(85_920) == "23 h 52 min")
    }

    @Test func batteryAxisFollowsTheDataRatherThanTheThresholds() {
        let cool = DetailView.batteryScale(.init(minimum: 35.5, average: 36, maximum: 36.8))
        #expect(cool.contains(35.5) && cool.contains(36.8))
        #expect(cool.upperBound < AlertLevel.warmDegrees)
        let warm = DetailView.batteryScale(.init(minimum: 39.2, average: 40, maximum: 41))
        #expect(warm.contains(AlertLevel.warmDegrees))
        #expect(!warm.contains(AlertLevel.hotDegrees))
    }

    @Test func onlyTheShortRangeTracksLiveSamples() {
        #expect(HistoryRange.quarterHour.usesLiveUpdates)
        #expect(!HistoryRange.hour.usesLiveUpdates)
        #expect(!HistoryRange.day.usesLiveUpdates)
    }
}
