import SwiftUI
import UniformTypeIdentifiers
import AppKit

// MARK: - Settings Sync tab

/// Moves audio apps' and plugins' settings into a destination folder (usually
/// in iCloud Drive or Dropbox) and links each one back to where its app
/// expects it. Folders plug-in installers write into (plug-ins, presets,
/// plugin makers' folders) aren't linked: they stay real and are copied both
/// ways with the destination (see `FolderMirror`).
///
/// Laid out like a settings-sync utility: apps and plugin makers on the left,
/// the selected one's settings folders on the right, and the destination
/// tucked into a menu at the top, so only one app's folders are on screen at
/// a time.
struct SettingsSyncView: View {
    @EnvironmentObject var syncManager: AppSettingsSyncManager
    @EnvironmentObject var pluginManager: PluginManager
    @State private var searchText = ""
    @State private var selection: SettingsSidebarEntry?
    @State private var showDestinationPicker = false
    @State private var showItemPicker = false
    /// The owner an item picked with `showItemPicker` gets added under.
    @State private var addingFor = otherSettingsOwner
    @State private var pendingAction: SettingsSyncAction?
    /// Suggestions waiting on the "Sync All" confirmation.
    @State private var pendingSyncAll: [SettingsSuggestion]?
    @State private var syncingAll = false

    private struct InstalledPlugin: Hashable {
        let name: String
        let manufacturer: String
        /// One of its bundles, for the icon.
        let fileURL: URL
    }

    /// Installed plugins by name — the AU/VST2/VST3 builds of one plugin share settings.
    private var installedPlugins: [InstalledPlugin] {
        var seen = Set<String>()
        return pluginManager.plugins
            .sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
            .filter { seen.insert($0.name.lowercased()).inserted }
            .map { InstalledPlugin(name: $0.name, manufacturer: $0.manufacturer, fileURL: $0.fileURL) }
    }

    /// The app or plugin bundle whose icon goes next to an owner's name.
    private func iconURL(forOwner owner: String) -> URL? {
        syncManager.appBundleURLs[owner]
            ?? installedPlugins.first { $0.name == owner }?.fileURL
    }

    private func matchesSearch(_ text: String) -> Bool {
        searchText.isEmpty || text.localizedCaseInsensitiveContains(searchText)
    }

