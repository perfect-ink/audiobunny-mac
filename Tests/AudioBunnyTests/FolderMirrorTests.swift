import XCTest
@testable import AudioBunny

final class FolderMirrorTests: XCTestCase {
    private var root: URL!
    private var home: URL!
    private var cloud: URL!
    private var mirror: FolderMirror!
    private let fm = FileManager.default

    override func setUp() {
        super.setUp()
        root = fm.temporaryDirectory.appendingPathComponent("FolderMirrorTests-\(UUID().uuidString)")
        home = root.appendingPathComponent("home")
        cloud = root.appendingPathComponent("cloud")
        try? fm.createDirectory(at: home, withIntermediateDirectories: true)
        try? fm.createDirectory(at: cloud, withIntermediateDirectories: true)
        mirror = FolderMirror(stateURL: root.appendingPathComponent("mirrored-folders.json"))
    }

    override func tearDown() {
        try? fm.removeItem(at: root)
        super.tearDown()
    }

    private func write(_ text: String, to url: URL) throws {
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }

    private func exists(_ url: URL) -> Bool { fm.fileExists(atPath: url.path) }

    func testPluginAndPresetFoldersAndSystemLibraryMustStayReal() {
        XCTAssertTrue(requiresRealFolder(home.appendingPathComponent("Library/Audio/Plug-Ins/VST3"), home: home))
        XCTAssertTrue(requiresRealFolder(home.appendingPathComponent("Library/Audio/Presets/Xfer Records"), home: home))
        XCTAssertTrue(requiresRealFolder(home.appendingPathComponent("Library/Application Support/Native Instruments/Kontakt 7"), home: home))
        XCTAssertTrue(requiresRealFolder(URL(fileURLWithPath: "/Library/Application Support/Valhalla DSP, LLC"), home: home))
        XCTAssertTrue(requiresRealFolder(URL(fileURLWithPath: "/Library/Audio/Plug-Ins/Components"), home: home))
        XCTAssertFalse(requiresRealFolder(home.appendingPathComponent("Music/Ableton/User Library"), home: home))
        XCTAssertFalse(requiresRealFolder(home.appendingPathComponent("Library/Application Support/REAPER"), home: home))
    }

    func testWholeLibraryFoldersAreTooBroadToMirror() {
        XCTAssertFalse(isMirrorableFolder(URL(fileURLWithPath: "/Library"), home: home))
        XCTAssertFalse(isMirrorableFolder(URL(fileURLWithPath: "/Library/Audio"), home: home))
        XCTAssertFalse(isMirrorableFolder(home.appendingPathComponent("Library/Audio"), home: home))
        XCTAssertFalse(isMirrorableFolder(URL(fileURLWithPath: "/etc"), home: home))
        XCTAssertTrue(isMirrorableFolder(URL(fileURLWithPath: "/Library/Audio/Plug-Ins"), home: home))
        XCTAssertTrue(isMirrorableFolder(home.appendingPathComponent("Library/Audio/Presets"), home: home))
    }

    func testStartCopiesBothWaysAndNothingIsEverDeleted() throws {
        let local = home.appendingPathComponent("Library/Audio/Presets")
        let synced = cloud.appendingPathComponent("Audio Presets")
        try write("mine", to: local.appendingPathComponent("Xfer/a.fxp"))
        try write("theirs", to: synced.appendingPathComponent("u-he/b.h2p"))

        try mirror.start(local: local, synced: synced, home: home, pushInBackground: false)
        XCTAssertTrue(exists(local.appendingPathComponent("u-he/b.h2p")))
        XCTAssertTrue(exists(synced.appendingPathComponent("Xfer/a.fxp")))
        XCTAssertEqual(mirror.syncedURL(for: local)?.path, synced.standardizedFileURL.path)

        try fm.removeItem(at: local.appendingPathComponent("u-he/b.h2p"))
        XCTAssertEqual(mirror.syncAll(), [])
        XCTAssertTrue(exists(local.appendingPathComponent("u-he/b.h2p")))
        XCTAssertTrue(exists(synced.appendingPathComponent("u-he/b.h2p")))
    }

