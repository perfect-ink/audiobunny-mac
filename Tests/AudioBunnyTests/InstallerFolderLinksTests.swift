import XCTest
@testable import AudioBunny

final class InstallerFolderLinksTests: XCTestCase {
    private var root: URL!
    private var home: URL!
    private var library: URL!
    private var cloud: URL!
    private let fm = FileManager.default

    override func setUp() {
        super.setUp()
        root = fm.temporaryDirectory.appendingPathComponent("InstallerFolderLinksTests-\(UUID().uuidString)")
        home = root.appendingPathComponent("home")
        library = root.appendingPathComponent("Library")
        cloud = root.appendingPathComponent("cloud")
        for folder in [home!, library!, cloud!] {
            try? fm.createDirectory(at: folder, withIntermediateDirectories: true)
        }
    }

    override func tearDown() {
        try? fm.removeItem(at: root)
        super.tearDown()
    }

    private func mkdir(_ url: URL) throws { try fm.createDirectory(at: url, withIntermediateDirectories: true) }

    private func link(_ url: URL, to target: URL) throws {
        try mkdir(url.deletingLastPathComponent())
        try fm.createSymbolicLink(at: url, withDestinationURL: target)
    }

    private func isLink(_ url: URL) -> Bool { (try? fm.destinationOfSymbolicLink(atPath: url.path)) != nil }

    func testFindsBrokenAndCloudLinksWhereInstallersWrite() throws {
        let systemNI = library.appendingPathComponent("Application Support/Native Instruments")
        try link(systemNI, to: cloud.appendingPathComponent("Root Application Support")) // gone
        let userNI = home.appendingPathComponent("Library/Application Support/Native Instruments")
        try mkdir(cloud.appendingPathComponent("User NI"))
        try link(userNI, to: cloud.appendingPathComponent("User NI"))
        let vst3 = library.appendingPathComponent("Audio/Plug-Ins/VST3/Thing.vst3")
        try mkdir(cloud.appendingPathComponent("Thing.vst3"))
        try link(vst3, to: cloud.appendingPathComponent("Thing.vst3"))

        let found = findInstallerFolderLinks(home: home, systemLibrary: library)
        XCTAssertEqual(Set(found.map(\.url.path)), [systemNI.path, userNI.path, vst3.path])
        XCTAssertEqual(found.first { $0.url == systemNI }?.targetExists, false)
        XCTAssertEqual(found.first { $0.url == userNI }?.targetExists, true)
    }

    func testLeavesOutLinksWithinLibraryAndFoldersInstallersDontUse() throws {
        let inside = library.appendingPathComponent("Application Support/Real")
        try mkdir(inside)
        try link(library.appendingPathComponent("Application Support/Alias"), to: inside)
        try link(home.appendingPathComponent("Library/Application Support/Ableton"), to: cloud)
        // Inside a plug-in bundle: not looked at.
        let bundle = library.appendingPathComponent("Audio/Plug-Ins/Components/X.component")
        try link(bundle.appendingPathComponent("Contents/Current"), to: cloud)

        XCTAssertEqual(findInstallerFolderLinks(home: home, systemLibrary: library), [])
    }

    func testMakingRealCopiesTargetsAndFillsBrokenLinksWithEmptyFolders() throws {
        let synced = cloud.appendingPathComponent("User NI")
        try mkdir(synced)
        try Data("prefs".utf8).write(to: synced.appendingPathComponent("prefs.xml"))
        let userNI = home.appendingPathComponent("Library/Application Support/Native Instruments")
        try link(userNI, to: synced)
        let broken = library.appendingPathComponent("Application Support/Native Instruments")
        try link(broken, to: cloud.appendingPathComponent("missing"))

        var privileged: [String] = []
        let left = makeInstallerFoldersReal(findInstallerFolderLinks(home: home, systemLibrary: library)) {
            privileged.append($0); return true
        }

        XCTAssertEqual(left, [])
        XCTAssertEqual(privileged, [], "folders the user can change need no password")
        XCTAssertFalse(isLink(userNI))
        XCTAssertEqual(try String(contentsOf: userNI.appendingPathComponent("prefs.xml"), encoding: .utf8), "prefs")
        XCTAssertTrue(fm.fileExists(atPath: synced.appendingPathComponent("prefs.xml").path), "the target is left alone")
        XCTAssertFalse(isLink(broken))
        var isDir: ObjCBool = false
        XCTAssertTrue(fm.fileExists(atPath: broken.path, isDirectory: &isDir) && isDir.boolValue)
        XCTAssertEqual(findInstallerFolderLinks(home: home, systemLibrary: library), [])
    }

    func testLinksOnlyRootCanChangeGoInOnePasswordPrompt() throws {
        let parent = library.appendingPathComponent("Application Support")
        let a = parent.appendingPathComponent("Native Instruments")
        let b = parent.appendingPathComponent("u-he")
        try link(a, to: cloud.appendingPathComponent("missing"))
        try mkdir(cloud.appendingPathComponent("u-he"))
        try link(b, to: cloud.appendingPathComponent("u-he"))
        try fm.setAttributes([.posixPermissions: 0o555], ofItemAtPath: parent.path)
        defer { try? fm.setAttributes([.posixPermissions: 0o755], ofItemAtPath: parent.path) }

        var prompts: [String] = []
        let left = makeInstallerFoldersReal(findInstallerFolderLinks(home: home, systemLibrary: library)) {
            prompts.append($0); return false
        }

        XCTAssertEqual(prompts.count, 1)
        XCTAssertTrue(prompts[0].contains("/bin/mkdir -p \(shellQuoted(a.path))"))
        XCTAssertTrue(prompts[0].contains("/usr/bin/ditto \(shellQuoted(cloud.appendingPathComponent("u-he").path)) \(shellQuoted(b.path))"))
        XCTAssertEqual(left.count, 2, "still links when the password was refused")
    }
}
