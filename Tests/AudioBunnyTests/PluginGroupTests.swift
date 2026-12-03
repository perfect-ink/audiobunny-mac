import XCTest
@testable import AudioBunny

@MainActor
final class PluginGroupTests: XCTestCase {

    private func plugin(_ name: String, _ manufacturer: String, _ type: PluginType = .audioUnit) -> AudioPlugin {
        AudioPlugin(name: name, manufacturer: manufacturer, type: type,
                    fileURL: URL(fileURLWithPath: "/tmp/\(name).\(type.fileExtension ?? "")"))
    }

    func testAccordionArrowFacesDownWhenCollapsedAndUpWhenExpanded() {
        XCTAssertEqual(AccordionHeader.symbol, "chevron.down")
        XCTAssertEqual(AccordionHeader.arrowRotation(isExpanded: false), 0)
        XCTAssertEqual(AccordionHeader.arrowRotation(isExpanded: true), 180)
    }

    func testTogglingASectionClosesThenReopensIt() {
        let manager = PluginManager()

        manager.toggleSection("Arturia")
        XCTAssertEqual(manager.collapsedSections, ["Arturia"])
        manager.toggleSection("Arturia")
        XCTAssertTrue(manager.collapsedSections.isEmpty)
    }

    func testSameNameVariantsMergeIntoOneRow() {
        let groups = mergedByName([plugin("Serum", "Xfer"), plugin("serum", "Xfer", .vst3), plugin("Vital", "Vital Audio")])

        XCTAssertEqual(groups.map(\.count), [2, 1])
    }

    func testSectionsAreAlphabeticalWithUnknownLast() {
        let all = [plugin("A", "Unknown", .vst2), plugin("B", "zeta"), plugin("C", "Arturia")]

        let sections = manufacturerSections(mergedByName(all), allPlugins: all)

        XCTAssertEqual(sections.map(\.manufacturer), ["Arturia", "zeta", "Unknown"])
    }

    func testVSTUsesItsAudioUnitSiblingEvenWhenFilteredOut() {
        let au = plugin("Serum 2", "Xfer Records")
        let vst = plugin("Serum 2", "com.whatever.serum2", .vst3)

        let sections = manufacturerSections([[vst]], allPlugins: [au, vst])

        XCTAssertEqual(sections.map(\.manufacturer), ["Xfer Records"])
    }

    func testBundleIdentifierJoinsMatchingAudioUnitManufacturer() {
        let all = [plugin("Serum 2", "Xfer Records"), plugin("Serum2", "com.xfer.serum2.VST3", .vst3)]

        let sections = manufacturerSections(mergedByName(all), allPlugins: all)

        XCTAssertEqual(sections.map(\.manufacturer), ["Xfer Records"])
        XCTAssertEqual(sections.first?.groups.count, 2)
    }

    func testRawVSTStringsAreCleaned() {
        XCTAssertEqual(resolvedManufacturer("com.u-he.Diva.vst", auManufacturers: []), "U-he")
        XCTAssertEqual(resolvedManufacturer("Copyright © 2019-2024 Valhalla DSP, All rights reserved.", auManufacturers: []), "Valhalla DSP")
        XCTAssertEqual(resolvedManufacturer("Thing 1.2, (c) 2020 by Acme", auManufacturers: []), "Acme")
        XCTAssertEqual(resolvedManufacturer("© 2021", auManufacturers: []), "Unknown")
        XCTAssertEqual(resolvedManufacturer("", auManufacturers: []), "Unknown")
    }
}
