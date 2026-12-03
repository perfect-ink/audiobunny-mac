# App Navigation

The Mac app's window is organized into three top-level tabs, each with its own row of sections underneath. It follows the product map in audiobunny-web `docs/product/plugins-and-presets.md`.

## What it does

| Tab | Sections | What's there |
|---|---|---|
| **Discover** | Plugins, Presets, Samples | The plugin catalog with one-click install, uploaded presets, and samples (coming soon) |
| **Library** | Plugins, Presets, Projects, Samples | What's on this Mac: My Plugins, the presets on disk grouped by plugin, My Projects, My Samples |
| **Sync** | Plugins, Presets, Settings | Plugins on each of your Macs and what projects are missing (signed in), preset folder sync, and Settings Sync |

- The tab and each tab's section are remembered on each Mac (`audiobunny.activeTab`, `audiobunny.librarySection`, `audiobunny.syncSection`, `audiobunny.discoverResource` in user defaults). The tab's raw values are the old ones (`browse`, `library`, `settingsSync`), so a Mac that was on Discover, My Plugins or Settings Sync opens in the same place.
- Sync Presets and Computers used to be sheets (from My Presets and My Plugins). They're full pages now: Sync → Presets and Sync → Plugins. The Computers button in Library → Plugins opens Sync → Plugins.
- Signed out, Sync → Plugins shows a sign-in prompt.
- "Show in My Plugins" from a plugin bundle's window switches to Library → Plugins.

## Code

- `ContentView.swift`: `AppTab`, `LibrarySection`, `SyncSection`, `libraryTab`, `syncTab`.
- `SharedUI.swift`: `SectionTab` and `SectionTabBar`, the section row every tab uses (Discover's `DiscoverResource` too).
- `LocalPresets.swift`: Library → Presets. `scanLocalPresets` finds each installed plugin's preset files in the folders Sync Presets finds (`locatePluginFolders`) and the folder drag-and-drop installs into, searching inside them. A file in two plugins' folders goes to the plugin whose folder is more specific. `LocalPresetLibrary` runs the scan off the main thread each time the section opens; `LocalPresetsView` lists plugins with counts, and each plugin's presets with Show in Finder.
- `PresetSyncView.swift` (`PresetSyncView`) and `ComputersView.swift` (`ComputersView`): the two former sheets.

## Tests

- `LocalPresetsTests`: standard and vendor folders, subfolders, a file in two plugins' folders, plugins without presets, folders listed.

## Known limits

- Library → Presets only finds the formats drag-and-drop knows (`presetFileExtensions`), in folders named for the plugin or its maker. Presets a plugin keeps somewhere else, or inside its own database, aren't listed. Ableton's own presets aren't listed.

- Discover → Presets shows uploaded presets, not the preset packs the web shows.
- There's no Sync overview yet, and no "install missing plugins" action.

## History

- Implemented 2026-12-03 at Alex's request. Written in a cloud session; `swift build` and `swift test` (234 tests, 0 failures) passed on Alex's Mac; with Library → Presets, 244 tests pass. Not clicked through in the running app yet. Not in a release yet.
