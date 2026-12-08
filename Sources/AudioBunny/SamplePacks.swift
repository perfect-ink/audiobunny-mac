import Foundation
import SwiftUI

// MARK: - Sample packs (Discover → Samples)

/// A free sample pack or library on its publisher's site. Audio Bunny links
/// out to it; the files aren't hosted. Same list as the web's /samples page
/// (GET /api/v1/sample_packs).
struct SamplePack: Decodable, Identifiable, Hashable, Sendable {
    let slug: String
    let name: String
    let publisher: String
    let url: String
    let price: String?
    let isFree: Bool
    /// none, email or account; nil when the publisher's page doesn't say.
    let signup: String?
    let sampleCount: Int?
    /// What the page states, such as "Royalty-free"; nil when it states none.
    let license: String?
    let description: String?
    let genres: [String]
    let soundTypes: [String]

    var id: String { slug }

    enum CodingKeys: String, CodingKey {
        case slug, name, publisher, url, price, signup, license, description, genres
        case isFree      = "is_free"
        case sampleCount = "sample_count"
        case soundTypes  = "sound_types"
    }
}

/// The catalog plus its filter vocabularies, in display order.
struct SamplePackList: Decodable, Sendable {
    let genres: [String]
    let soundTypes: [String]
    let packs: [SamplePack]

    enum CodingKeys: String, CodingKey {
        case genres, packs
        case soundTypes = "sound_types"
    }
}

/// Packs tagged with `genre` and `soundType` (nil for any) whose name,
/// publisher or description matches `query`.
func filterSamplePacks(_ packs: [SamplePack], query: String, genre: String?, soundType: String?) -> [SamplePack] {
    let q = query.trimmingCharacters(in: .whitespaces)
    return packs.filter { pack in
        if let genre, !pack.genres.contains(genre) { return false }
        if let soundType, !pack.soundTypes.contains(soundType) { return false }
        guard !q.isEmpty else { return true }
        return [pack.name, pack.publisher, pack.description ?? ""]
            .contains { $0.localizedCaseInsensitiveContains(q) }
    }
}

extension APIClient {
    static func listSamplePacks() async throws -> SamplePackList {
        try await getJSON("sample_packs")
    }
}

// MARK: - View

struct SamplePacksView: View {
    @State private var list: SamplePackList?
    @State private var error: String?
    @State private var searchText = ""
    @State private var genre: String?
    @State private var soundType: String?

    private var packs: [SamplePack] {
        filterSamplePacks(list?.packs ?? [], query: searchText, genre: genre, soundType: soundType)
    }

    var body: some View {
        VStack(spacing: 0) {
            TabActionBar(title: "Free Samples") {
                if let list {
                    Picker("Sound", selection: $soundType) {
                        Text("All sounds").tag(String?.none)
                        ForEach(list.soundTypes, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 130)

                    Picker("Genre", selection: $genre) {
                        Text("All genres").tag(String?.none)
                        ForEach(list.genres, id: \.self) { Text($0).tag(String?.some($0)) }
                    }
                    .pickerStyle(.menu)
                    .labelsHidden()
                    .frame(width: 140)
                }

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
        if list == nil {
            if let error {
                VStack(spacing: 12) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.system(size: 32))
                        .foregroundStyle(.secondary)
                    Text("Couldn't load sample packs: \(error)")
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                    Button("Try Again") { Task { await load() } }
                }
                .padding(24)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ProgressView("Loading sample packs…")
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        } else {
            let packs = packs
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("Packs link to the publisher's site. Check each license before you release a track. Once downloaded, add the folder in Library → Samples.")
                        .font(.callout)
                        .foregroundStyle(.secondary)

                    if packs.isEmpty {
                        Text("No packs match.")
                            .foregroundStyle(.secondary)
                            .frame(maxWidth: .infinity)
                            .padding(.top, 40)
                    } else {
                        LazyVGrid(columns: [GridItem(.adaptive(minimum: 280), spacing: 12, alignment: .top)],
                                  alignment: .leading, spacing: 12) {
                            ForEach(packs) { SamplePackCard(pack: $0) }
                        }
                    }
                }
                .padding(20)
            }
        }
    }

    private func load() async {
        do {
            list = try await APIClient.listSamplePacks()
            error = nil
        } catch {
            self.error = error.localizedDescription
        }
    }
}

private struct SamplePackCard: View {
    let pack: SamplePack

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
                if let count = pack.sampleCount {
                    Text("· \(count.formatted()) samples")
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
                ForEach(pack.soundTypes, id: \.self) { type in
                    Text(type)
                        .font(.caption2.weight(.medium))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 4).fill(Color.secondary.opacity(0.12)))
                        .foregroundStyle(.secondary)
                }
            }

            Text(pack.license ?? "License: see publisher")
                .font(.caption)
                .foregroundStyle(.secondary)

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
