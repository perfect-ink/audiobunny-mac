import Foundation
import SwiftUI

// MARK: - Sync → Overview

/// A plugin this Mac doesn't have that one of its projects uses, or that
/// another of your Macs has.
struct MissingPlugin: Identifiable, Hashable, Sendable {
    let name: String
    let manufacturer: String?
    /// This Mac's projects that use it.
    let projects: [String]
    /// Your other Macs that have it.
    let computers: [String]

    var id: String { presetMatchKey(name) }
}

/// Plugins missing on this Mac: ones its projects use that aren't installed,
/// then ones only your other Macs have. Names are compared with case, spaces
/// and punctuation ignored, and all formats of a plugin count as one.
func missingPlugins(installed: [String],
                    projects: [(name: String, plugins: [(name: String, manufacturer: String?)])],
                    otherComputers: [(name: String, plugins: [(name: String, manufacturer: String)])]) -> [MissingPlugin] {
    let have = Set(installed.map(presetMatchKey))
    var order: [String] = []
    var entries: [String: (name: String, maker: String?, projects: [String], computers: [String])] = [:]

    func note(_ name: String, _ maker: String?, project: String? = nil, computer: String? = nil) {
        let key = presetMatchKey(name)
        guard !key.isEmpty, !have.contains(key) else { return }
        if entries[key] == nil {
            entries[key] = (name, nil, [], [])
            order.append(key)
        }
        if entries[key]!.maker == nil, let maker, !maker.isEmpty { entries[key]!.maker = maker }
        if let project, !entries[key]!.projects.contains(project) { entries[key]!.projects.append(project) }
        if let computer, !entries[key]!.computers.contains(computer) { entries[key]!.computers.append(computer) }
    }

    for project in projects {
        for plugin in project.plugins { note(plugin.name, plugin.manufacturer, project: project.name) }
    }
    for computer in otherComputers {
        for plugin in computer.plugins { note(plugin.name, plugin.manufacturer, computer: computer.name) }
    }

    return order.map { key in
        let e = entries[key]!
        return MissingPlugin(name: e.name, manufacturer: e.maker, projects: e.projects, computers: e.computers)
    }
    .sorted { a, b in
        if a.projects.isEmpty != b.projects.isEmpty { return !a.projects.isEmpty }
        return a.name.localizedStandardCompare(b.name) == .orderedAscending
    }
}

/// The catalog entry for a missing plugin, matched on its name.
func catalogEntry(for plugin: MissingPlugin, in catalog: [CatalogPlugin]) -> CatalogPlugin? {
    catalog.first { presetMatchKey($0.name) == plugin.id }
}

struct SyncOverviewView: View {
    @Binding var section: SyncSection
    @EnvironmentObject var pluginManager: PluginManager
    @EnvironmentObject var catalogManager: CatalogManager
    @EnvironmentObject var downloadManager: DownloadManager
    @EnvironmentObject var presetManager: PresetManager
    @EnvironmentObject var presetSyncManager: PresetSyncManager
    @EnvironmentObject var appSettingsSyncManager: AppSettingsSyncManager
    @EnvironmentObject var liveProjectManager: LiveProjectManager
    @EnvironmentObject var computerSyncManager: ComputerSyncManager

    private var otherComputers: [(name: String, plugins: [(name: String, manufacturer: String)])] {
        computerSyncManager.computers
            .filter { !computerSyncManager.isThisComputer($0) }
            .map { computer in
                (name: computer.name,
                 plugins: (computerSyncManager.pluginsByComputer[computer.id] ?? [])
                    .map { (name: $0.name, manufacturer: $0.manufacturer) })
            }
    }

    private var missing: [MissingPlugin] {
        let projects = liveProjectManager.folders.flatMap(\.projects).map { project in
            (name: project.name, plugins: project.plugins.map { (name: $0.name, manufacturer: $0.manufacturer) })
        }
        return missingPlugins(installed: pluginManager.plugins.map(\.name),
                              projects: projects,
                              otherComputers: presetManager.currentUser == nil ? [] : otherComputers)
    }

    private var installable: [CatalogPlugin] {
        missing.compactMap { catalogEntry(for: $0, in: catalogManager.catalogPlugins) }
            .filter { $0.isDownloadable && downloadManager.states[$0.id] == nil }
    }

