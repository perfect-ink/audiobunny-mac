# Settings Sync

Sync → Settings moves audio apps' and plugins' settings into a folder in iCloud Drive, Dropbox or anywhere else, and links them back (folders plug-in installers write into stay real and are copied both ways instead; see [audio_folder_sync.md](audio_folder_sync.md)). The README describes what it finds and how syncing works. This doc covers the screen.

## What it does

Laid out like Takeover's Sync Settings: apps on the left, one app's settings on the right, so only one app's folders are on screen at a time.

- **First run.** With no destination yet, the whole tab asks one question, "Where should your settings be kept?", with iCloud Drive, Dropbox and Choose Folder… buttons.
- **Header.** "Settings Sync" and a menu naming where settings are kept ("iCloud Drive", "Dropbox", or the folder's name). The menu shows the full path and has Reveal in Finder, Use iCloud Drive, Use Dropbox and Choose Folder…. Changing it is disabled while anything is synced, and the menu says so.
- **Sidebar.** A + button (sync a folder or file AudioBunny didn't find) and a search field above the list. Then:
  - **Suggested** with a count, when there's anything to suggest. Its page lists the suggestions with Sync All, dismiss buttons, and "Show N dismissed".
  - **Apps**: each audio app with settings found, with its icon.
  - **Plugins**: each plugin maker with at least one settings folder found, with a plugin's icon. Makers with nothing found aren't listed (this replaced the "Hide plugins with no settings found" checkbox).
  - **Other → Added by You**, when anything was added with +.
  - Each app and maker shows a green check when everything is synced, a half-filled circle when some is, and a dashed circle when none is.
- **Detail.** The selected app's or maker's icon, name, and how many settings folders (or plugins) it has, then one row per folder with Sync / Unlink / Stop Syncing, as before. A maker's page has Add Folder… and names its plugins with no settings folder found.
- The first entry is selected when nothing is, or when the selected one disappears (for example while searching).

## Code

- `SettingsSyncView.swift`: `SettingsSyncView` (header menu, first run, sidebar, detail pages), `SettingsSidebarEntry`, and `SettingsSyncRow` (one folder's row, unchanged apart from `showsDetail`).
- `AppSettingsSyncManager.swift`: `settingsSyncProgress` (the sidebar marker) and `settingsDestinationName` (the header's name for the destination), plus `AppSettingsSyncManager.destinationName`.

## Tests

- `AppSettingsSyncTests`: `testSyncProgressCountsSyncedFolders`, `testDestinationNameIsTheCloudDriveItIsIn`. The view itself has no automated tests.

## Known limits

- The selected entry isn't remembered between launches.
- There's no per-app Sync All; Sync All is on the Suggested page only.

## History

- Implemented 2026-12-04 at Alex's request ("make the settings area more like Takeover"), modelled on takeover-mac's `LinkItemListView` and `AppDetailView`. Written in a cloud session without a Swift compiler: not built, tested or clicked through on a Mac yet. Not in a release yet.
