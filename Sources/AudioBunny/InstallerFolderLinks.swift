import Foundation
import SwiftUI
import AppKit

// MARK: - Finding links installers can't write through

/// A symlink where plug-in installers expect a real folder (see
/// `requiresRealFolder`). Installers run as root and fail on these: a link
/// into iCloud Drive or another user folder is refused, and a link whose
/// target is gone (an iCloud folder that was never downloaded or was renamed)
/// leaves nowhere to write at all. Takeover left links like this in
/// /Library/Application Support/Native Instruments, which broke Native
/// Access installs such as Guitar Rig 6.
struct InstallerFolderLink: Equatable, Identifiable {
    /// Where the link is.
    let url: URL
    /// What it points to, as written in the link.
    let destination: String
    /// Whether what it points to is there.
    let targetExists: Bool

    var id: String { url.path }

    var target: URL {
        URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent()).standardizedFileURL
    }
}

/// Every link in a folder plug-in installers write into: the vendor folders
/// in /Library/Application Support, anything under /Library/Audio and
/// ~/Library/Audio (down to single plug-ins and preset folders), and the
/// home folders in `installerWrittenHomeFolders` and their contents' first
/// level. Links inside the system /Library that point elsewhere in
/// /Library or into /System are macOS's own and left out.
/// `systemLibrary` is /Library outside tests.
func findInstallerFolderLinks(home: URL = FileManager.default.homeDirectoryForCurrentUser,
                              systemLibrary: URL = URL(fileURLWithPath: "/Library")) -> [InstallerFolderLink] {
    let fm = FileManager.default
    let systemPath = systemLibrary.standardizedFileURL.path
    var found: [InstallerFolderLink] = []
    var seen = Set<String>()

    func link(at url: URL) -> InstallerFolderLink? {
        guard let destination = try? fm.destinationOfSymbolicLink(atPath: url.path) else { return nil }
        let candidate = InstallerFolderLink(url: url, destination: destination, targetExists: false)
        return InstallerFolderLink(url: url, destination: destination,
                                   targetExists: fm.fileExists(atPath: candidate.target.path))
    }

    func consider(_ url: URL, inSystemLibrary: Bool) -> Bool {
        guard let link = link(at: url) else { return false }
        if inSystemLibrary, link.targetExists {
            let target = link.target.path
            if target.hasPrefix(systemPath + "/") || target.hasPrefix("/System/") { return true }
        }
        if seen.insert(url.path).inserted { found.append(link) }
        return true
    }

    /// Looks at `folder` and `depth` levels below it, without following links
    /// or going inside plug-in and app bundles.
    func scan(_ folder: URL, depth: Int, inSystemLibrary: Bool) {
        if consider(folder, inSystemLibrary: inSystemLibrary) { return }
        // Names, not URLs from the enumerator, so paths keep the caller's
        // spelling (/var, not /private/var).
        guard depth > 0, let names = try? fm.contentsOfDirectory(atPath: folder.path) else { return }
        for name in names {
            let child = folder.appendingPathComponent(name)
            if consider(child, inSystemLibrary: inSystemLibrary) { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: child.path, isDirectory: &isDir), isDir.boolValue,
                  !isBundle(child) else { continue }
            scan(child, depth: depth - 1, inSystemLibrary: inSystemLibrary)
        }
    }

    scan(systemLibrary.appendingPathComponent("Application Support"), depth: 1, inSystemLibrary: true)
    scan(systemLibrary.appendingPathComponent("Audio"), depth: 3, inSystemLibrary: true)
    scan(systemLibrary.appendingPathComponent("Arturia"), depth: 1, inSystemLibrary: true)
    for folder in installerWrittenHomeFolders {
        let depth = folder == "Library/Audio" ? 3 : 1
        scan(home.appendingPathComponent(folder), depth: depth, inSystemLibrary: false)
    }
    return found.sorted { $0.url.path < $1.url.path }
}

private func isBundle(_ url: URL) -> Bool {
    ["app", "component", "vst", "vst3", "aaxplugin", "clap", "bundle", "plugin"].contains(url.pathExtension.lowercased())
}

