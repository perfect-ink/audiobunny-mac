import XCTest
@testable import AudioBunny

final class PresetPacksTests: XCTestCase {
    private func pack(_ slug: String, plugins: [String], free: Bool = true, publisher: String = "Maker") -> PresetPack {
        PresetPack(slug: slug, name: slug.capitalized, publisher: publisher, official: false,
                   url: "https://example.com/\(slug)", price: free ? nil : "$20", isFree: free,
                   signup: "none", presetCount: nil, description: nil,
                   plugins: plugins.map { PresetPackPlugin(name: $0) })
    }

    func testMatchKeyMatchesTheServer() {
        XCTAssertEqual(presetPackMatchKey("Kontakt 7"), "kontakt")
        XCTAssertEqual(presetPackMatchKey("Serum 2"), "serum")
        XCTAssertEqual(presetPackMatchKey("TAL-NoiseMaker"), "talnoisemaker")
        XCTAssertEqual(presetPackMatchKey("Pro-Q 3"), "proq")
        XCTAssertEqual(presetPackMatchKey("1176"), "1176")
        XCTAssertEqual(presetPackMatchKey(""), "")
    }

    func testPacksForInstalledPluginsComeFirst() {
        let packs = [pack("a", plugins: ["Massive X"]), pack("b", plugins: ["Serum"]), pack("c", plugins: ["Vital"])]

        let split = splitPresetPacks(packs, pluginNames: ["Serum 2", "Vital"])

        XCTAssertEqual(split.mine.map(\.slug), ["b", "c"])
        XCTAssertEqual(split.others.map(\.slug), ["a"])
    }

    func testFilterByPriceAndText() {
        let packs = [pack("free-serum", plugins: ["Serum"]),
                     pack("paid-vital", plugins: ["Vital"], free: false, publisher: "Sound Lab")]

        XCTAssertEqual(filterPresetPacks(packs, query: "", free: true).map(\.slug), ["free-serum"])
        XCTAssertEqual(filterPresetPacks(packs, query: "", free: false).map(\.slug), ["paid-vital"])
        XCTAssertEqual(filterPresetPacks(packs, query: "vital", free: nil).map(\.slug), ["paid-vital"])
        XCTAssertEqual(filterPresetPacks(packs, query: "sound lab", free: nil).map(\.slug), ["paid-vital"])
        XCTAssertEqual(filterPresetPacks(packs, query: "  ", free: nil).count, 2)
    }

    func testDecodesTheServersJSON() throws {
        let json = """
        {"signed_in":false,"my_plugin_count":0,"packs":[{"slug":"ni-komplete-start","name":"Komplete Start",
        "publisher":"Native Instruments","official":true,"url":"https://www.native-instruments.com/",
        "price":null,"is_free":true,"signup":"account","preset_count":null,"description":"Kontakt Player",
        "checked_on":"2026-10-08","plugins":[{"name":"Massive X","installed":false},{"name":"Kontakt","installed":false}]}]}
        """
        let list = try JSONDecoder().decode(PresetPackList.self, from: Data(json.utf8))

        XCTAssertEqual(list.packs.count, 1)
        XCTAssertEqual(list.packs[0].slug, "ni-komplete-start")
        XCTAssertTrue(list.packs[0].isFree)
        XCTAssertEqual(list.packs[0].plugins.map(\.name), ["Massive X", "Kontakt"])
    }
}
