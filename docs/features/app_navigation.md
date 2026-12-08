# App Navigation

The Mac app's window is organized into three top-level tabs, each with its own row of sections underneath. It follows the product map in audiobunny-web `docs/product/plugins-and-presets.md`.

## What it does

| Tab | Sections | What's there |
|---|---|---|
| **Discover** | Plugins, Preset Packs, Uploaded Presets, Samples | The plugin catalog with one-click install, preset packs (the web's list) with packs for your plugins first, uploaded presets, and free sample packs (the web's list, filtered by sound type and genre, see [sample_packs.md](sample_packs.md)) |
| **Library** | Plugins, Presets, Projects, Samples | What's on this Mac: My Plugins, the presets on disk grouped by plugin, My Projects, My Samples |
| **Sync** | Overview, Plugins, Presets, Settings | Plugins missing on this Mac with Install, and whether presets and settings are synced; plugins on each of your Macs (signed in); preset folder sync; Settings Sync |

- The tab and each tab's section are remembered on each Mac (`audiobunny.activeTab`, `audiobunny.librarySection`, `audiobunny.syncSection`, `audiobunny.discoverResource` in user defaults). The tab's raw values are the old ones (`browse`, `library`, `settingsSync`), so a Mac that was on Discover, My Plugins or Settings Sync opens in the same place.
- Sync Presets and Computers used to be sheets (from My Presets and My Plugins). They're full pages now: Sync → Presets and Sync → Plugins. The Computers button in Library → Plugins opens Sync → Plugins.
- Signed out, Sync → Plugins shows a sign-in prompt.
- "Show in My Plugins" from a plugin bundle's window switches to Library → Plugins.

## Code

- `ContentView.swift`: `AppTab`, `LibrarySection`, `SyncSection`, `libraryTab`, `syncTab`.
- `SharedUI.swift`: `SectionTab` and `SectionTabBar`, the section row every tab uses (Discover's `DiscoverResource` too).
- `LocalPresets.swift`: Library → Presets. `scanLocalPresets` finds each installed plugin's preset files in the folders Sync Presets finds (`locatePluginFolders`) and the folder drag-and-drop installs into, searching inside them. A file in two plugins' folders goes to the plugin whose folder is more specific. `LocalPresetLibrary` runs the scan off the main thread each time the section opens; `LocalPresetsView` lists plugins with counts, and each plugin's presets with Show in Finder.
- `PresetPacks.swift`: Discover → Preset Packs. Loads `GET /api/v1/preset_packs` and splits it into packs for plugins on this Mac and the rest, matched with `presetPackMatchKey` (the server's `PresetPack.match_key`: version number at the end ignored, so Serum 2 gets Serum packs). Price filter and search. Get Pack opens the publisher's page; the page says to drag downloaded files onto the window.
- `SyncOverview.swift`: Sync → Overview. `missingPlugins` lists plugins this Mac's projects use that aren't installed, then plugins only your other Macs have (signed in), names compared ignoring case, spaces and punctuation. Each row offers Install when the catalog can download it, Website when it can't, and nothing when the plugin isn't in the catalog. Install N Free Plugins installs every one it can. Presets and Settings rows say whether a sync folder is set and open their page.
- `PresetSyncView.swift` (`PresetSyncView`) and `ComputersView.swift` (`ComputersView`): the two former sheets.

## Tests

- `PresetPacksTests`: match key, packs for installed plugins first, price and text filter, decoding the server's JSON.
- `SyncOverviewTests`: project plugins missing, other Macs' plugins once across formats and spellings, project needs first, nothing missing.
- `LocalPresetsTests`: standard and vendor folders, subfolders, a file in two plugins' folders, plugins without presets, folders listed.

## Known limits

- Library → Presets only finds the formats drag-and-drop knows (`presetFileExtensions`), in folders named for the plugin or its maker. Presets a plugin keeps somewhere else, or inside its own database, aren't listed. Ableton's own presets aren't listed.

- Preset packs are links: AudioBunny can't download a pack for you, since publishers want you on their page (and many ask for an email or account).
- Missing plugins only install by themselves when the catalog has a download link or GitHub release (free plugins). The rest link to their page, or show no button when they aren't in the catalog.
- Missing plugins are matched by name. A plugin renamed between versions ("Serum" vs "Serum 2") counts as missing.

## History

- Implemented 2026-12-03 at Alex's request. Written in a cloud session; `swift build` and `swift test` (234 tests, 0 failures) passed on Alex's Mac; with Library → Presets, 244 tests pass. Not clicked through in the running app yet. Not in a release yet.
- Preset Packs and Sync → Overview added 2026-12-05. `swift build` and `swift test` (254 tests, 0 failures) passed on Alex's Mac. Not clicked through in the running app yet. Not in a release yet.
