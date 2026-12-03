import Foundation

// MARK: - Which folders stay real

/// Folders that plug-in installers write into. Installers run as root (through
/// macOS's installd) and fail when one of these is a symlink: macOS won't let
/// root follow a link into iCloud Drive, nor from a system folder into one any
/// user can write to. So AudioBunny never links them. They stay real folders
/// and are copied both ways with their synced copy instead (see
/// `FolderMirror`). Learned the hard way in Takeover, which linked them first
/// (2026-11) and then mirrored them, before handing audio over to AudioBunny.
///
/// Home-relative. Everything under the system /Library counts too.
let installerWrittenHomeFolders = [
    "Library/Audio",
    "Library/Arturia",
    "Library/Application Support/Arturia",
    "Library/Application Support/Native Instruments",
    "Library/Application Support/u-he",
    "Library/Application Support/Valhalla DSP, LLC",
]

/// Folders too broad to mirror as one: they hold every vendor's files, or
/// other apps' state. Pick a folder inside one instead.
let tooBroadToMirror: Set<String> = ["/Library", "/Library/Audio", "/Library/Application Support"]

/// Whether `url` must stay a real folder (never a link): anything under the
/// system /Library, or in or under one of `installerWrittenHomeFolders`.
func requiresRealFolder(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
    let path = url.standardizedFileURL.path
    let homePath = home.standardizedFileURL.path
    if path.hasPrefix("/Library/") { return true }
    guard path.hasPrefix(homePath + "/") else { return false }
    let relative = String(path.dropFirst(homePath.count + 1)).lowercased()
    return installerWrittenHomeFolders.contains { folder in
        let folder = folder.lowercased()
        return relative == folder || relative.hasPrefix(folder + "/")
    }
}

/// Whether AudioBunny will mirror `url` at all: inside the home folder (not
/// home itself, not ~/Library or ~/Library/Audio as a whole) or inside the
/// system /Library (not /Library, /Library/Audio or /Library/Application
/// Support as a whole).
func isMirrorableFolder(_ url: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser) -> Bool {
    let path = url.standardizedFileURL.path
    let homePath = home.standardizedFileURL.path
    if path.hasPrefix(homePath + "/") {
        let relative = String(path.dropFirst(homePath.count + 1))
        return !["Library", "Library/Audio", "Library/Application Support"].contains(relative)
    }
    return path.hasPrefix("/Library/") && !tooBroadToMirror.contains(path)
}

/// Any symlink at or below `url` (not following links). Syncing a folder that
/// already contains a link — e.g. a preset folder synced by Preset Sync —
/// would nest one sync inside another (and a mirror would copy the link, not
/// its files).
func containsSymlink(_ url: URL) -> Bool {
    guard let enumerator = FileManager.default.enumerator(
        at: url, includingPropertiesForKeys: [.isSymbolicLinkKey]) else { return false }
    while let file = enumerator.nextObject() as? URL {
        if (try? file.resourceValues(forKeys: [.isSymbolicLinkKey]))?.isSymbolicLink == true { return true }
    }
    return false
}

// MARK: - Mirroring

enum FolderMirrorError: LocalizedError, Equatable {
    case unsafePath
    case containsLinks
    case copyFailed(String)

    var errorDescription: String? {
        switch self {
        case .unsafePath:
            return "That folder isn't somewhere AudioBunny will copy — pick a specific folder inside it."
        case .containsLinks:
            return "Something inside is a link (maybe synced on its own) — unsync that first, so it's a real folder again."
        case .copyFailed(let detail):
            return "Couldn't copy the folder: \(detail)"
        }
    }
}

/// Keeps a real folder on this Mac and its synced copy (in iCloud Drive,
/// Dropbox, …) in step, both ways, for folders that can't be links (see
/// `requiresRealFolder`). Newer file wins and nothing is ever deleted, so two
/// Macs sharing a synced copy can't remove each other's plug-ins.
///
/// Which folders this Mac mirrors, and into where, is kept per Mac in
/// `stateURL` (never in the synced folder, which several Macs share). Uses only
/// Foundation and system tools.
struct FolderMirror: Sendable {
    struct Entry: Codable, Equatable, Sendable {
        /// The real folder on this Mac.
        var local: String
        /// Its copy in the synced folder.
        var synced: String
    }

