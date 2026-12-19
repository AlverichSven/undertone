import SwiftUI

struct AppSidebar: View {
    @Binding var selectedView: ViewType

    var body: some View {
        ZStack(alignment: .trailing) {
            sidebarBackground
            sidebarDivider
            sidebarContent
        }
        .frame(width: 220)
        .frame(maxHeight: .infinity)
        .onAppear {
            ViewType.assertSidebarItemsCoverAllCases()
        }
    }

    @ViewBuilder
    private var sidebarContent: some View {
        if OrgEdition.isEnabled {
            OrgSidebarContent(selectedView: $selectedView)
        } else {
            VStack(spacing: 0) {
                sidebarSection(ViewType.primaryItems)
                    .padding(.top, 10)

                Spacer(minLength: 16)

                sidebarSection(ViewType.secondaryItems)
                    .padding(.bottom, 14)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
    }

    private var sidebarBackground: some View {
        ZStack {
            VisualEffectView(material: .sidebar, blendingMode: .behindWindow)
            if OrgEdition.isEnabled {
                // Darker glass like the recorder bar, with a faint glow of the accent at the bottom.
                Color(red: 0.05, green: 0.05, blue: 0.09).opacity(0.62)
                LinearGradient(
                    colors: [Color.clear, OrgAccent.violet.opacity(0.10), OrgAccent.teal.opacity(0.06)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
        }
        .ignoresSafeArea(.container, edges: .top)
    }

    private var sidebarDivider: some View {
        Rectangle()
            .fill(OrgEdition.isEnabled ? Color.white.opacity(0.07) : AppTheme.Border.control.opacity(0.55))
            .frame(width: 1)
            .ignoresSafeArea(.container, edges: .top)
    }

    private func sidebarSection(_ items: [ViewType]) -> some View {
        VStack(spacing: OrgEdition.isEnabled ? 6 : 3) {
            ForEach(items) { viewType in
                SidebarItemButton(
                    viewType: viewType,
                    isSelected: selectedView == viewType
                ) {
                    selectedView = viewType
                }
            }
        }
        .padding(.horizontal, 10)
    }
}

private extension ViewType {
    var title: LocalizedStringKey {
        if OrgEdition.isEnabled, let orgTitle {
            return LocalizedStringKey(orgTitle)
        }
        switch self {
        case .transcribeAudio:
            return "Transcribe"
        case .history:
            return "History"
        default:
            return LocalizedStringKey(rawValue)
        }
    }

    /// German titles of the organisation build.
    var orgTitle: String? {
        switch self {
        case .dashboard: return "Übersicht"
        case .history: return "Verlauf"
        case .transcribeAudio: return "Audio transkribieren"
        case .dictionary: return "Wörterbuch"
        case .settings: return "Einstellungen"
        case .audio: return "Mikrofon"
        default: return nil
        }
    }

    static var primaryItems: [ViewType] {
        OrgEdition.isEnabled
            ? [.dashboard, .history, .transcribeAudio, .dictionary]
            : upstreamPrimaryItems
    }

    static var secondaryItems: [ViewType] {
        OrgEdition.isEnabled ? [.settings, .audio] : upstreamSecondaryItems
    }

    static let upstreamPrimaryItems: [ViewType] = [
        .dashboard,
        .modes,
        .transcribeAudio,
        .history,
        .dictionary,
        .models,
        .audio,
    ]

    static let upstreamSecondaryItems: [ViewType] = [
        .settings,
        .license,
    ]

    static func assertSidebarItemsCoverAllCases() {
        #if DEBUG && !ORG_EDITION
            let sidebarItems = primaryItems + secondaryItems
            assert(Set(sidebarItems) == Set(allCases) && sidebarItems.count == allCases.count)
        #endif
    }

    var icon: String {
        if OrgEdition.isEnabled, self == .dashboard { return "square.grid.2x2.fill" }
        switch self {
        case .dashboard: return "gauge.medium"
        case .transcribeAudio: return "waveform.path"
        case .history: return "doc.text.fill"
        case .models: return "cpu"
        case .modes: return "sparkles.square.fill.on.square"
        case .audio: return "mic.fill"
        case .dictionary: return "text.book.closed.fill"
        case .settings: return "gearshape.fill"
        case .license: return "checkmark.seal.fill"
        }
    }

    var sidebarIconStyle: SidebarIconStyle {
        switch self {
        case .dashboard:
            return .init(background: AppTheme.Sidebar.dashboard)
        case .modes:
            return .init(background: AppTheme.Sidebar.modes)
        case .models:
            return .init(background: AppTheme.Sidebar.models)
        case .audio:
            return .init(background: OrgEdition.isEnabled ? AppTheme.Sidebar.license : AppTheme.Sidebar.fallback)
        case .dictionary:
            return .init(background: AppTheme.Sidebar.dictionary)
        case .history:
            return .init(background: AppTheme.Sidebar.audio)
        case .transcribeAudio:
            return .init(background: AppTheme.Sidebar.transcribeAudio)
        case .settings:
            return .init(background: AppTheme.Sidebar.fallback)
        case .license:
            return .init(background: AppTheme.Sidebar.license)
        }
    }
}

private struct SidebarIconStyle {
    let background: Color
    var foreground: Color = .white
}

private struct SidebarItemButton: View {
    let viewType: ViewType
    let isSelected: Bool
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            HStack(spacing: 9) {
                SidebarIconTile(
                    systemName: viewType.icon,
                    style: viewType.sidebarIconStyle
                )

                Text(viewType.title)
                    .font(
                        .system(
                            size: OrgEdition.isEnabled ? 15 : 13.5,
                            weight: OrgEdition.isEnabled
                                ? (isSelected ? .medium : .regular)
                                : (isSelected ? .semibold : .medium)))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .foregroundStyle(isSelected ? selectedForegroundColor : Color.primary)
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: OrgEdition.isEnabled ? 42 : 38)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(rowBackground)
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        }
        .buttonStyle(.plain)
        .help(viewType.title)
        .accessibilityLabel(viewType.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .animation(.easeInOut(duration: 0.12), value: isSelected)
    }

    private var rowBackground: some View {
        RoundedRectangle(cornerRadius: 10, style: .continuous)
            .fill(rowBackgroundColor)
            .overlay {
                RoundedRectangle(cornerRadius: 10, style: .continuous)
                    .strokeBorder(rowBorderColor, lineWidth: 1)
            }
    }

    private var rowBackgroundColor: Color {
        if isSelected {
            return Color(nsColor: .selectedContentBackgroundColor)
        }

        return .clear
    }

    private var rowBorderColor: Color {
        isSelected ? selectedForegroundColor.opacity(0.18) : .clear
    }

    private var selectedForegroundColor: Color {
        Color(nsColor: .alternateSelectedControlTextColor)
    }
}

private struct SidebarIconTile: View {
    let systemName: String
    let style: SidebarIconStyle

    var body: some View {
        ZStack {
            RoundedRectangle(cornerRadius: 6, style: .continuous)
                .fill(style.background)
                .overlay(alignment: .top) {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .fill(Color.white.opacity(0.18))
                        .frame(height: 11)
                        .blendMode(.screen)
                }
                .overlay {
                    RoundedRectangle(cornerRadius: 6, style: .continuous)
                        .strokeBorder(Color.white.opacity(0.24), lineWidth: 0.5)
                }
                .shadow(color: Color.black.opacity(0.18), radius: 1.2, y: 1)

            Image(systemName: systemName)
                .font(.system(size: 14.5, weight: .semibold))
                .symbolRenderingMode(.monochrome)
                .foregroundStyle(style.foreground)
                .shadow(color: Color.black.opacity(0.16), radius: 0.5, y: 0.5)
        }
        .frame(width: 24, height: 24)
    }
}

// MARK: - Organisation build sidebar

/// Sidebar of the organisation build in the style of the recorder bar: brand on top, items with
/// gradient badges, a sliding gradient highlight for the selected page and a hover glow.
private struct OrgSidebarContent: View {
    @Binding var selectedView: ViewType
    @Namespace private var namespace

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            brand
                .padding(.horizontal, 18)
                .padding(.top, 12)
                .padding(.bottom, 18)

            section(ViewType.primaryItems)

            Rectangle()
                .fill(Color.white.opacity(0.07))
                .frame(height: 1)
                .padding(.horizontal, 18)
                .padding(.vertical, 14)

            section(ViewType.secondaryItems)

            Spacer(minLength: 16)

            footer
                .padding(.horizontal, 18)
                .padding(.bottom, 16)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private var brand: some View {
        HStack(spacing: 10) {
            OrgIconBadge(systemName: "waveform", size: 28)
            Text("Undertone")
                .font(.system(size: 16, weight: .semibold))
                .foregroundColor(.white)
        }
    }

    private func section(_ items: [ViewType]) -> some View {
        VStack(spacing: 4) {
            ForEach(items) { viewType in
                OrgSidebarItem(
                    viewType: viewType,
                    isSelected: selectedView == viewType,
                    namespace: namespace
                ) {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        selectedView = viewType
                    }
                }
            }
        }
        .padding(.horizontal, 10)
    }

    private var footer: some View {
        VStack(alignment: .leading, spacing: 8) {
            OrgSidebarWaveLine()
                .frame(height: 14)
            Text("Alles bleibt auf diesem Mac")
                .font(.system(size: 11))
                .foregroundColor(.white.opacity(0.4))
        }
    }
}

private struct OrgSidebarItem: View {
    let viewType: ViewType
    let isSelected: Bool
    let namespace: Namespace.ID
    let action: () -> Void
    @State private var isHovering = false

    var body: some View {
        Button(action: action) {
            HStack(spacing: 11) {
                Image(systemName: viewType.icon)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundColor(.white.opacity(isSelected ? 1 : 0.72))
                    .frame(width: 26, height: 26)
                    .background(
                        RoundedRectangle(cornerRadius: 8, style: .continuous)
                            .fill(isSelected ? AnyShapeStyle(OrgAccent.diagonalGradient) : AnyShapeStyle(Color.white.opacity(isHovering ? 0.12 : 0.07)))
                    )
                    .shadow(color: isSelected ? OrgAccent.blue.opacity(0.4) : .clear, radius: 6, y: 2)

                Text(viewType.title)
                    .font(.system(size: 14, weight: isSelected ? .semibold : .regular))
                    .foregroundColor(.white.opacity(isSelected ? 1 : 0.74))
                    .lineLimit(1)

                Spacer(minLength: 0)
            }
            .padding(.leading, 8)
            .padding(.trailing, 10)
            .frame(height: 40)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background {
                if isSelected {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(
                            LinearGradient(
                                colors: [OrgAccent.violet.opacity(0.28), OrgAccent.blue.opacity(0.16)],
                                startPoint: .leading,
                                endPoint: .trailing
                            )
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 11, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.12), lineWidth: 1)
                        )
                        .matchedGeometryEffect(id: "selection", in: namespace)
                } else if isHovering {
                    RoundedRectangle(cornerRadius: 11, style: .continuous)
                        .fill(Color.white.opacity(0.05))
                }
            }
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            withAnimation(.easeOut(duration: 0.12)) { isHovering = hovering }
        }
        .help(viewType.title)
        .accessibilityLabel(viewType.title)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}

/// Thin static gradient waveform as a quiet signature at the bottom of the sidebar.
private struct OrgSidebarWaveLine: View {
    var body: some View {
        Canvas { graphics, size in
            let barWidth: CGFloat = 2
            let spacing: CGFloat = 2
            let step = barWidth + spacing
            let count = max(1, Int((size.width + spacing) / step))
            var bars = Path()
            for index in 0..<count {
                let x = Double(index)
                let level = 0.25 + 0.75 * abs(sin(x * 0.45) * cos(x * 0.17))
                let height = max(2, CGFloat(level) * size.height)
                let rect = CGRect(x: CGFloat(index) * step, y: (size.height - height) / 2, width: barWidth, height: height)
                bars.addRoundedRect(in: rect, cornerSize: CGSize(width: 1, height: 1))
            }
            graphics.fill(
                bars,
                with: .linearGradient(
                    Gradient(colors: [OrgAccent.violet, OrgAccent.blue, OrgAccent.teal]),
                    startPoint: .zero,
                    endPoint: CGPoint(x: size.width, y: 0)
                )
            )
        }
        .opacity(0.55)
    }
}
