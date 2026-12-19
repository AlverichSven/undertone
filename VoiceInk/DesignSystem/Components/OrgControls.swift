import SwiftUI

/// Shared look of the organisation build (Undertone): the violet → blue → teal gradient of the
/// recorder waveform, glass cards, rows with hairlines and gradient switches.
enum OrgAccent {
    static let violet = Color(red: 0.43, green: 0.36, blue: 1.0)
    static let blue = Color(red: 0.25, green: 0.67, blue: 1.0)
    static let teal = Color(red: 0.16, green: 0.88, blue: 0.82)

    static let gradient = LinearGradient(
        colors: [violet, blue, teal],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let diagonalGradient = LinearGradient(
        colors: [violet, blue, teal],
        startPoint: .topLeading,
        endPoint: .bottomTrailing
    )

    /// Softer variant for selected backgrounds (tabs, highlighted rows).
    static let softGradient = LinearGradient(
        colors: [violet.opacity(0.55), blue.opacity(0.45)],
        startPoint: .leading,
        endPoint: .trailing
    )

    static let hairline = Color.white.opacity(0.06)
}

// MARK: - Card

/// Glass card with a gradient icon badge and a title. Rows inside draw their own hairline on top.
struct OrgSettingsCard<Content: View>: View {
    let title: String
    var icon: String? = nil
    var footer: String? = nil
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            VStack(alignment: .leading, spacing: 0) {
                HStack(spacing: 10) {
                    if let icon {
                        OrgIconBadge(systemName: icon)
                    }
                    Text(title)
                        .font(.system(size: 14, weight: .semibold))
                    Spacer(minLength: 0)
                }
                .padding(.horizontal, 16)
                .padding(.top, 12)
                .padding(.bottom, 10)

                VStack(alignment: .leading, spacing: 0) {
                    content()
                }
            }
            .font(.system(size: 13, weight: .regular))
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(OrgCardBackground())
            .clipShape(RoundedRectangle(cornerRadius: OrgStyle.cardRadius, style: .continuous))

            if let footer {
                Text(footer)
                    .font(.system(size: 12, weight: .regular))
                    .foregroundColor(OrgStyle.secondaryText)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.horizontal, 4)
            }
        }
    }
}

/// Small rounded square with the accent gradient and a white SF Symbol.
struct OrgIconBadge: View {
    let systemName: String
    var size: CGFloat = 26

    var body: some View {
        Image(systemName: systemName)
            .font(.system(size: size * 0.46, weight: .semibold))
            .foregroundColor(.white)
            .frame(width: size, height: size)
            .background(
                RoundedRectangle(cornerRadius: size * 0.3, style: .continuous)
                    .fill(OrgAccent.diagonalGradient)
            )
            .shadow(color: OrgAccent.blue.opacity(0.35), radius: 6, y: 2)
    }
}

// MARK: - Rows

/// One setting per row: title (and optional short detail) left, control right, hairline on top.
/// A longer explanation goes into `info`, shown by the ⓘ button (click) and as tooltip.
struct OrgSettingsRow<Control: View>: View {
    let title: String
    var detail: String? = nil
    var info: String? = nil
    @ViewBuilder let control: () -> Control

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(title)
                    if let info {
                        OrgInfoButton(text: info)
                    }
                }
                if let detail {
                    Text(detail)
                        .font(.system(size: 11.5))
                        .foregroundColor(.white.opacity(0.48))
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            Spacer(minLength: 12)
            control()
        }
        .padding(.horizontal, 16)
        .padding(.vertical, 10)
        .frame(minHeight: 44)
        .overlay(alignment: .top) {
            Rectangle().fill(OrgAccent.hairline).frame(height: 1)
        }
    }
}

extension OrgSettingsRow where Control == EmptyView {
    init(title: String, detail: String? = nil, info: String? = nil) {
        self.init(title: title, detail: detail, info: info) { EmptyView() }
    }
}

/// Free content inside a card (notes, buttons, warnings) with the same padding and hairline.
struct OrgSettingsBlock<Content: View>: View {
    @ViewBuilder let content: () -> Content

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            content()
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, 16)
        .padding(.vertical, 11)
        .overlay(alignment: .top) {
            Rectangle().fill(OrgAccent.hairline).frame(height: 1)
        }
    }
}

/// Round ⓘ that shows a longer explanation in a popover.
struct OrgInfoButton: View {
    let text: String
    @State private var isShowing = false
    @State private var isHovering = false