    func testNewerFileWins() throws {
        let local = home.appendingPathComponent("Library/Audio/Presets")
        let synced = cloud.appendingPathComponent("Audio Presets")
        try write("old", to: local.appendingPathComponent("p.fxp"))
        try fm.setAttributes([.modificationDate: Date(timeIntervalSinceNow: -3600)],
                             ofItemAtPath: local.appendingPathComponent("p.fxp").path)
        try write("new", to: synced.appendingPathComponent("p.fxp"))

        try mirror.start(local: local, synced: synced, home: home, pushInBackground: false)
        XCTAssertEqual(try String(contentsOf: local.appendingPathComponent("p.fxp"), encoding: .utf8), "new")
        XCTAssertEqual(try String(contentsOf: synced.appendingPathComponent("p.fxp"), encoding: .utf8), "new")
    }

    func testStartTurnsALinkBackIntoARealFolder() throws {
        let local = home.appendingPathComponent("Library/Application Support/u-he")
        let target = cloud.appendingPathComponent("u-he")
        try write("x", to: target.appendingPathComponent("x.h2p"))
        try fm.createDirectory(at: local.deletingLastPathComponent(), withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: local, withDestinationURL: target)

        try mirror.start(local: local, synced: target, home: home, pushInBackground: false)
        XCTAssertNil(try? fm.destinationOfSymbolicLink(atPath: local.path))
        XCTAssertTrue(exists(local.appendingPathComponent("x.h2p")))
        XCTAssertTrue(exists(target.appendingPathComponent("x.h2p"))) // what it pointed to is left alone
    }

    func testStartRefusesAFolderWithALinkInside() throws {
        let local = home.appendingPathComponent("Library/Audio/Presets")
        try fm.createDirectory(at: local, withIntermediateDirectories: true)
        try fm.createSymbolicLink(at: local.appendingPathComponent("Serum"), withDestinationURL: cloud)
        XCTAssertThrowsError(try mirror.start(local: local, synced: cloud.appendingPathComponent("P"), home: home,
                                              pushInBackground: false)) {
            XCTAssertEqual($0 as? FolderMirrorError, .containsLinks)
        }
        XCTAssertFalse(mirror.isMirrored(local))
    }

    func testStartWithNothingOnEitherSideMakesAnEmptyFolder() throws {
        let local = home.appendingPathComponent("Library/Audio/Plug-Ins")
        try mirror.start(local: local, synced: cloud.appendingPathComponent("Plug-Ins"), home: home, pushInBackground: false)
        XCTAssertTrue(exists(local))
        XCTAssertTrue(mirror.isMirrored(local))
    }

    func testStopForgetsTheFolderAndKeepsBothCopies() throws {
        let local = home.appendingPathComponent("Library/Audio/Presets")
        let synced = cloud.appendingPathComponent("Audio Presets")
        try write("a", to: local.appendingPathComponent("a.fxp"))
        try mirror.start(local: local, synced: synced, home: home, pushInBackground: false)
        try mirror.stop(local: local)
        XCTAssertFalse(mirror.isMirrored(local))
        XCTAssertTrue(exists(local.appendingPathComponent("a.fxp")))
        XCTAssertTrue(exists(synced.appendingPathComponent("a.fxp")))
    }

    func testSyncAllSkipsASyncedCopyThatIsntThere() throws {
        let local = home.appendingPathComponent("Library/Audio/Presets")
        let synced = cloud.appendingPathComponent("Drive/Audio Presets")
        try write("a", to: local.appendingPathComponent("a.fxp"))
        try mirror.setSynced(synced, for: local)
        XCTAssertEqual(mirror.syncAll(), [])
        XCTAssertFalse(exists(synced)) // never recreated where the drive should be
    }

    func testStatePersistsPerFolder() throws {
        let a = home.appendingPathComponent("Library/Audio/Presets")
        try mirror.setSynced(cloud.appendingPathComponent("1"), for: a)
        try mirror.setSynced(cloud.appendingPathComponent("2"), for: a)
        let reloaded = FolderMirror(stateURL: mirror.stateURL)
        XCTAssertEqual(reloaded.entries().count, 1)
        XCTAssertEqual(reloaded.syncedURL(for: a)?.lastPathComponent, "2")
    }
}
