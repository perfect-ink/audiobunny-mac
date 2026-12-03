import Foundation
import SwiftUI

// MARK: - Presets on this Mac (Library → Presets)

/// One preset file on this Mac.
struct LocalPreset: Identifiable, Hashable, Sendable {
    let url: URL
    /// The file's name without its extension.
    var name: String { url.deletingPathExtension().lastPathComponent }
    /// The file extension in upper case ("FXP", "VITAL", "H2P").
    var format: String { url.pathExtension.uppercased() }
    var id: String { url.standardizedFileURL.path }
}

/// The presets one plugin has on this Mac, and the folders they were found in.
struct LocalPresetGroup: Identifiable, Hashable, Sendable {
    let pluginName: String
    let manufacturer: String
    let folders: [URL]
    let presets: [LocalPreset]
    var id: String { presetMatchKey(pluginName) }
}

/// Folders that can hold a plugin's presets: the ones Sync Presets finds
/// (`locatePluginFolders`) plus the folder drag-and-drop installs into, when
/// it exists. A folder inside another listed folder is dropped, since folders
/// are searched with everything inside them.
func localPresetFolders(for plugin: PresetPluginCandidate, home: URL) -> [URL] {
    var folders = locatePluginFolders(pluginName: plugin.name, manufacturer: plugin.manufacturer, home: home)
    let installFolder = presetInstallFolder(for: plugin, fileExtension: "", home: home)
    var isDir: ObjCBool = false
    if FileManager.default.fileExists(atPath: installFolder.path, isDirectory: &isDir), isDir.boolValue {
        folders.append(installFolder)
    }
    var paths: [String] = []
    var unique: [URL] = []
    for folder in folders {
        let path = folder.standardizedFileURL.path
        guard !paths.contains(path) else { continue }
        paths.append(path)
        unique.append(folder)
    }
    return unique.filter { folder in
        let path = folder.standardizedFileURL.path
        return !paths.contains { path.hasPrefix($0 + "/") }
    }
}

/// Preset files (see `presetFileExtensions`) anywhere inside `folder`, skipping
/// hidden files and the insides of packages. Stops after `limit` files so one
/// huge folder can't stall the scan.
func presetFiles(in folder: URL, limit: Int = 10_000) -> [URL] {
    guard let enumerator = FileManager.default.enumerator(
        at: folder, includingPropertiesForKeys: [.isRegularFileKey],
        options: [.skipsHiddenFiles, .skipsPackageDescendants]) else { return [] }
    var found: [URL] = []
    for case let url as URL in enumerator where isPresetFile(url) {
        found.append(url)
        if found.count >= limit { break }
    }
    return found
}

/// The presets each plugin has on this Mac, by plugin name. A file found in
/// more than one plugin's folders (Serum's folder search also matches
/// "Serum 2 Presets") goes to the plugin whose folder is the most specific,
/// the longest path. Plugins without presets are left out.
func scanLocalPresets(plugins: [PresetPluginCandidate], home: URL) -> [LocalPresetGroup] {
    var owner: [String: (plugin: String, depth: Int, url: URL)] = [:]
    var folders: [String: [URL]] = [:]
    for plugin in plugins {
        let pluginFolders = localPresetFolders(for: plugin, home: home)
        folders[plugin.matchKey] = pluginFolders
        for folder in pluginFolders {
            let depth = folder.standardizedFileURL.path.count
            for file in presetFiles(in: folder) {
                let path = file.standardizedFileURL.path
                if let current = owner[path], current.depth >= depth { continue }
                owner[path] = (plugin.matchKey, depth, file)
            }
        }
    }

    var byPlugin: [String: [LocalPreset]] = [:]
    for entry in owner.values {
        byPlugin[entry.plugin, default: []].append(LocalPreset(url: entry.url))
    }

    return plugins.compactMap { plugin -> LocalPresetGroup? in
        guard let presets = byPlugin[plugin.matchKey], !presets.isEmpty else { return nil }
        let sorted = presets.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        let usedFolders = (folders[plugin.matchKey] ?? []).filter { folder in
            let prefix = folder.standardizedFileURL.path + "/"
            return sorted.contains { $0.id.hasPrefix(prefix) }
        }
        return LocalPresetGroup(pluginName: plugin.name, manufacturer: plugin.manufacturer,
                                folders: usedFolders, presets: sorted)
    }
    .sorted { $0.pluginName.localizedStandardCompare($1.pluginName) == .orderedAscending }
}

// MARK: - Library

/// Scans this Mac's preset folders for the installed plugins.
@MainActor
final class LocalPresetLibrary: ObservableObject {
    @Published private(set) var groups: [LocalPresetGroup] = []
    @Published private(set) var isScanning = false
    @Published private(set) var hasScanned = false