    var body: some View {
        VStack(spacing: 0) {
            TabActionBar(title: "Settings Sync") {
                if syncManager.destination != nil {
                    destinationMenu
                }
            }

            if let error = syncManager.lastError {
                HStack(spacing: 6) {
                    Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.red)
                    Text(error).font(.caption).foregroundStyle(.red).textSelection(.enabled)
                    Spacer()
                }
                .padding(.horizontal, 16)
                .padding(.vertical, 8)
                Divider()
            }

            content
        }
        // Re-runs when the destination changes (so items another Mac already
        // moved there show up) and when a plugin scan finishes.
        .task(id: "\(syncManager.destination?.path ?? "")|\(pluginManager.plugins.count)") {
            await syncManager.discover(plugins: installedPlugins.map { (name: $0.name, manufacturer: $0.manufacturer) })
        }
        .fileImporter(isPresented: $showDestinationPicker, allowedContentTypes: [.folder]) { result in
            if case .success(let url) = result { syncManager.chooseDestination(url) }
        }
        .fileImporter(isPresented: $showItemPicker, allowedContentTypes: [.folder, .item]) { result in
            if case .success(let url) = result { syncManager.addCustomItem(at: url, owner: addingFor) }
        }
        .confirmationDialog(
            pendingAction?.title ?? "",
            isPresented: Binding(get: { pendingAction != nil }, set: { if !$0 { pendingAction = nil } }),
            titleVisibility: .visible
        ) {
            if let action = pendingAction {
                Button(actionButtonTitle(action), role: action.enabling ? nil : .destructive) {
                    Task {
                        if action.enabling {
                            await syncManager.enableSync(for: action.item)
                        } else {
                            await syncManager.disableSync(for: action.item)
                        }
                        pendingAction = nil
                    }
                }
                Button("Cancel", role: .cancel) { pendingAction = nil }
            }
        } message: {
            if let action = pendingAction {
                Text(confirmationMessage(action))
            }
        }
        .confirmationDialog(
            "Move and link \(pendingSyncAll?.count ?? 0) suggested settings?",
            isPresented: Binding(get: { pendingSyncAll != nil }, set: { if !$0 { pendingSyncAll = nil } }),
            titleVisibility: .visible
        ) {
            if let suggestions = pendingSyncAll {
                Button("Move and Link All") {
                    pendingSyncAll = nil
                    syncingAll = true
                    Task {
                        await syncManager.enableSync(for: suggestions)
                        syncingAll = false
                    }
                }
                Button("Cancel", role: .cancel) { pendingSyncAll = nil }
            }
        } message: {
            if let suggestions = pendingSyncAll {
                Text(syncAllMessage(suggestions))
            }
        }
    }

    // MARK: Destination

    /// Where settings are kept, as one menu: the cloud drives, any folder,
    /// and Reveal in Finder. Locked once anything is synced.
    private var destinationMenu: some View {
        let locked = !syncManager.hasDiscovered || syncManager.hasSyncedItems
        return Menu {
            if let destination = syncManager.destination {
                Text(destination.path)
                if syncManager.destinationAvailable {
                    Button("Reveal in Finder") { NSWorkspace.shared.activateFileViewerSelecting([destination]) }
                }
                Divider()
            }
            if locked && syncManager.hasSyncedItems {
                Text("Stop syncing everything to change where settings are kept.")
            }
            ForEach(CloudSyncProvider.allCases) { provider in
                Button("Use \(provider.displayName)") { syncManager.useProvider(provider) }
                    .disabled(locked || !syncManager.isAvailable(provider))
            }
            Button("Choose Folder…") { showDestinationPicker = true }
                .disabled(locked)
        } label: {
            Label {
                Text(syncManager.destinationName ?? "")
            } icon: {
                Image(systemName: syncManager.destinationAvailable ? "icloud" : "exclamationmark.icloud")
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .foregroundStyle(syncManager.destinationAvailable ? Color.primary : Color.orange)
        .help("Where synced settings are kept")
    }

    /// First run: pick where settings go before anything else is shown.
    private var chooseDestination: some View {
        VStack(spacing: 14) {
            Image(systemName: "icloud")
                .font(.system(size: 36, weight: .thin))
                .foregroundStyle(.secondary)
            Text("Where should your settings be kept?")
                .font(.title3)
            Text("AudioBunny keeps them in an “AudioBunny/Settings” folder there, so every Mac you sign in to shares them.")
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 380)
            HStack(spacing: 10) {
                ForEach(CloudSyncProvider.allCases) { provider in
                    Button(provider.displayName) { syncManager.useProvider(provider) }
                        .buttonStyle(.borderedProminent)
                        .disabled(!syncManager.isAvailable(provider))
                        .help(syncManager.isAvailable(provider) ? "" : "\(provider.displayName) isn't set up on this Mac")
                }
                Button("Choose Folder…") { showDestinationPicker = true }
                    .buttonStyle(.bordered)
            }
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    // MARK: Layout

    @ViewBuilder
    private var content: some View {
        if syncManager.destination == nil {
            chooseDestination
        } else if !syncManager.destinationAvailable {
            placeholder("externaldrive.badge.questionmark", "The folder your settings are kept in isn't there. Reconnect it or choose another from the menu above.")
        } else if !syncManager.hasDiscovered {
            VStack(spacing: 8) {
                ProgressView()
                Text("Looking for app and plugin settings…").foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            // Plain HStack, like My Plugins, so macOS doesn't add a
            // sidebar-collapse button to the title bar.
            HStack(spacing: 0) {
                sidebar
                    .frame(width: 230)
                Divider()
                detail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .onAppear(perform: ensureSelection)
            .onChange(of: sidebarEntries) { _ in ensureSelection() }
        }
    }

    // MARK: Sidebar

    private var appNames: [String] {
        Array(Set(syncManager.items.filter { $0.source == .audioApp }.map(\.owner)))
            .filter(matchesSearch)
            .sorted { $0.localizedStandardCompare($1) == .orderedAscending }
    }

    private var addedItems: [AppSettingsItem] {
        syncManager.items.filter { $0.owner == otherSettingsOwner && matchesSearch($0.relativePath) }
    }

    /// Every row in the sidebar, in order: what `selection` may point at.
    private var sidebarEntries: [SettingsSidebarEntry] {
        var entries: [SettingsSidebarEntry] = []
        if searchText.isEmpty && !syncManager.suggestions.isEmpty { entries.append(.suggested) }
        entries += appNames.map(SettingsSidebarEntry.app)
        entries += visiblePluginBrands.map { .maker($0.group.brand) }
        if !addedItems.isEmpty { entries.append(.added) }
        return entries
    }

    private func ensureSelection() {
        let entries = sidebarEntries
        if let selection, entries.contains(selection) { return }
        selection = entries.first
    }

    private var sidebar: some View {
        VStack(spacing: 0) {
            // Add and search sit above the list they change, as in Takeover.
            HStack(spacing: 8) {
                Button {
                    addingFor = otherSettingsOwner
                    showItemPicker = true
                } label: {
                    Image(systemName: "plus")
                        .frame(width: 24, height: 24)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.borderless)
                .help("Sync a folder or file AudioBunny didn't find on its own")

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 8)
                .padding(.vertical, 5)
                .background(RoundedRectangle(cornerRadius: 7).fill(Color(nsColor: .controlBackgroundColor)))
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 8)
            Divider()

            List(selection: $selection) {
                if searchText.isEmpty && !syncManager.suggestions.isEmpty {
                    sidebarRow(.suggested, title: "Suggested", icon: .symbol("sparkles"),
                               trailing: "\(syncManager.suggestions.count)")
                }

                let apps = appNames
                if !apps.isEmpty {
                    Section("Apps") {
                        ForEach(apps, id: \.self) { name in
                            sidebarRow(.app(name), title: name,
                                       icon: .bundle(syncManager.appBundleURLs[name], fallback: "app.dashed"),
                                       progress: progress(of: items(for: .app(name))))
                        }
                    }
                }

                let brands = visiblePluginBrands
                if !brands.isEmpty {
                    Section("Plugins") {
                        ForEach(brands, id: \.group.brand) { brand in
                            sidebarRow(.maker(brand.group.brand), title: brand.group.brand,
                                       icon: .bundle(brand.group.plugins.lazy.compactMap(iconURL(forOwner:)).first,
                                                     fallback: "puzzlepiece.extension"),
                                       progress: progress(of: brand.rows.map(\.item)))
                        }
                    }
                }

                if !addedItems.isEmpty {
                    Section("Other") {
                        sidebarRow(.added, title: "Added by You", icon: .symbol("folder"),
                                   progress: progress(of: addedItems))
                    }
                }
            }
            .listStyle(.sidebar)
        }
    }

    private enum SidebarIcon {
        case bundle(URL?, fallback: String)
        case symbol(String)
    }

    private func sidebarRow(_ entry: SettingsSidebarEntry, title: String, icon: SidebarIcon,
                            progress: SettingsSyncProgress? = nil, trailing: String? = nil) -> some View {
        HStack(spacing: 8) {
            switch icon {
            case .bundle(let url, let fallback):
                BundleIconView(url: url, fallback: fallback, size: 18)
            case .symbol(let name):
                Image(systemName: name).frame(width: 18, height: 18).foregroundStyle(.secondary)
            }
            Text(title).lineLimit(1)
            Spacer()
            if let trailing {
                Text(trailing).font(.caption).foregroundStyle(.secondary)
            }
            switch progress {
            case nil:
                EmptyView()
            case .unsynced?:
                Image(systemName: "circle.dashed").foregroundStyle(.secondary).help("Not synced")
            case .partial?:
                Image(systemName: "circle.lefthalf.filled").foregroundStyle(.green).help("Some settings synced")
            case .synced?:
                Image(systemName: "checkmark.circle.fill").foregroundStyle(.green).help("Synced")
            }
        }
        .tag(entry)
    }

    private func progress(of items: [AppSettingsItem]) -> SettingsSyncProgress {
        settingsSyncProgress(items.map(syncManager.status(for:)))
    }

    private func items(for entry: SettingsSidebarEntry) -> [AppSettingsItem] {
        switch entry {
        case .suggested: return syncManager.suggestions.map(\.item)
        case .app(let name): return syncManager.items.filter { $0.source == .audioApp && $0.owner == name }
        case .maker(let brand): return visiblePluginBrands.first { $0.group.brand == brand }?.rows.map(\.item) ?? []
        case .added: return addedItems
        }
    }

    // MARK: Detail

    @ViewBuilder
    private var detail: some View {
        switch selection {
        case .none:
            placeholder("magnifyingglass", searchText.isEmpty ? "No app or plugin settings found." : "Nothing matches “\(searchText)”.")
        case .suggested:
            suggestedDetail
        case .app(let name):
            detailPage(title: name, subtitle: folderCount(items(for: .app(name)).count), icon: .bundle(syncManager.appBundleURLs[name], fallback: "app.dashed"),
                       accessory: { EmptyView() }) {
                ForEach(items(for: .app(name))) { item in
                    SettingsSyncRow(item: item, title: item.detail, pendingAction: $pendingAction, showsDetail: false)
                }
            }
        case .maker(let brand):
            if let rows = visiblePluginBrands.first(where: { $0.group.brand == brand }) {
                makerDetail(rows)
            }
        case .added:
            detailPage(title: "Added by You", subtitle: "Folders and files you chose to sync", icon: .symbol("folder"),
                       accessory: { EmptyView() }) {
                ForEach(addedItems) { item in
                    SettingsSyncRow(item: item, title: (item.relativePath as NSString).lastPathComponent,
                                    pendingAction: $pendingAction,
                                    icon: .bundle(syncManager.localURL(for: item), fallback: "folder"))
                }
            }
        }
    }

    private func detailPage<Rows: View, Accessory: View>(
        title: String, subtitle: String, icon: SidebarIcon,
        @ViewBuilder accessory: () -> Accessory,
        @ViewBuilder rows: () -> Rows
    ) -> some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 12) {
                switch icon {
                case .bundle(let url, let fallback):
                    BundleIconView(url: url, fallback: fallback, size: 40)
                case .symbol(let name):
                    Image(systemName: name).font(.system(size: 26, weight: .light))
                        .frame(width: 40, height: 40).foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 2) {
                    Text(title).font(.title2.weight(.semibold)).lineLimit(1)
                    Text(subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1)
                }
                Spacer()
                accessory()
            }
            .padding(.horizontal, 20)
            .padding(.vertical, 16)

            List {
                rows()
            }
            .listStyle(.inset)
        }
    }

    private func folderCount(_ count: Int) -> String {
        count == 1 ? "1 settings folder" : "\(count) settings folders"
    }

    private func makerDetail(_ brand: PluginBrandRows) -> some View {
        let group = brand.group
        let count = group.plugins.count == 1 ? "1 plugin" : "\(group.plugins.count) plugins"
        return detailPage(
            title: group.brand, subtitle: count,
            icon: .bundle(group.plugins.lazy.compactMap(iconURL(forOwner:)).first, fallback: "puzzlepiece.extension"),
            accessory: {
                if group.brand != unknownPluginBrand {
                    Button("Add Folder…") {
                        addingFor = group.brand
                        showItemPicker = true
                    }
                    .help("Sync another \(group.brand) folder")
                }
            },
            rows: {
                ForEach(brand.rows) { row in
                    SettingsSyncRow(item: row.item,
                                    title: row.owners.filter { $0 != group.brand }.joined(separator: ", ")
                                        .nilIfEmpty ?? (row.item.relativePath as NSString).lastPathComponent,
                                    pendingAction: $pendingAction)
                }
                if !brand.withoutSettings.isEmpty {
                    Text("No settings folder found for \(brand.withoutSettings.joined(separator: ", "))")
                        .font(.caption).foregroundStyle(.secondary)
                }
            })
    }

    // MARK: Plugins

    /// One settings folder and every plugin of a brand it covers.
    private struct PluginFolderRow: Identifiable {
        let item: AppSettingsItem
        var owners: [String]
        var id: String { item.relativePath }
    }

    private struct PluginBrandRows {
        let group: PluginBrandGroup
        /// One row per settings folder, with every plugin of this brand it covers.
        let rows: [PluginFolderRow]
        /// This brand's plugins with no settings folder found.
        let withoutSettings: [String]
    }

    /// Plugin makers (A–Z) with at least one settings folder, matching the
    /// search. A maker matching the search shows all its plugins. Makers with
    /// no settings folder found aren't listed: there's nothing to sync.
    private var visiblePluginBrands: [PluginBrandRows] {
        let items = syncManager.items.filter { $0.source != .audioApp && $0.owner != otherSettingsOwner }
        return groupPluginsByBrand(installedPlugins.map { (name: $0.name, manufacturer: $0.manufacturer) })
            .compactMap { group in
                let plugins = matchesSearch(group.brand) ? group.plugins : group.plugins.filter(matchesSearch)
                guard !plugins.isEmpty else { return nil }
                // Folders added by hand under the brand's own name belong here too.
                let owners = Set(plugins + [group.brand])
                var rows: [PluginFolderRow] = []
                for item in items where owners.contains(item.owner) {
                    if let index = rows.firstIndex(where: { $0.item.relativePath == item.relativePath }) {
                        if !rows[index].owners.contains(item.owner) { rows[index].owners.append(item.owner) }
                    } else {
                        rows.append(PluginFolderRow(item: item, owners: [item.owner]))
                    }
                }
                guard !rows.isEmpty else { return nil }
                let covered = Set(rows.flatMap(\.owners))
                return PluginBrandRows(group: PluginBrandGroup(brand: group.brand, plugins: plugins),
                                       rows: rows, withoutSettings: plugins.filter { !covered.contains($0) })
            }
    }

    // MARK: Suggestions

    /// Settings of apps and plugins installed on this Mac that aren't synced
    /// yet, strongest first. They're also listed under their own app or maker.
    private var suggestedDetail: some View {
        let suggestions = syncManager.suggestions
        let dismissedCount = syncManager.dismissedSuggestionCount
        return detailPage(
            title: "Suggested", subtitle: "Based on the apps and plugins on this Mac", icon: .symbol("sparkles"),
            accessory: {
                if syncingAll {
                    ProgressView().controlSize(.small)
                } else if suggestions.count > 1 {
                    Button("Sync All") { pendingSyncAll = suggestions }
                        .buttonStyle(.borderedProminent)
                }
            },
            rows: {
                ForEach(suggestions) { suggestion in
                    SettingsSyncRow(item: suggestion.item,
                                    title: suggestion.owners.joined(separator: ", "),
                                    pendingAction: $pendingAction,
                                    icon: .bundle(suggestion.owners.lazy.compactMap(iconURL(forOwner:)).first,
                                                  fallback: suggestion.item.source == .audioApp ? "app.dashed" : "puzzlepiece.extension"),
                                    onDismiss: { syncManager.dismissSuggestion(suggestion) })
                }
                if dismissedCount > 0 {
                    Button("Show \(dismissedCount) dismissed") { syncManager.restoreDismissedSuggestions() }
                        .buttonStyle(.link)
                        .font(.caption)
                }
            })
    }

    private func syncAllMessage(_ suggestions: [SettingsSuggestion]) -> String {
        let names = suggestions.flatMap(\.owners)
        var message = "AudioBunny will move each one into the destination folder and put a link where it was. Anything another Mac already synced switches to that copy, keeping this Mac's as a backup. Quit these first: \(names.joined(separator: ", "))."
        if suggestions.contains(where: { syncManager.keepsRealFolder($0.item) }) {
            message += " Plugin folders that installers write into stay real folders here instead, copied both ways every 10 minutes."
        }
        let total = suggestions.reduce(Int64(0)) { $0 + (syncManager.sizes[$1.item.relativePath] ?? 0) }
        if total >= largeItemBytes {
            message += " That's \(formattedSize(total)) in all."
        }
        return message
    }

    private func placeholder(_ icon: String, _ text: String) -> some View {
        VStack(spacing: 8) {
            Image(systemName: icon)
                .font(.system(size: 32, weight: .thin))
                .foregroundStyle(.secondary)
            Text(text).foregroundStyle(.secondary).multilineTextAlignment(.center)
        }
        .padding(24)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private func actionButtonTitle(_ action: SettingsSyncAction) -> String {
        if syncManager.keepsRealFolder(action.item) { return action.enabling ? "Sync" : "Stop Syncing" }
        return action.enabling ? "Move and Link" : "Unlink"
    }

    private func confirmationMessage(_ action: SettingsSyncAction) -> String {
        let name = action.item.owner
        if syncManager.keepsRealFolder(action.item) {
            if !action.enabling {
                return "This stops copying \(name)'s folder. The folder on this Mac and the copy in the destination both keep their files."
            }
            var message = "Plug-in installers write into this folder and fail when it's a link, so it stays a real folder. AudioBunny copies newer files both ways between it and the destination now and every 10 minutes while it's open. Nothing is deleted on either side. If it's a link now, it's swapped for a real copy first."
            if action.item.relativePath.hasPrefix("/") {
                message += " You may be asked for your password, since only an administrator can write there."
            }
            if let size = syncManager.sizes[action.item.relativePath], size >= largeItemBytes {
                message += " This is \(formattedSize(size))."
            }
            return message
        }
        if !action.enabling {
            return "This copies \(name)'s settings back into a normal folder on this Mac. The copy in the destination is left alone, so other Macs linked to it keep working. Quit \(name) first."
        }
        if action.inDestination {
            return "These settings are already in the destination (moved there from another Mac). This Mac will switch to them; its own copy is kept as a backup next to the original. Quit \(name) first."
        }
        var message = "AudioBunny will move \(name)'s settings into the destination folder and put a link where they were, so \(name) keeps finding them. If a folder with the same name is already there, it's left alone and these go beside it. Quit \(name) first."
        if let size = syncManager.sizes[action.item.relativePath], size >= largeItemBytes {
            message += " This is \(formattedSize(size))."
        }
        return message
    }
}

/// A row in the Settings Sync sidebar.
enum SettingsSidebarEntry: Hashable {
    case suggested
    case app(String)
    case maker(String)
    case added
}

struct SettingsSyncAction {
    let item: AppSettingsItem
    let enabling: Bool
    let inDestination: Bool

    var title: String {
        enabling ? "Sync \(item.owner)?" : "Stop syncing \(item.owner)?"
    }
}

private extension String {
    var nilIfEmpty: String? { isEmpty ? nil : self }
}

/// Above this, the UI calls out how much will be moved.
let largeItemBytes: Int64 = 1_000_000_000

func formattedSize(_ bytes: Int64) -> String {
    ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
}

// MARK: - Row

struct SettingsSyncRow: View {
    @EnvironmentObject var syncManager: AppSettingsSyncManager
    let item: AppSettingsItem
    let title: String
    @Binding var pendingAction: SettingsSyncAction?
    /// Shown before the title.
    var icon: SettingsSyncRowIcon? = nil
    /// Why it's shown, for suggestions.
    var note: String? = nil
    /// Set for suggestions: hides this one.
    var onDismiss: (() -> Void)? = nil
    /// Off when the title already is the detail (an app's own page).
    var showsDetail = true

    var body: some View {
        let status = syncManager.status(for: item)
        let working = syncManager.isWorking(item)

        HStack(spacing: 10) {
            if case .bundle(let url, let fallback) = icon {
                BundleIconView(url: url, fallback: fallback, size: 24)
            }

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title).lineLimit(1)
                    if showsDetail {
                        Text(item.detail).font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    }
                    if let note {
                        Text(note)
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            .foregroundStyle(Color.accentColor)
                            .lineLimit(1)
                    }
                }
                Text(pathLine(status))
                    .font(.caption2)
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }

            Spacer()

            if case .notSynced(inDestination: false) = status,
               let size = syncManager.sizes[item.relativePath], size > 0 {
                Text(formattedSize(size))
                    .font(.caption2)
                    .foregroundStyle(size >= largeItemBytes ? Color.orange : Color.secondary)
            }

            statusView(status)

            if working {
                ProgressView().scaleEffect(0.6).frame(width: 16, height: 16)
            } else {
                switch status {
                case .notSynced(let inDestination):
                    Button("Sync") { pendingAction = SettingsSyncAction(item: item, enabling: true, inDestination: inDestination) }
                        .buttonStyle(.bordered)
                case .synced:
                    Button(syncManager.keepsRealFolder(item) ? "Stop Syncing" : "Unlink") {
                        pendingAction = SettingsSyncAction(item: item, enabling: false, inDestination: true)
                    }
                    .buttonStyle(.bordered)
                case .noDestination, .destinationMissing, .notFound, .linkedElsewhere:
                    EmptyView()
                }
                if item.isCustom && status != .synced {
                    Button {
                        syncManager.removeCustomItem(item)
                    } label: {
                        Image(systemName: "minus.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Remove from this list")
                }
                if let onDismiss {
                    Button {
                        onDismiss()
                    } label: {
                        Image(systemName: "xmark.circle")
                    }
                    .buttonStyle(.plain)
                    .foregroundStyle(.secondary)
                    .help("Don't suggest this")
                }
            }
        }
        .padding(.vertical, 3)
    }

    /// "~/Library/Application Support/FabFilter → FabFilter" once linked
    /// ("⇄" for a real folder copied both ways).
    private func pathLine(_ status: AppSettingsSyncStatus) -> String {
        let local = settingsDisplayPath(item.relativePath)
        if status == .synced, let remote = syncManager.remoteURL(for: item) {
            return "\(local) \(syncManager.keepsRealFolder(item) ? "⇄" : "→") \(remote.lastPathComponent)"
        }
        return local
    }

    @ViewBuilder
    private func statusView(_ status: AppSettingsSyncStatus) -> some View {
        switch status {
        case .noDestination, .destinationMissing:
            EmptyView()
        case .notFound:
            Text("Not on this Mac").font(.caption2).foregroundStyle(.tertiary)
        case .notSynced(let inDestination):
            Text(inDestination ? "In destination" : "Not Synced")
                .font(.caption2).foregroundStyle(.secondary)
                .help(inDestination ? "Another Mac already moved these settings into the destination." : "")
        case .synced:
            Label("Synced", systemImage: "checkmark.circle.fill")
                .font(.caption2).foregroundStyle(.green).labelStyle(.titleAndIcon)
        case .linkedElsewhere(let path):
            Label("Linked elsewhere", systemImage: "exclamationmark.triangle.fill")
                .font(.caption2).foregroundStyle(.orange)
                .help("Currently linked to \(path)")
        }
    }
}