    let stateURL: URL

    static let shared = FolderMirror(stateURL:
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask)[0]
            .appendingPathComponent("AudioBunny/mirrored-folders.json"))

    /// How often `keepInSync` copies every mirrored folder both ways.
    static let interval: Duration = .seconds(10 * 60)

    // MARK: State

    func entries() -> [Entry] {
        guard let data = try? Data(contentsOf: stateURL),
              let list = try? JSONDecoder().decode([Entry].self, from: data) else { return [] }
        return list
    }

    /// The synced copy `local` is mirrored into, or nil if it isn't mirrored.
    func syncedURL(for local: URL) -> URL? {
        let key = Self.standardized(local)
        return entries().first { $0.local == key }.map { URL(fileURLWithPath: $0.synced) }
    }

    func isMirrored(_ local: URL) -> Bool { syncedURL(for: local) != nil }

    /// Records that `local` is mirrored into `synced`, or forgets it when
    /// `synced` is nil. A folder mirrors into one place, so a new one replaces the old.
    func setSynced(_ synced: URL?, for local: URL) throws {
        let key = Self.standardized(local)
        var list = entries().filter { $0.local != key }
        if let synced { list.append(Entry(local: key, synced: Self.standardized(synced))) }
        try FileManager.default.createDirectory(at: stateURL.deletingLastPathComponent(),
                                                withIntermediateDirectories: true)
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(list).write(to: stateURL, options: .atomic)
    }

    // MARK: Starting and stopping

    /// Starts mirroring `local` with `synced`:
    ///
    /// - A link at `local` (made by an earlier AudioBunny or Takeover, or by
    ///   hand) is swapped for a real copy of what it points to. What it points
    ///   to is left alone.
    /// - The synced copy's newer files are copied in (asking for the password
    ///   when only root can write here, as in /Library), then this Mac's newer
    ///   files are copied out — in the background when `pushInBackground`,
    ///   since plug-ins can be gigabytes.
    /// - With nothing on either side yet, starts with an empty folder here.
    func start(local: URL, synced: URL, home: URL = FileManager.default.homeDirectoryForCurrentUser,
               pushInBackground: Bool = true) throws {
        guard isMirrorableFolder(local, home: home) else { throw FolderMirrorError.unsafePath }
        let fm = FileManager.default
        try replaceLinkWithRealCopy(at: local)
        if isDirectory(local) && containsSymlink(local) { throw FolderMirrorError.containsLinks }

        if fm.fileExists(atPath: synced.path) {
            if !fm.fileExists(atPath: local.path), isDirectory(synced) {
                try makeDirectory(local)
            }
            if let error = Self.copy(synced, into: local) {
                let command = (["/usr/bin/rsync"] + Self.rsyncArguments(synced, into: local)).map(shellQuoted)
                guard runPrivilegedShell(command.joined(separator: " ")) else {
                    throw FolderMirrorError.copyFailed(error)
                }
            }
        } else if !fm.fileExists(atPath: local.path) {
            try makeDirectory(local)
        }
        try setSynced(synced, for: local)

        if pushInBackground {
            DispatchQueue.global(qos: .utility).async {
                if let error = Self.push(local: local, synced: synced) { print(error) }
            }
        } else if let error = Self.push(local: local, synced: synced) {
            throw FolderMirrorError.copyFailed(error)
        }
    }

    /// Stops mirroring `local`. Both copies keep their files.
    func stop(local: URL) throws {
        try setSynced(nil, for: local)
    }

    // MARK: Copying

    /// rsync options for both directions: newer file wins, nothing is ever
    /// deleted, and Finder's litter stays out.
    static let rsyncOptions = ["-a", "--update", "--exclude", ".DS_Store"]

    /// The rsync arguments that copy `source` into `destination`, merging
    /// folders by contents.
    static func rsyncArguments(_ source: URL, into destination: URL) -> [String] {
        var isDir: ObjCBool = false
        let folder = FileManager.default.fileExists(atPath: source.path, isDirectory: &isDir) && isDir.boolValue
        return rsyncOptions + (folder ? [source.path + "/", destination.path + "/"] : [source.path, destination.path])
    }

    /// Copies the synced copy's newer files into this Mac's folder. Returns an
    /// error message, or nil when it worked or there was nothing to copy.
    @discardableResult
    static func pull(local: URL, synced: URL) -> String? {
        guard FileManager.default.fileExists(atPath: synced.path) else { return nil }
        return copy(synced, into: local)
    }

    /// Copies this Mac's newer files into the synced copy.
    @discardableResult
    static func push(local: URL, synced: URL) -> String? {
        guard FileManager.default.fileExists(atPath: local.path) else { return nil }
        return copy(local, into: synced)
    }

    /// Pulls then pushes every mirrored folder. Returns the errors (also
    /// printed). Pulling into a folder only root can write to fails here —
    /// there's no one to ask for a password in the background — so that waits
    /// until the folder is synced again by hand.
    @discardableResult
    func syncAll() -> [String] {
        var errors: [String] = []
        for entry in entries() {
            let local = URL(fileURLWithPath: entry.local)
            let synced = URL(fileURLWithPath: entry.synced)
            // A synced copy that isn't there (an unplugged drive, Dropbox not
            // running) is skipped, never recreated empty.
            guard FileManager.default.fileExists(atPath: synced.deletingLastPathComponent().path) else { continue }
            if let error = Self.pull(local: local, synced: synced) { errors.append(error) }
            if let error = Self.push(local: local, synced: synced) { errors.append(error) }
        }
        errors.forEach { print($0) }
        return errors
    }

    /// Runs `syncAll` now and then every `interval`, until the calling task is cancelled.
    func keepInSync(every interval: Duration = FolderMirror.interval) async {
        while !Task.isCancelled {
            let mirror = self
            _ = await Task.detached(priority: .utility) { mirror.syncAll() }.value
            try? await Task.sleep(for: interval)
        }
    }

    // MARK: Helpers

    static func copy(_ source: URL, into destination: URL) -> String? {
        do {
            try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(),
                                                    withIntermediateDirectories: true)
        } catch {
            return "Couldn't create \(destination.path): \(error.localizedDescription)"
        }
        let task = Process()
        task.executableURL = URL(fileURLWithPath: "/usr/bin/rsync")
        task.arguments = rsyncArguments(source, into: destination)
        let pipe = Pipe()
        task.standardOutput = FileHandle.nullDevice
        task.standardError = pipe
        do { try task.run() } catch { return error.localizedDescription }
        // Drain before waiting: a full pipe would stall rsync.
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        task.waitUntilExit()
        guard task.terminationStatus != 0 else { return nil }
        return "Copying \(source.path) to \(destination.path) failed: \(String(data: data, encoding: .utf8) ?? "")"
    }

    /// If `url` is a symlink, replaces it with a real copy of what it points
    /// to (or with nothing, when that's gone), with the password when only root
    /// can change the folder it's in. The link's target is never touched.
    private func replaceLinkWithRealCopy(at url: URL) throws {
        let fm = FileManager.default
        guard let destination = try? fm.destinationOfSymbolicLink(atPath: url.path) else { return }
        let target = URL(fileURLWithPath: destination, relativeTo: url.deletingLastPathComponent())
            .standardizedFileURL
        let targetExists = fm.fileExists(atPath: target.path)
        do {
            try fm.removeItem(at: url) // the link itself, not its target
            if targetExists { try fm.copyItem(at: target, to: url) }
        } catch {
            var command = "/bin/rm \(shellQuoted(url.path))"
            if targetExists { command += " && /usr/bin/ditto \(shellQuoted(target.path)) \(shellQuoted(url.path))" }
            guard runPrivilegedShell(command) else {
                throw FolderMirrorError.copyFailed("couldn't replace the link at \(url.path): \(error.localizedDescription)")
            }
        }
    }

    private func makeDirectory(_ url: URL) throws {
        do {
            try FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
        } catch {
            guard runPrivilegedShell("/bin/mkdir -p \(shellQuoted(url.path))") else {
                throw FolderMirrorError.copyFailed("couldn't create \(url.path): \(error.localizedDescription)")
            }
        }
    }

    private func isDirectory(_ url: URL) -> Bool {
        var isDir: ObjCBool = false
        return FileManager.default.fileExists(atPath: url.path, isDirectory: &isDir) && isDir.boolValue
    }

    private static func standardized(_ url: URL) -> String {
        url.standardizedFileURL.path
    }
}