    func scan(pluginManager: PluginManager) async {
        guard !isScanning else { return }
        isScanning = true
        while pluginManager.isScanning { try? await Task.sleep(for: .milliseconds(300)) }
        let inputs = pluginManager.presetCandidateInputs
        let home = FileManager.default.homeDirectoryForCurrentUser
        let groups = await Task.detached(priority: .userInitiated) {
            scanLocalPresets(plugins: presetCandidates(from: inputs), home: home)
        }.value
        self.groups = groups
        isScanning = false
        hasScanned = true
    }
}

extension PluginManager {
    /// The scanned plugins in the shape `presetCandidates(from:)` takes.
    var presetCandidateInputs: [(name: String, manufacturer: String, type: PluginType,
                                 fileURL: URL, auCodes: AUCodeKey?)] {
        plugins.map { plugin in
            (name: plugin.name, manufacturer: plugin.manufacturer, type: plugin.type,
             fileURL: plugin.fileURL,
             auCodes: plugin.audioComponentDescription.map {
                 AUCodeKey(type: auCodeString($0.componentType),
                           subtype: auCodeString($0.componentSubType),
                           manufacturer: auCodeString($0.componentManufacturer))
             })
        }
    }
}

// MARK: - View

struct LocalPresetsView: View {
    @EnvironmentObject var pluginManager: PluginManager
    @EnvironmentObject var library: LocalPresetLibrary
    @State private var searchText = ""
    @State private var selectedGroupID: String?

    private var filteredGroups: [LocalPresetGroup] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty else { return library.groups }
        return library.groups.filter { group in
            group.pluginName.localizedCaseInsensitiveContains(query)
                || group.presets.contains { $0.name.localizedCaseInsensitiveContains(query) }
        }
    }

    private var selectedGroup: LocalPresetGroup? {
        filteredGroups.first { $0.id == selectedGroupID } ?? filteredGroups.first
    }

    var body: some View {
        VStack(spacing: 0) {
            TabActionBar(title: "My Presets") {
                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search presets", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                .frame(width: 220)

                Button {
                    Task { await library.scan(pluginManager: pluginManager) }
                } label: {
                    Label("Refresh", systemImage: "arrow.clockwise")
                }
                .disabled(library.isScanning)
                .help("Look for presets again")
            }

            content
        }
        // Every time the tab opens, so presets installed since (dragged in,
        // or added in a plugin) show up. The last list stays up meanwhile.
        .task { await library.scan(pluginManager: pluginManager) }
    }

    @ViewBuilder
    private var content: some View {
        if library.groups.isEmpty {
            if library.isScanning || !library.hasScanned {
                ProgressView("Looking for presets…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                emptyState
            }
        } else {
            HStack(spacing: 0) {
                pluginList
                    .frame(width: 300)
                Divider()
                if let group = selectedGroup {
                    LocalPresetGroupDetail(group: group, searchText: searchText)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    Text("No presets match \"\(searchText)\"")
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                }
            }
        }
    }

    private var pluginList: some View {
        List(selection: Binding(get: { selectedGroup?.id }, set: { selectedGroupID = $0 })) {
            ForEach(filteredGroups) { group in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(group.pluginName)
                        Text(group.manufacturer)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text("\(group.presets.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .tag(group.id)
            }
        }
        .listStyle(.sidebar)
    }

    private var emptyState: some View {
        VStack(spacing: 12) {
            Image(systemName: "music.note.list")
                .font(.system(size: 40))
                .foregroundStyle(.secondary)
            Text("No presets found for your plugins")
                .font(.title3).fontWeight(.semibold)
            Text("Drag preset files onto this window to install them into the right plugin's folder.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 420)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct LocalPresetGroupDetail: View {
    let group: LocalPresetGroup
    let searchText: String

    private var presets: [LocalPreset] {
        let query = searchText.trimmingCharacters(in: .whitespaces)
        guard !query.isEmpty, !group.pluginName.localizedCaseInsensitiveContains(query) else { return group.presets }
        return group.presets.filter { $0.name.localizedCaseInsensitiveContains(query) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 6) {
                Text(group.pluginName).font(.title2).fontWeight(.semibold)
                Text("\(group.presets.count) preset\(group.presets.count == 1 ? "" : "s") by \(group.manufacturer)")
                    .foregroundStyle(.secondary)
                ForEach(group.folders, id: \.self) { folder in
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([folder])
                    } label: {
                        Label(abbreviatedPath(folder), systemImage: "folder")
                            .font(.caption)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    .buttonStyle(.link)
                    .help("Show this folder in Finder")
                }
            }
            .padding(20)

            Divider()

            List(presets) { preset in
                HStack(spacing: 10) {
                    Text(preset.format)
                        .font(.system(size: 10, weight: .semibold))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.15)))
                        .foregroundStyle(.secondary)
                    Text(preset.name)
                        .lineLimit(1)
                    Spacer()
                    Button {
                        NSWorkspace.shared.activateFileViewerSelecting([preset.url])
                    } label: {
                        Image(systemName: "magnifyingglass.circle")
                    }
                    .buttonStyle(.borderless)
                    .help("Show in Finder")
                }
            }
            .listStyle(.inset)
        }
    }

    private func abbreviatedPath(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}
