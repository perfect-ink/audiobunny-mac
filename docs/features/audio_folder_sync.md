# Audio Folder Sync

Plug-in, preset and plugin makers' folders sync between Macs as real folders copied both ways, never as links, because plug-in installers can't write through a link.

## What it does

- **Which folders stay real** (`requiresRealFolder` in `FolderMirror.swift`): anything in the system `/Library`, and in the home folder `~/Library/Audio` (Plug-Ins, Presets), `~/Library/Arturia`, and the Arturia, Native Instruments, u-he and Valhalla DSP folders in `~/Library/Application Support`. In Settings Sync, every plugin's own `~/Library/Application Support` folder stays real too (`AppSettingsItem.keepsRealFolder`).
- **Sync** on one of those, in Settings Sync or in Sync Presets, doesn't move anything. It copies the synced copy's newer files into this Mac's folder (asking for the password when only an administrator can write there, as in `/Library`), then copies this Mac's newer files out in the background. Newer file wins, nothing is ever deleted on either side, and `.DS_Store` stays out (`rsync -a --update --exclude .DS_Store`).
- **Every 10 minutes** while AudioBunny is open, and at launch, every mirrored folder is pulled then pushed (`FolderMirror.keepInSync`, started from `AudioBunnyApp`). In the background it can't ask for a password, so a pull into a folder only root can write to waits until the folder is synced again from the list. A synced copy that isn't there (an unplugged drive) is skipped, never recreated empty.
- **Links are turned back into real folders.** Sync on a folder that is a link (made by an older AudioBunny, by Takeover, or by hand) first swaps the link for a real copy of what it points to; the target is left alone. After every Settings Sync discovery and every Sync Presets load, links AudioBunny itself made to an item's own folder in the destination are converted automatically.
- **Links left anywhere installers write are flagged.** A banner under the tab bar lists every link in a vendor folder of `/Library/Application Support`, anywhere in `/Library/Audio` or `~/Library/Audio` (down to single plug-ins and preset folders), `/Library/Arturia`, and the home folders above, including links whose target is gone. Links inside `/Library` that point elsewhere in `/Library` or into `/System` are macOS's own and left out. **Make Real Folders** swaps each for a real copy of its target (an empty folder when the target is gone), leaving the target alone; links in `/Library` are all done after one password prompt. The check runs when the window opens and whenever AudioBunny comes back to the front. This catches links Takeover made that AudioBunny never tracked, which `convertLinksToRealFolders` doesn't touch.
- **Refusals.** A folder with a link inside it isn't mirrored (sync that inner folder's own way first, or unsync it). Whole `/Library`, `/Library/Audio`, `/Library/Application Support`, `~/Library` and `~/Library/Audio` are too broad. Linking (`linkAppSettings`, `linkPresetDirectory`) refuses any folder that must stay real.
- **Stop Syncing** just stops the copying. Both copies keep their files.
- **Settings Sync lists the whole plug-in and preset folders** from the catalog: Library Audio Plug-Ins (`/Library/Audio/Plug-Ins`), User Audio Plug-Ins, Library Audio Presets and User Audio Presets. They're never suggested (`"suggest": false`), since they can be gigabytes. The catalog also lists makers' system folders: Arturia (`/Library/Arturia`, `~/Library/Arturia`, `~/Library/Application Support/Arturia`), each Native Instruments product's `/Library/Application Support/Native Instruments/<plugin>` folder, and the u-he and Valhalla DSP folders in `/Library/Application Support`. Catalog paths and "Add Folder or File…" accept `/Library/…` folders; they're stored as absolute paths.

## Why

Plug-in installers run as root through macOS's installd. When a folder they write to is a link, macOS checks the link's target: root isn't allowed into iCloud Drive without Full Disk Access ("Operation not permitted"), and installers also failed when the link pointed into `/Users/Shared`, a folder any user can write to. Some installers also reset the folder's owner or replace the link with a real folder. Takeover hit all of this in November 2026, moved to real folders copied both ways, then handed audio over to AudioBunny on 2026-12-02. This is that logic, brought over.

