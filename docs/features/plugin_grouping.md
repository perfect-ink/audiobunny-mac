# Plugin Grouping

## What it does
- The **My Plugins** sidebar groups plugins into one section per manufacturer, alphabetically, with `Unknown` last. Each heading shows its row count.
- The **Group:** row under the type and status filters has two buttons: **Manufacturer** and **Type**. Type shows Instruments, Effects and Uncategorized sections instead.
- It is on by default, and the choice is remembered on each Mac (`audiobunny.library.groupByManufacturer` in user defaults).
- Clicking a heading closes or reopens its section. The rows slide open or closed and the arrow turns from down (closed) to up (open) over 200 ms; with Reduce Motion on in macOS, the section changes at once. Every section starts open, closed ones stay closed until the app quits, and "Show in My Plugins" reopens them all.
- Grouped or not, the formats of one plugin share a row.

## How the manufacturer is chosen
Code: `Sources/AudioBunny/PluginGroup.swift`.

1. If an installed Audio Unit has the same plugin name, its manufacturer is used.
2. Otherwise the VST's raw string is cleaned: a bundle identifier becomes its vendor part, and a copyright line loses the marker, years and "All rights reserved".
3. The result takes an installed Audio Unit manufacturer's spelling when the names match or one starts with the other.

The stored `AudioPlugin.manufacturer` is unchanged, so search, the detail view and account sync still see the raw value.

## Tests
`Tests/AudioBunnyTests/PluginGroupTests.swift`

## Known limits
- The VST cleanup is a heuristic. A VST with no Audio Unit counterpart and an unusual info string can get its own odd heading.

## History
- Implemented 2026-12-03. Not released.
