import XCTest
@testable import AudioBunny

final class SyncOverviewTests: XCTestCase {
    func testProjectPluginsThatArentInstalledAreMissing() {
        let missing = missingPlugins(
            installed: ["Serum", "Pro-Q 3"],
            projects: [(name: "Song A", plugins: [(name: "Serum", manufacturer: "Xfer"),
                                                    (name: "Diva", manufacturer: "u-he")]),
                       (name: "Song B", plugins: [(name: "Diva", manufacturer: nil)])],
            otherComputers: [])

        XCTAssertEqual(missing.map(\.name), ["Diva"])
        XCTAssertEqual(missing[0].projects, ["Song A", "Song B"])
        XCTAssertEqual(missing[0].manufacturer, "u-he")
        XCTAssertTrue(missing[0].computers.isEmpty)
    }

    func testOtherMacsPluginsCountOnceAcrossFormatsAndSpellings() {
        let missing = missingPlugins(
            installed: ["Pro-Q 3"],
            projects: [],
            otherComputers: [(name: "Studio", plugins: [(name: "Pro Q3", manufacturer: "FabFilter"),
                                                        (name: "Vital", manufacturer: "Vital Audio"),
                                                        (name: "Vital", manufacturer: "Vital Audio")]),
                             (name: "Laptop", plugins: [(name: "vital", manufacturer: "Vital Audio")])])

        XCTAssertEqual(missing.map(\.name), ["Vital"])
        XCTAssertEqual(missing[0].computers, ["Studio", "Laptop"])
    }

    func testPluginsProjectsNeedComeFirst() {
        let missing = missingPlugins(
            installed: [],
            projects: [(name: "Song", plugins: [(name: "Zebra2", manufacturer: "u-he")])],
            otherComputers: [(name: "Studio", plugins: [(name: "Arturia Pigments", manufacturer: "Arturia")])])

        XCTAssertEqual(missing.map(\.name), ["Zebra2", "Arturia Pigments"])
    }

    func testNothingMissing() {
        XCTAssertTrue(missingPlugins(installed: ["Vital"],
                                     projects: [(name: "Song", plugins: [(name: "Vital", manufacturer: nil)])],
                                     otherComputers: [(name: "Studio", plugins: [(name: "VITAL", manufacturer: "x")])]).isEmpty)
    }
}