    var body: some View {
        VStack(spacing: 0) {
            TabActionBar(title: "Sync Overview") {
                if !installable.isEmpty {
                    Button {
                        for plugin in installable { downloadManager.install(plugin) }
                    } label: {
                        Label("Install \(installable.count) Free Plugin\(installable.count == 1 ? "" : "s")",
                              systemImage: "arrow.down.circle")
                    }
                    .help("Download and install every missing plugin AudioBunny can install by itself")
                }
            }

            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    pluginsCard
                    statusCard(title: "Presets", icon: "music.note.list",
                               status: presetSyncManager.syncFolderURL.map { "Syncing preset folders with \(abbreviated($0))" }
                                   ?? "Preset folders aren't synced yet.",
                               isOn: presetSyncManager.syncFolderURL != nil,
                               button: "Open Preset Sync") { section = .presets }
                    statusCard(title: "Settings", icon: "gearshape.2",
                               status: appSettingsSyncManager.destination.map { "Syncing settings with \(abbreviated($0))" }
                                   ?? "App and plugin settings aren't synced yet.",
                               isOn: appSettingsSyncManager.destination != nil,
                               button: "Open Settings Sync") { section = .settings }
                }
                .padding(20)
            }
        }
        .task { await loadOtherComputers() }
    }

    private var pluginsCard: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    Label("Plugins", systemImage: "waveform").font(.headline)
                    Spacer()
                    if computerSyncManager.isLoadingComputers || !computerSyncManager.loadingPluginsForComputerIDs.isEmpty {
                        ProgressView().controlSize(.small)
                    }
                }

                if presetManager.currentUser == nil {
                    Text("Sign in to compare this Mac with your other Macs. Until then this only shows what your projects use.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                let missing = missing
                if missing.isEmpty {
                    Label("Nothing missing on this Mac.", systemImage: "checkmark.circle.fill")
                        .foregroundStyle(.green)
                } else {
                    Text("\(missing.count) plugin\(missing.count == 1 ? "" : "s") missing on this Mac")
                        .foregroundStyle(.secondary)
                    ForEach(missing) { plugin in
                        Divider()
                        MissingPluginRow(plugin: plugin,
                                         catalogPlugin: catalogEntry(for: plugin, in: catalogManager.catalogPlugins))
                    }
                }
            }
            .padding(8)
        }
    }

    private func statusCard(title: String, icon: String, status: String, isOn: Bool,
                            button: String, action: @escaping () -> Void) -> some View {
        GroupBox {
            HStack(spacing: 10) {
                Image(systemName: isOn ? "checkmark.circle.fill" : "circle.dashed")
                    .foregroundStyle(isOn ? Color.green : Color.secondary)
                VStack(alignment: .leading, spacing: 2) {
                    Label(title, systemImage: icon).font(.headline)
                    Text(status)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
                Spacer()
                Button(button, action: action)
            }
            .padding(8)
        }
    }

    private func loadOtherComputers() async {
        guard presetManager.currentUser != nil else { return }
        await computerSyncManager.loadComputers()
        for computer in computerSyncManager.computers where !computerSyncManager.isThisComputer(computer) {
            await computerSyncManager.loadPlugins(for: computer.id)
        }
    }

    private func abbreviated(_ url: URL) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.standardizedFileURL.path
        let path = url.standardizedFileURL.path
        return path.hasPrefix(home) ? "~" + path.dropFirst(home.count) : path
    }
}

private struct MissingPluginRow: View {
    let plugin: MissingPlugin
    let catalogPlugin: CatalogPlugin?
    @EnvironmentObject var downloadManager: DownloadManager

    private var reasons: String {
        var parts: [String] = []
        if !plugin.projects.isEmpty {
            let shown = plugin.projects.prefix(3).joined(separator: ", ")
            let more = plugin.projects.count > 3 ? " and \(plugin.projects.count - 3) more" : ""
            parts.append("Used in \(shown)\(more)")
        }
        if !plugin.computers.isEmpty {
            parts.append("On \(plugin.computers.joined(separator: ", "))")
        }
        return parts.joined(separator: " · ")
    }

    var body: some View {
        HStack(spacing: 10) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(plugin.name)
                    if let maker = plugin.manufacturer {
                        Text(maker).font(.caption).foregroundStyle(.secondary)
                    }
                }
                Text(reasons)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            Spacer()
            action
        }
    }

    @ViewBuilder
    private var action: some View {
        if let catalogPlugin {
            if let state = downloadManager.states[catalogPlugin.id] {
                if state.isFailed {
                    Button("Retry") {
                        downloadManager.dismissError(for: catalogPlugin.id)
                        downloadManager.install(catalogPlugin)
                    }
                    .help(state.label)
                } else {
                    HStack(spacing: 6) {
                        ProgressView(value: state.progressFraction).frame(width: 80)
                        Text(state.label).font(.caption).foregroundStyle(.secondary)
                    }
                }
            } else if catalogPlugin.isDownloadable {
                Button("Install") { downloadManager.install(catalogPlugin) }
                    .help("Download and install \(catalogPlugin.name)")
            } else if let url = URL(string: catalogPlugin.websiteURL) {
                Button("Website") { NSWorkspace.shared.open(url) }
                    .help("Open \(catalogPlugin.name)'s page to buy or download it")
            }
        }
    }
}
