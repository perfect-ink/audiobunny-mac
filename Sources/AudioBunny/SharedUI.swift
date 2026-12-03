import SwiftUI

// MARK: - Plugin format badge colour (shared: My Plugins list + Discover catalog)

/// The badge colour for a plugin format, so the My Plugins list and the Discover
/// catalog render AU / VST2 / VST3 identically. Accepts both the short labels the
/// catalog stores ("AU", "VST2", "VST3") and `PluginType.rawValue`
/// ("Audio Unit", "VST 2", "VST 3").
func pluginFormatColor(_ format: String) -> Color {
    switch format.uppercased().replacingOccurrences(of: " ", with: "") {
    case "AU", "AUDIOUNIT": return .blue
    case "VST2", "VST":     return .purple
    case "VST3":            return .indigo
    default:                return .secondary
    }
}

// MARK: - Separated rows (definition lists without a trailing rule)

/// A vertical stack of rows with hairline separators *between* rows only — never
/// a rule below the last row, which would otherwise double up against the edge
/// of an enclosing `GroupBox`.
struct SeparatedRows: View {
    let rows: [AnyView]

    init(rows: [AnyView]) {
        self.rows = rows
    }

    /// Convenience for a plain key/value list.
    init(pairs: [(String, String)], labelWidth: CGFloat = 140) {
        self.rows = pairs.map { label, value in
            AnyView(
                HStack(alignment: .top) {
                    Text(label)
                        .foregroundStyle(.secondary)
                        .frame(width: labelWidth, alignment: .leading)
                    Text(value)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.vertical, 6)
                .padding(.horizontal, 8)
            )
        }
    }

    var body: some View {
        VStack(spacing: 0) {
            ForEach(rows.indices, id: \.self) { i in
                if i != 0 { Divider() }
                rows[i]
            }
        }
    }
}

// MARK: - Accordion Header

/// A list section heading that opens and closes its rows. The arrow points down
/// while closed and turns to point up while open.
struct AccordionHeader: View {
    let title: String
    let isExpanded: Bool
    let toggle: () -> Void

    @State private var isHovered = false

    /// One down-pointing chevron, turned upside down while open, so the change
    /// can animate as a rotation instead of swapping symbols.
    static let symbol = "chevron.down"

    /// Open/close timing, inside the 150 to 300 ms the design rules allow.
    static let animation = Animation.easeInOut(duration: 0.2)

    static func arrowRotation(isExpanded: Bool) -> Double {
        isExpanded ? 180 : 0
    }

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 8) {
                Text(title)
                    .lineLimit(1)
                Spacer()
                Image(systemName: Self.symbol)
                    .rotationEffect(.degrees(Self.arrowRotation(isExpanded: isExpanded)))
            }
            .font(.subheadline.weight(.semibold))
            .foregroundStyle(isHovered ? .primary : .secondary)
            .padding(.vertical, 4)
            // No background fill: hovering only brightens the text and arrow.
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { isHovered = $0 }
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }
}

// MARK: - Section tabs (the second row under Discover, Library and Sync)

/// One choice in a `SectionTabBar`.
protocol SectionTab: CaseIterable, Identifiable, Hashable where AllCases: RandomAccessCollection {
    var title: String { get }
    var icon: String { get }
}

/// The row of section buttons under a top-level tab (Discover → Plugins,
/// Library → Presets, Sync → Settings…), so every tab switches sections the
/// same way.
struct SectionTabBar<Tab: SectionTab>: View {
    @Binding var selection: Tab

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                ForEach(Tab.allCases) { item in
                    Button {
                        selection = item
                    } label: {
                        Label(item.title, systemImage: item.icon)
                            .font(.system(size: 12, weight: .medium))
                            .padding(.horizontal, 14)
                            .padding(.vertical, 7)
                            .foregroundStyle(selection == item ? Color.accentColor : Color.secondary)
                            .background(
                                RoundedRectangle(cornerRadius: 7)
                                    .fill(selection == item ? Color.accentColor.opacity(0.15) : Color.clear)
                            )
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .focusable(false)
                    .accessibilityAddTraits(selection == item ? .isSelected : [])
                }
            }
            .frame(maxWidth: .infinity)
            .padding(.horizontal, 20)
            .padding(.vertical, 8)
            .background(.bar)

            Divider()
        }
    }
}
