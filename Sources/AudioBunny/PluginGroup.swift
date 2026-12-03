import Foundation

// Grouping for the My Plugins sidebar: same-name format variants merge into one
// row, and rows can be sectioned by manufacturer.
//
// Only Audio Units report a clean manufacturer name. A VST's `manufacturer` is
// whatever its Info.plist offered (info string, copyright line or bundle
// identifier), so headings are resolved here rather than used raw. The stored
// value is left alone because search and account sync read it.

enum PluginGroupPreference {
    static let byManufacturerKey = "audiobunny.library.groupByManufacturer"
}

struct ManufacturerSection {
    let manufacturer: String
    let groups: [[AudioPlugin]]
}

let unknownManufacturer = "Unknown"

/// Chunks a name-sorted list into runs of identically named plugins (e.g. the
/// AU and VST3 builds of one instrument).
func mergedByName(_ plugins: [AudioPlugin]) -> [[AudioPlugin]] {
    var groups: [[AudioPlugin]] = []
    for plugin in plugins {
        if let lastIndex = groups.indices.last,
           groups[lastIndex][0].name.caseInsensitiveCompare(plugin.name) == .orderedSame {
            groups[lastIndex].append(plugin)
        } else {
            groups.append([plugin])
        }
    }
    return groups
}

/// Sections `groups` by manufacturer, alphabetically with "Unknown" last.
/// `allPlugins` is the unfiltered library, so a heading doesn't change when a
/// filter hides the Audio Unit that supplied its name.
func manufacturerSections(_ groups: [[AudioPlugin]], allPlugins: [AudioPlugin]) -> [ManufacturerSection] {
    var auByPlugin: [String: String] = [:]
    for plugin in allPlugins where plugin.type == .audioUnit {
        let manufacturer = plugin.manufacturer.trimmingCharacters(in: .whitespacesAndNewlines)
        if !manufacturer.isEmpty { auByPlugin[plugin.name.lowercased()] = manufacturer }
    }
    // Sorted so an ambiguous prefix match resolves the same way every time.
    let auManufacturers = Set(auByPlugin.values).sorted()

    var sections: [String: (title: String, groups: [[AudioPlugin]])] = [:]
    for group in groups {
        guard let first = group.first else { continue }
        let title = auByPlugin[first.name.lowercased()]
            ?? resolvedManufacturer(first.manufacturer, auManufacturers: auManufacturers)
        sections[title.lowercased(), default: (title, [])].groups.append(group)
    }

    return sections.values
        .map { ManufacturerSection(manufacturer: $0.title, groups: $0.groups) }
        .sorted { a, b in
            if (a.manufacturer == unknownManufacturer) != (b.manufacturer == unknownManufacturer) {
                return b.manufacturer == unknownManufacturer
            }
            return a.manufacturer.localizedCaseInsensitiveCompare(b.manufacturer) == .orderedAscending
        }
}

/// A VST's raw manufacturer string, reduced to a vendor name and matched to the
/// spelling an installed Audio Unit uses ("com.xfer.serum2" → "Xfer Records").
func resolvedManufacturer(_ raw: String, auManufacturers: [String]) -> String {
    let name = cleanedManufacturer(raw)
    guard name != unknownManufacturer else { return name }

    func key(_ s: String) -> String { s.lowercased().filter { $0.isLetter || $0.isNumber } }
    let wanted = key(name)
    if let exact = auManufacturers.first(where: { key($0) == wanted }) { return exact }
    guard wanted.count >= 3 else { return name }
    return auManufacturers.first { au in
        // "Xfer" for "Xfer Records", or a longer legal name containing the AU's.
        key(au).hasPrefix(wanted) || (key(au).count >= 3 && wanted.hasPrefix(key(au)))
    } ?? name
}

private func cleanedManufacturer(_ raw: String) -> String {
    var text = raw.trimmingCharacters(in: .whitespacesAndNewlines)

    // Bundle identifier: the vendor is the part after the top-level domain.
    let parts = text.split(separator: ".")
    if !text.contains(" "), parts.count >= 3, (2...3).contains(parts[0].count), parts[0].allSatisfy(\.isLetter) {
        return parts[1].prefix(1).uppercased() + parts[1].dropFirst()
    }

    // Copyright line: keep what follows the marker, minus years and boilerplate.
    if let marker = text.range(of: #"copyright|©|\(c\)"#, options: [.regularExpression, .caseInsensitive]) {
        text = String(text[marker.upperBound...])
        for pattern in [#"copyright|©|\(c\)"#, #"all rights reserved.*"#,
                        #"\b(19|20)\d\d(\s*[-–]\s*(19|20)?\d\d)?\b"#, #"^[\s,.:;\-–]*(by\s+)?"#] {
            text = text.replacingOccurrences(of: pattern, with: "", options: [.regularExpression, .caseInsensitive])
        }
        text = text.trimmingCharacters(in: CharacterSet(charactersIn: " ,.:;-–"))
    }

    return text.isEmpty ? unknownManufacturer : text
}
