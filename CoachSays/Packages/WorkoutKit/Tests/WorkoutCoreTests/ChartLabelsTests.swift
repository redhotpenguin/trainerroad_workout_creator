import XCTest
@testable import WorkoutCore

final class ChartLabelsTests: XCTestCase {
    private func starts(_ pairs: [(Double, Double)]) -> [ChartLabels.Start] {
        pairs.map { ChartLabels.Start(minutes: $0.0, percent: $0.1) }
    }

    /// "Race Prep / Openers": recoveries and repeated reps lose their labels.
    func testOpenersKeepsOnlyFirstOfEachSet() {
        let s = starts([(0, 50), (3, 75), (5, 105), (6, 40), (7, 110), (8, 40), (9, 120), (10, 40),
                        (15, 90), (21, 40), (26, 105), (29, 40), (33, 105), (36, 40),
                        (40, 200), (40.3, 40), (40.6, 200), (40.9, 40), (41.2, 200), (41.5, 40)])
        let shown = ChartLabels.visible(s, totalMinutes: 50).map { s[$0].percent }
        XCTAssertEqual(shown, [50, 75, 105, 40, 110, 120, 90, 105, 200])
    }

    func testCrowdedSimilarLabelsAreDropped() {
        // 0.5 min apart on a 60-min chart, 10 % apart: the second is dropped.
        let s = starts([(10, 80), (10.5, 90), (20, 95)])
        XCTAssertEqual(ChartLabels.visible(s, totalMinutes: 60), [0, 2])
    }

    func testCrowdedButDifferentHeightsBothShow() {
        let s = starts([(10, 50), (10.5, 120)])
        XCTAssertEqual(ChartLabels.visible(s, totalMinutes: 60), [0, 1])
    }
}
