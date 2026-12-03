import XCTest
@testable import AudioBunny

final class LocalPresetsTests: XCTestCase {
    private var home: URL!

    override func setUp() {
        super.setUp()
        home = FileManager.default.temporaryDirectory
            .appendingPathComponent("AudioBunnyLocalPresetsTests-\(UUID().uuidString)")
        try? FileManager.default.createDirectory(at: home, withIntermediateDirectories: true)
    }

    override func tearDown() {
        try? FileManager.default.removeItem(at: home)
        home = nil
        super.tearDown()
    }

    @discardableResult
    private func makeFile(_ relative: String) throws -> URL {
        let url = home.appendingPathComponent(relative)
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("preset".utf8).write(to: url)
        return url
    }

    private func plugin(_ name: String, _ maker: String) -> PresetPluginCandidate {
        PresetPluginCandidate(name: name, manufacturer: maker)
    }

    func testFindsPresetsInTheStandardFolderAndSubfolders() throws {
        try makeFile("Library/Audio/Presets/FabFilter/Pro-Q 3/Vocal.aupreset")
        try makeFile("Library/Audio/Presets/FabFilter/Pro-Q 3/Mastering/Air.aupreset")
        try makeFile("Library/Audio/Presets/FabFilter/Pro-Q 3/readme.txt")

        let groups = scanLocalPresets(plugins: [plugin("Pro-Q 3", "FabFilter")], home: home)

        XCTAssertEqual(groups.count, 1)
        XCTAssertEqual(groups[0].pluginName, "Pro-Q 3")
        XCTAssertEqual(groups[0].presets.map(\.name), ["Air", "Vocal"])
        XCTAssertEqual(groups[0].presets.map(\.format), ["AUPRESET", "AUPRESET"])
    }

    func testFindsVendorLayouts() throws {
        try makeFile("Documents/Xfer/Serum Presets/Presets/User/Bass.fxp")
        try makeFile("Music/Vital/User/Presets/Pad.vital")

        let groups = scanLocalPresets(plugins: [plugin("Serum", "Xfer Records"), plugin("Vital", "Vital Audio")],
                                      home: home)

        XCTAssertEqual(groups.map(\.pluginName), ["Serum", "Vital"])
        XCTAssertEqual(groups[0].presets.map(\.name), ["Bass"])
        XCTAssertEqual(groups[1].presets.map(\.name), ["Pad"])
    }

    func testFileInTwoPluginsFoldersGoesToTheMoreSpecificOne() throws {
        try makeFile("Documents/Xfer/Serum Presets/Presets/User/One.fxp")
        try makeFile("Documents/Xfer/Serum 2 Presets/Presets/User/Two.serumpreset")

        let groups = scanLocalPresets(plugins: [plugin("Serum", "Xfer Records"), plugin("Serum 2", "Xfer Records")],
                                      home: home)
        let byName = Dictionary(uniqueKeysWithValues: groups.map { ($0.pluginName, $0.presets.map(\.name)) })

        XCTAssertEqual(byName["Serum 2"], ["Two"])
        XCTAssertFalse(byName["Serum"]?.contains("Two") ?? false)
        let all = groups.flatMap(\.presets).map(\.id)
        XCTAssertEqual(all.count, Set(all).count, "a preset is listed under one plugin only")
    }

    func testPluginsWithoutPresetsAreLeftOut() throws {
        try FileManager.default.createDirectory(
            at: home.appendingPathComponent("Library/Audio/Presets/Valhalla DSP/ValhallaRoom"),
            withIntermediateDirectories: true)

        XCTAssertTrue(scanLocalPresets(plugins: [plugin("ValhallaRoom", "Valhalla DSP")], home: home).isEmpty)
    }

    func testListsOnlyFoldersThatHoldPresets() throws {
        try makeFile("Library/Audio/Presets/u-he/Diva/Lead.h2p")

        let groups = scanLocalPresets(plugins: [plugin("Diva", "u-he")], home: home)

        XCTAssertEqual(groups.first?.folders.map { $0.lastPathComponent }, ["Diva"])
    }

    func testNestedFoldersAreSearchedOnce() throws {
        let outer = home.appendingPathComponent("Music/Diva")
        let inner = outer.appendingPathComponent("Diva Presets")
        try FileManager.default.createDirectory(at: inner, withIntermediateDirectories: true)

        let folders = localPresetFolders(for: plugin("Diva", "u-he"), home: home)
        let paths = folders.map { $0.standardizedFileURL.path }

        XCTAssertEqual(Set(paths).count, paths.count)
        XCTAssertFalse(paths.contains { path in paths.contains { path.hasPrefix($0 + "/") } })
    }
}