// MARK: - Icons

enum SettingsSyncRowIcon {
    /// The Finder icon of an app, plugin, or folder, or `fallback` (an SF
    /// Symbol) when there's no URL or nothing is there.
    case bundle(URL?, fallback: String)
}

/// A file's Finder icon — an app's or plugin's own icon — falling back to an
/// SF Symbol when the file isn't on this Mac.
struct BundleIconView: View {
    let url: URL?
    let fallback: String
    var size: CGFloat = 16

    var body: some View {
        Group {
            if let image = url.flatMap(BundleIconCache.icon(for:)) {
                Image(nsImage: image).resizable().interpolation(.high)
            } else {
                Image(systemName: fallback)
                    .font(.system(size: size * 0.7))
                    .foregroundStyle(.secondary)
            }
        }
        .frame(width: size, height: size)
    }
}

/// NSWorkspace icons by path, so redrawing the list doesn't go back to disk.
enum BundleIconCache {
    private static let icons = NSCache<NSString, NSImage>()

    static func icon(for url: URL) -> NSImage? {
        let path = url.path
        if let icon = icons.object(forKey: path as NSString) { return icon }
        guard FileManager.default.fileExists(atPath: path) else { return nil }
        let icon = NSWorkspace.shared.icon(forFile: path)
        icons.setObject(icon, forKey: path as NSString)
        return icon
    }
}