    var body: some View {
        Button {
            isShowing.toggle()
        } label: {
            Image(systemName: "info.circle")
                .font(.system(size: 12))
                .foregroundColor(.white.opacity(isHovering ? 0.85 : 0.5))
        }
        .buttonStyle(.plain)
        .onHover { isHovering = $0 }
        .help(text)
        .popover(isPresented: $isShowing, arrowEdge: .bottom) {
            Text(text)
                .font(.system(size: 12))
                .fixedSize(horizontal: false, vertical: true)
                .frame(width: 300, alignment: .leading)
                .padding(14)
        }
    }
}

// MARK: - Switch

/// Switch in the accent gradient with a springy knob.
struct OrgSwitchToggleStyle: ToggleStyle {
    func makeBody(configuration: Configuration) -> some View {
        OrgSwitch(configuration: configuration)
    }

    private struct OrgSwitch: View {
        let configuration: ToggleStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled

        var body: some View {
            HStack(spacing: 12) {
                configuration.label
                ZStack(alignment: configuration.isOn ? .trailing : .leading) {
                    Capsule()
                        .fill(configuration.isOn ? AnyShapeStyle(OrgAccent.gradient) : AnyShapeStyle(Color.white.opacity(0.15)))
                    Circle()
                        .fill(Color.white)
                        .shadow(color: .black.opacity(0.25), radius: 1.5, y: 1)
                        .padding(2)
                }
                .frame(width: 34, height: 20)
                .opacity(isEnabled ? 1 : 0.4)
                .contentShape(Capsule())
                .onTapGesture {
                    guard isEnabled else { return }
                    withAnimation(.spring(response: 0.28, dampingFraction: 0.72)) {
                        configuration.isOn.toggle()
                    }
                }
                .accessibilityElement()
                .accessibilityAddTraits(.isButton)
                .accessibilityValue(configuration.isOn ? "Ein" : "Aus")
                .accessibilityAction { configuration.isOn.toggle() }
            }
        }
    }
}

// MARK: - Segmented picker

/// Capsule segments; the selection slides with a spring.
struct OrgSegmentedPicker<Value: Hashable>: View {
    let options: [(value: Value, title: String)]
    @Binding var selection: Value
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 2) {
            ForEach(options.indices, id: \.self) { index in
                let option = options[index]
                let isSelected = option.value == selection
                Button {
                    withAnimation(.spring(response: 0.3, dampingFraction: 0.8)) {
                        selection = option.value
                    }
                } label: {
                    Text(option.title)
                        .font(.system(size: 12, weight: isSelected ? .medium : .regular))
                        .foregroundColor(.white.opacity(isSelected ? 1 : 0.62))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 4)
                        .background {
                            if isSelected {
                                RoundedRectangle(cornerRadius: 6, style: .continuous)
                                    .fill(Color.white.opacity(0.16))
                                    .matchedGeometryEffect(id: "selection", in: namespace)
                            }
                        }
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(2)
        .background(
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(Color.white.opacity(0.06))
        )
    }
}

// MARK: - Tabs

/// Capsule tabs at the top of a page; the gradient pill slides to the selected tab.
struct OrgTabBar<Tab: Hashable>: View {
    let tabs: [(value: Tab, title: String, icon: String)]
    @Binding var selection: Tab
    @Namespace private var namespace

    var body: some View {
        HStack(spacing: 6) {
            ForEach(tabs.indices, id: \.self) { index in
                let tab = tabs[index]
                let isSelected = tab.value == selection
                Button {
                    withAnimation(.spring(response: 0.34, dampingFraction: 0.82)) {
                        selection = tab.value
                    }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: tab.icon)
                            .font(.system(size: 11, weight: .medium))
                        Text(tab.title)
                            .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                    }
                    .foregroundColor(.white.opacity(isSelected ? 1 : 0.65))
                    .padding(.horizontal, 12)
                    .padding(.vertical, 6)
                    .background {
                        if isSelected {
                            Capsule()
                                .fill(OrgAccent.softGradient)
                                .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 1))
                                .matchedGeometryEffect(id: "tab", in: namespace)
                        } else {
                            Capsule().fill(Color.white.opacity(0.05))
                        }
                    }
                    .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
    }
}

// MARK: - Buttons

/// Small glass button used inside cards.
struct OrgGlassButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        OrgGlassButton(configuration: configuration)
    }

    private struct OrgGlassButton: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.isEnabled) private var isEnabled
        @State private var isHovering = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .medium))
                .foregroundColor(.white.opacity(isEnabled ? 0.92 : 0.4))
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(
                    RoundedRectangle(cornerRadius: 7, style: .continuous)
                        .fill(Color.white.opacity(configuration.isPressed ? 0.2 : (isHovering ? 0.13 : 0.08)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.white.opacity(0.1), lineWidth: 1)
                        )
                )
                .onHover { isHovering = $0 }
        }
    }
}
