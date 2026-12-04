import Foundation
import SwiftUI

// MARK: - Preset packs (Discover → Preset Packs)

/// A pack of presets someone sells or gives away on their own site. Audio
/// Bunny links out to it; the files aren't hosted. Same list as the web's
/// /presets page (GET /api/v1/preset_packs).
struct PresetPack: Decodable, Identifiable, Hashable, Sendable {
    let slug: String
    let name: String
    let publisher: String
    let official: Bool
    let url: String
    let price: String?
    let isFree: Bool
    let signup: String
    let presetCount: Int?
    let description: String?
    let plugins: [PresetPackPlugin]

    var id: String { slug }

    enum CodingKeys: String, CodingKey {
        case slug, name, publisher, official, url, price, signup, description, plugins
        case isFree      = "is_free"
        case presetCount = "preset_count"
    }
}

struct PresetPackPlugin: Decodable, Hashable, Sendable {
    let name: String
}

struct PresetPackList: Decodable, Sendable {
    let packs: [PresetPack]
}

/// How packs are matched to plugins, the same rule as the server's
/// `PresetPack.match_key`: lower case, letters and digits only, and a version
/// number at the end dropped, so "Kontakt 7" matches a pack for "Kontakt" and
/// "Serum 2" one for "Serum".
func presetPackMatchKey(_ name: String) -> String {
    let key = String(name.lowercased().unicodeScalars
        .filter { $0.isASCII && CharacterSet.alphanumerics.contains($0) }
        .map(Character.init))
    guard let lastLetter = key.lastIndex(where: { $0.isLetter }) else { return key }
    return String(key[...lastLetter])
}

/// The packs for plugins on this Mac first, then the rest, each in the order
/// given. `pluginNames` are the installed plugins' names.
func splitPresetPacks(_ packs: [PresetPack], pluginNames: [String]) -> (mine: [PresetPack], others: [PresetPack]) {
    let keys = Set(pluginNames.map(presetPackMatchKey).filter { !$0.isEmpty })
    var mine: [PresetPack] = []
    var others: [PresetPack] = []
    for pack in packs {
        if pack.plugins.contains(where: { keys.contains(presetPackMatchKey($0.name)) }) {
            mine.append(pack)
        } else {
            others.append(pack)
        }
    }
    return (mine, others)
}

/// Packs matching `query` in their name, publisher, description or plugins,
/// and the price filter (nil for all).
func filterPresetPacks(_ packs: [PresetPack], query: String, free: Bool?) -> [PresetPack] {
    let q = query.trimmingCharacters(in: .whitespaces)
    return packs.filter { pack in
        if let free, pack.isFree != free { return false }
        guard !q.isEmpty else { return true }
        return ([pack.name, pack.publisher, pack.description ?? ""] + pack.plugins.map(\.name))
            .contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

extension APIClient {
    static func listPresetPacks() async throws -> [PresetPack] {
        let list: PresetPackList = try await getJSON("preset_packs")
        return list.packs
    }
}

// MARK: - View

enum PresetPackPrice: String, CaseIterable, Identifiable {
    case all = "All", free = "Free", paid = "Paid"
    var id: String { rawValue }
    var isFree: Bool? {
        switch self {
        case .all: return nil
        case .free: return true
        case .paid: return false
        }
    }
}

struct PresetPacksView: View {
    @EnvironmentObject var pluginManager: PluginManager
    @State private var packs: [PresetPack] = []
    @State private var error: String?
    @State private var searchText = ""
    @State private var price: PresetPackPrice = .all

    private var sections: (mine: [PresetPack], others: [PresetPack]) {
        splitPresetPacks(filterPresetPacks(packs, query: searchText, free: price.isFree),
                         pluginNames: pluginManager.plugins.map(\.name))
    }

    private var installedKeys: Set<String> {
        Set(pluginManager.plugins.map { presetPackMatchKey($0.name) })
    }

    var body: some View {
        VStack(spacing: 0) {
            TabActionBar(title: "Preset Packs") {
                Picker("Price", selection: $price) {
                    ForEach(PresetPackPrice.allCases) { Text($0.rawValue).tag($0) }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: 180)

                HStack(spacing: 6) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField("Search packs", text: $searchText)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, 10)
                .padding(.vertical, 6)
                .background(RoundedRectangle(cornerRadius: 8).fill(Color(nsColor: .controlBackgroundColor)))
                .frame(width: 220)
            }

            content
        }
        .task { await load() }
    }

    @ViewBuilder
    private var content: some View {
        if packs.isEmpty {
            if let error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Couldn't load preset packs: \(error)")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { Task { await load() } }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("Loading preset packs…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            let sections = sections
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    Text("Packs link to the publisher's site. Once you've downloaded one, drag its files onto this window and AudioBunny puts each preset in its plugin's folder.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    if !sections.mine.isEmpty {
                        packSection("For your plugins", sections.mine)
                    }
                    if !sections.others.isEmpty {
                        packSection(sections.mine.isEmpty ? "All packs" : "More packs", sections.others)
                    }
                    if sections.mine.isEmpty && sections.others.isEmpty {
                        Text("No packs match.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    }
                }
                .padding(20)
            }
        }
    }

    private func packSection(_ title: String, _ items: [PresetPack]) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("\(title) (\(items.count))")
                .font(.headline)
            LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)],
                      alignment: .leading, spacing: 12) {
                ForEach(items) { pack in
                    PresetPackCard(pack: pack, installedKeys: installedKeys)
                }
            }
        }
    }

    private func load() async {
        do {
            packs = try await APIClient.listPresetPacks()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct PresetPackCard: View {
    let pack: PresetPack
    let installedKeys: Set<String>

    private var signupNote: String? {
        switch pack.signup {
        case "email": return "Asks for your email"
        case "account": return "Needs a free account"
        default: return nil
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(alignment: .firstTextBaseline) {
                Text(pack.name).font(.headline)
                Spacer()
                Text(pack.isFree ? "Free" : (pack.price ?? "Paid"))
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(pack.isFree ? Color.green : Color.secondary)
            }
            HStack(spacing: 6) {
                Text(pack.publisher)
                if pack.official {
                    Label("Official", systemImage: "checkmark.seal.fill")
                        .labelStyle(.titleAndIcon)
                        .foregroundStyle(Color.accentColor)
                }
                if let count = pack.presetCount {
                    Text("· \(count) presets")
                }
            }
            .font(.caption)
            .foregroundStyle(.secondary)

            if let description = pack.description {
                Text(description)
                    .font(.callout)
                    .lineLimit(4)
            }

            HStack(spacing: 4) {
                ForEach(pack.plugins.prefix(4), id: \.name) { plugin in
                    let installed = installedKeys.contains(presetPackMatchKey(plugin.name))
                    Text(plugin.name)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4)
                            .fill(installed ? Color.accentColor.opacity(0.18) : Color.secondary.opacity(0.12)))
                        .foregroundStyle(installed ? Color.accentColor : Color.secondary)
                        .help(installed ? "Installed on this Mac" : "Not installed on this Mac")
                }
                if pack.plugins.count > 4 {
                    Text("+\(pack.plugins.count - 4)")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                        .help(pack.plugins.dropFirst(4).map(\.name).joined(separator: ", "))
                }
            }

            HStack {
                if let signupNote {
                    Text(signupNote).font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                Button {
                    if let url = URL(string: pack.url) { NSWorkspace.shared.open(url) }
                } label: {
                    Label("Get Pack", systemImage: "arrow.up.right.square")
                }
                .help("Open \(pack.publisher)'s page in your browser")
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 10)
            .strokeBorder(Color.secondary.opacity(0.15)))
    }
}