// MARK: - Making them real again

/// Swaps each link for a real copy of what it points to, or for an empty
/// folder when that's gone. What the links point to is never touched. Links
/// only root can change (in /Library) are done together after one password
/// prompt. Returns the links that are still links afterwards.
@discardableResult
func makeInstallerFoldersReal(_ links: [InstallerFolderLink],
                              privileged: (String) -> Bool = runPrivilegedShell) -> [InstallerFolderLink] {
    let fm = FileManager.default
    var needsRoot: [InstallerFolderLink] = []
    for link in links {
        do {
            try fm.removeItem(at: link.url) // the link itself, not its target
        } catch {
            needsRoot.append(link)
            continue
        }
        do {
            if link.targetExists {
                try fm.copyItem(at: link.target, to: link.url)
            } else {
                try fm.createDirectory(at: link.url, withIntermediateDirectories: true)
            }
        } catch {
            // The link is gone; leave at least an empty folder in its place.
            try? fm.createDirectory(at: link.url, withIntermediateDirectories: true)
            print("Couldn't copy \(link.target.path) to \(link.url.path): \(error.localizedDescription)")
        }
    }
    if !needsRoot.isEmpty {
        let commands = needsRoot.map { link -> String in
            let here = shellQuoted(link.url.path)
            let fill = link.targetExists
                ? "/usr/bin/ditto \(shellQuoted(link.target.path)) \(here) || /bin/mkdir -p \(here)"
                : "/bin/mkdir -p \(here)"
            return "/bin/rm \(here) && { \(fill); }"
        }
        _ = privileged(commands.joined(separator: " ; "))
    }
    return links.filter { (try? fm.destinationOfSymbolicLink(atPath: $0.url.path)) != nil }
}

// MARK: - Warning in the app

/// Watches for installer folder links and offers to fix them. Checks when the
/// window appears and whenever AudioBunny comes back to the front (after an
/// installer failed in Native Access, say).
@MainActor
final class InstallerFolderCheck: ObservableObject {
    @Published private(set) var links: [InstallerFolderLink] = []
    @Published private(set) var isFixing = false
    @Published private(set) var failedToFix: [InstallerFolderLink] = []

    func check() {
        Task {
            let found = await Task.detached(priority: .utility) { findInstallerFolderLinks() }.value
            links = found
        }
    }

    func fix() {
        let pending = links
        isFixing = true
        Task {
            let failed = await Task.detached(priority: .userInitiated) { makeInstallerFoldersReal(pending) }.value
            failedToFix = failed
            isFixing = false
            check()
        }
    }
}

struct InstallerFolderLinksBanner: View {
    @StateObject private var check = InstallerFolderCheck()

    var body: some View {
        Group {
            if !check.links.isEmpty {
                VStack(alignment: .leading, spacing: 6) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(title).font(.callout.weight(.semibold))
                            Text("Plug-in installers can't write through a linked folder, so installs into it fail. AudioBunny can put a real folder back, copied from what the link points to (that copy is left alone). macOS asks for your password for folders in /Library.")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Spacer()
                        if check.isFixing {
                            ProgressView().controlSize(.small)
                        } else {
                            Button("Make Real Folders") { check.fix() }
                        }
                    }
                    ForEach(check.links) { link in
                        Text("\(link.url.path) → \(link.target.path)\(link.targetExists ? "" : " (missing)")")
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    if !check.failedToFix.isEmpty {
                        Text("Couldn't fix \(check.failedToFix.count) of them. Try again, and enter your password when asked.")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 10)
                .background(Color.orange.opacity(0.08))
                Divider()
            }
        }
        .onAppear { check.check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            check.check()
        }
    }

    private var title: String {
        let broken = check.links.filter { !$0.targetExists }.count
        let count = check.links.count
        let what = count == 1 ? "A plug-in folder is a link" : "\(count) plug-in folders are links"
        return broken > 0 ? "\(what) (\(broken) pointing at nothing)" : what
    }
}