## Code

- `FolderMirror.swift`: `requiresRealFolder`, `isMirrorableFolder`, `containsSymlink`, and `FolderMirror` (per-Mac state in `~/Library/Application Support/AudioBunny/mirrored-folders.json`; `start`, `stop`, `pull`, `push`, `syncAll`, `keepInSync`).
- `InstallerFolderLinks.swift`: `findInstallerFolderLinks`, `makeInstallerFoldersReal`, `InstallerFolderCheck` and `InstallerFolderLinksBanner` (shown from `ContentView`).
- `PrivilegedShell.swift`: `runPrivilegedShell` (the macOS password dialog via `osascript`), shared with plugin disabling.
- `AppSettingsSyncManager`: `keepsRealFolder`, `mirroredSettingsStatus`, `validateMirroredSettingsPath`, `convertLinksToRealFolders`, and the mirror branches in `enableSync` and `disableSync`. `settingsLocalURL` and `settingsDisplayPath` handle absolute `/Library` paths.
- `PresetSyncManager`: `keepsRealFolder`, `convertLinksToRealFolders`, and the mirror branches in `status`, `enableSync` and `disableSync`.

## Tests

- `FolderMirrorTests`: which folders stay real, too-broad folders, copying both ways with nothing deleted, newer file wins, links turned into real folders, a link inside refused, empty start, stop, a missing synced copy skipped, per-folder state.
- `InstallerFolderLinksTests`: broken and cloud links found where installers write, `/Library`-internal links and bundle insides left out, real copies and empty folders put back with targets untouched, root-only links batched into one password prompt.
- `AppSettingsSyncManagerTests`: `testInstallerFoldersAreMirroredNotLinked`, `testDiscoveryTurnsOldLinksIntoMirroredRealFolders`, `testLinkingRefusesInstallerFolders`, and the suggestions test checks a plugin folder is mirrored.
- `PresetSyncManagerTests`: `testPresetFoldersInstallersWriteIntoAreMirroredNotLinked`, `testOldPresetLinksBecomeMirroredRealFolders`.

## Known limits

- Deleting a plug-in on one Mac doesn't delete it from the synced copy, so the next pull brings it back. Delete it from both places.
- Changes reach the other side within 10 minutes, and only while AudioBunny is open (there's no background agent).
- Files only root can read aren't pushed; rsync logs them.
- A big first pull (a new Mac restoring gigabytes of plug-ins) runs while the row shows its spinner.
- If User Audio Presets is synced as a whole and Sync Presets also syncs a plugin's folder inside it, that folder is copied to both places.

## History

- Implemented 2026-12-03, porting Takeover's removed audio folder mirroring (Takeover 0610acc, removed in 6aa6879) at Alex's request. The sync code and its tests (FolderMirror, Settings Sync, Sync Presets: 83 tests) were built and run with Swift 6.0.3 on Linux; the one failure there, `testInstalledAppBundlesRecordWhereEachAppIs`, is a Linux-only trailing-slash difference in untouched code. The SwiftUI views weren't compiled (no macOS here), nothing was tried on a Mac, and no plug-in installer was run against it. Not in a release yet.
- 2026-12-03: Guitar Rig 6 wouldn't install from Native Access on Alex's Mac. `/Library/Application Support/Native Instruments` was a link Takeover made on 2026-11-15 into iCloud Drive (`Takeover/Native Instruments/Root Application Support`), and that target no longer existed, so installers had nowhere to write; `~/Library/Application Support/Native Instruments` was also a link into iCloud. Neither was an item AudioBunny tracked, so nothing converted them. Added the installer folder link banner. Tests run on macOS (238 pass) and the scan found exactly those two links on that Mac; the banner wasn't looked at in the running app yet, and Guitar Rig 6 wasn't reinstalled yet.
