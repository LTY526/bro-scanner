// GENERATED FILE — DO NOT EDIT DIRECTLY.
// Source: LTY526/bro-design (tokens.json + swift/)
// Regenerate via `npm run build` in bro-design and sync via `scripts/sync.mjs`.
import Foundation
import Observation
import SwiftUI
import UIKit

// MARK: - Monochrome Circle Icon Badge

/// Canonical monochrome SF Symbol circle badge (idle = neutral monochrome;
/// active/selected = solid `BroColor.accent` fill with `BroColor.onAccent` glyph).
struct BroIconBadge: View {
    let systemName: String
    var active: Bool = false
    var size: CGFloat = 32
    var iconFont: Font = .footnote.weight(.semibold)
    var idleBackground: Color? = nil

    var body: some View {
        let bg = active ? BroColor.accent : (idleBackground ?? BroColor.card)
        let fg = active ? BroColor.onAccent : Color.secondary

        ZStack {
            Circle().fill(bg)
            Image(systemName: systemName)
                .font(iconFont)
                .foregroundStyle(fg)
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}

// MARK: - Unified Section Header

/// Unified small muted uppercase section header across all Bro apps (`D11` Decision 2).
struct BroSectionHeader<Trailing: View>: View {
    let title: String
    let horizontalInset: CGFloat
    private let trailing: Trailing

    init(
        _ title: String,
        horizontalInset: CGFloat = BroLayoutMetrics.headerHorizontalInset,
        @ViewBuilder trailing: () -> Trailing
    ) {
        self.title = title
        self.horizontalInset = horizontalInset
        self.trailing = trailing()
    }

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: BroSpacing.sm) {
            Text(title)
                .font(BroTypography.sectionHeader)
                .tracking(0.8)
                .textCase(.uppercase)
                .foregroundStyle(.secondary)
                .accessibilityAddTraits(.isHeader)

            Spacer(minLength: BroSpacing.sm)

            trailing
        }
        .padding(.horizontal, horizontalInset)
        .padding(.top, 2)
    }
}

extension BroSectionHeader where Trailing == EmptyView {
    init(
        _ title: String,
        horizontalInset: CGFloat = BroLayoutMetrics.headerHorizontalInset
    ) {
        self.init(title, horizontalInset: horizontalInset) {
            EmptyView()
        }
    }
}

// MARK: - Display / Data Table Section

/// Tier 1 scannable data/display list container (`D11` Decision 5): uppercase section
/// header sits cleanly above a single `24pt` `BroColor.card` with flat hairline-divided rows.
struct BroTableSection<Trailing: View, Content: View>: View {
    let title: String
    let footer: String?
    private let trailing: Trailing
    private let content: Content

    init(
        _ title: String,
        footer: String? = nil,
        @ViewBuilder trailing: () -> Trailing,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.footer = footer
        self.trailing = trailing()
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: BroSpacing.sm) {
            BroSectionHeader(title) {
                trailing
            }

            VStack(spacing: 0) {
                content
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .broSurface()

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, BroLayoutMetrics.headerHorizontalInset)
            }
        }
    }
}

extension BroTableSection where Trailing == EmptyView {
    init(
        _ title: String,
        footer: String? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(title, footer: footer, trailing: { EmptyView() }, content: content)
    }
}

/// Hairline row divider inset to the text start column using `@Environment(\.broListDensity)`.
struct BroTableRowDivider: View {
    @Environment(\.broListDensity) private var density

    var body: some View {
        Divider()
            .padding(.leading, density.dividerInset)
    }
}

/// Applies `BroTableSection` + `BroListDensity` geometry (padding, hairline separator inset,
/// and card surface) to native SwiftUI `List` rows on screens that require `List` for
/// `.swipeActions` or `.onMove`.
struct BroTableListRowModifier: ViewModifier {
    let density: BroListDensity

    func body(content: Content) -> some View {
        content
            .listRowInsets(
                EdgeInsets(
                    top: density.verticalPadding,
                    leading: density.horizontalPadding,
                    bottom: density.verticalPadding,
                    trailing: density.horizontalPadding
                )
            )
            .alignmentGuide(.listRowSeparatorLeading) { _ in
                density.dividerInset - density.horizontalPadding
            }
            .listRowBackground(BroColor.card)
    }
}

extension View {
    func broTableListRow(density: BroListDensity) -> some View {
        modifier(BroTableListRowModifier(density: density))
    }
}

// MARK: - Card Container & Inset Sub-Card

struct BroCardContainer<Content: View>: View {
    let title: String
    let trailing: String?
    let trailingColor: Color?
    let footer: String?
    let headerInset: CGFloat
    private let content: Content

    init(
        title: String,
        trailing: String? = nil,
        trailingColor: Color? = nil,
        footer: String? = nil,
        headerInset: CGFloat = 0,
        @ViewBuilder content: () -> Content
    ) {
        self.title = title
        self.trailing = trailing
        self.trailingColor = trailingColor
        self.footer = footer
        self.headerInset = headerInset
        self.content = content()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            BroSectionHeader(title, horizontalInset: headerInset) {
                if let trailing, !trailing.isEmpty {
                    Text(trailing)
                        .font(BroTypography.chipLabel)
                        .foregroundStyle(trailingColor ?? BroColor.accent)
                        .multilineTextAlignment(.trailing)
                }
            }

            content

            if let footer, !footer.isEmpty {
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.horizontal, headerInset)
                    .padding(.top, 2)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(BroLayoutMetrics.outerCardPadding)
        .broSurface()
    }
}

struct BroInsetSubCardModifier: ViewModifier {
    @Environment(\.broTheme) private var theme
    let highlighted: Bool
    let borderColor: Color?

    func body(content: Content) -> some View {
        let radius = BroLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let fill: Color = highlighted ? BroColor.accent.opacity(0.10) : BroColor.paper
        let resolvedBorder: Color = if let borderColor {
            borderColor
        } else if highlighted {
            BroColor.accent
        } else {
            BroColor.border
        }
        let lineWidth: CGFloat = (borderColor != nil || highlighted) ? BroBorder.highlighted : BroBorder.standard

        content
            .background(fill, in: shape)
            .clipShape(shape)
            .overlay {
                shape.strokeBorder(resolvedBorder, lineWidth: lineWidth)
            }
    }
}

extension View {
    func broInsetSubCard(highlighted: Bool = false, borderColor: Color? = nil) -> some View {
        modifier(BroInsetSubCardModifier(highlighted: highlighted, borderColor: borderColor))
    }

    func broKeyboardDoneToolbar(title: String = "Done") -> some View {
        modifier(BroKeyboardDoneToolbar(title: title))
    }
}

// MARK: - Summary Tile

struct BroSummaryTile: View {
    @Environment(\.colorScheme) private var colorScheme

    let title: String
    let value: Text
    let accented: Bool
    let accessibilityIdentifier: String?

    init(
        title: String,
        value: Text,
        accented: Bool = false,
        accessibilityIdentifier: String? = nil
    ) {
        self.title = title
        self.value = value
        self.accented = accented
        self.accessibilityIdentifier = accessibilityIdentifier
    }

    var body: some View {
        let shape = RoundedRectangle(
            cornerRadius: BroLayoutMetrics.summaryTileRadius,
            style: .continuous
        )

        VStack(spacing: 3) {
            Text(title)
                .font(.caption.weight(.medium))
                .foregroundStyle(.secondary)
                .multilineTextAlignment(.center)
            value
                .font(BroTypography.metricValue)
                .foregroundStyle(accented ? BroColor.accent : .primary)
                .lineLimit(1)
                .minimumScaleFactor(0.8)
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, BroSpacing.md)
        .padding(.horizontal, BroLayoutMetrics.insetRowHorizontalPadding)
        .background(
            shape.fill(accented ? BroColor.statusPillFill(for: BroColor.accent, colorScheme: colorScheme) : BroColor.card)
        )
        .overlay(
            shape.stroke(
                accented ? BroColor.accent.opacity(0.28) : BroColor.border,
                lineWidth: BroBorder.standard
            )
        )
        .accessibilityElement(children: .combine)
        .modifier(BroOptionalAccessibilityIdentifierModifier(identifier: accessibilityIdentifier))
    }
}

// MARK: - Liquid Glass Filter Chip & Borderless Status Pill

/// Reusable iOS 26 Liquid Glass capsule chrome for `Menu`-backed selector chips,
/// visually matched to `BroFilterChip`.
struct BroFilterChipLabel: View {
    let title: String
    let systemImage: String?
    let trailingSystemImage: String?
    let count: Int?
    let isSelected: Bool
    let isDisabled: Bool
    let expandWidth: Bool

    init(
        title: String,
        systemImage: String? = nil,
        trailingSystemImage: String? = nil,
        count: Int? = nil,
        isSelected: Bool,
        isDisabled: Bool = false,
        expandWidth: Bool = false
    ) {
        self.title = title
        self.systemImage = systemImage
        self.trailingSystemImage = trailingSystemImage
        self.count = count
        self.isSelected = isSelected
        self.isDisabled = isDisabled
        self.expandWidth = expandWidth
    }

    var body: some View {
        chipChrome
            .frame(minHeight: BroLayoutMetrics.minimumHitSize)
            .contentShape(Rectangle())
    }

    @ViewBuilder
    private var chipChrome: some View {
        let content = HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(BroTypography.chipLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if let count {
                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? BroColor.onAccent.opacity(0.9) : Color.secondary)
            }

            if let trailingSystemImage {
                Image(systemName: trailingSystemImage)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
        }
        .foregroundStyle(foregroundColor)
        .padding(.horizontal, 12)
        .padding(.vertical, 6.5)
        .frame(maxWidth: expandWidth ? .infinity : nil)

        if isDisabled {
            content
                .background(Color.primary.opacity(0.06), in: Capsule())
        } else if isSelected {
            content
                .glassEffect(.regular.tint(BroColor.glassTint(BroColor.accent)).interactive(), in: .capsule)
        } else {
            content
                .glassEffect(.regular.interactive(), in: .capsule)
        }
    }

    private var foregroundColor: Color {
        if isDisabled {
            return Color.secondary.opacity(0.5)
        }
        return isSelected ? BroColor.onAccent : Color.primary
    }
}

// MARK: - Interactive Selector Chips & Read-Only Status Pills

/// Canonical interactive Liquid Glass filter/option chip (`D11` Decision 4B).
///
/// Selector grammar across Bro apps:
/// - 2–3 mutually exclusive view/mode switches use native iOS 26 `.pickerStyle(.segmented)`.
/// - Multi-option filter strips, currency strips, date quick-picks, and optional toggle chips
///   use `BroFilterChip` (`.glassProminent` @ `0.92` tint when active, `.glass` when idle,
///   `.controlSize(.regular)`, `>= 44pt` hit target).
/// - Non-interactive status labels use `BroStatusPill` (soft-tinted WCAG 2.1 AA capsule).
struct BroFilterChip: View {
    let title: String
    let systemImage: String?
    let count: Int?
    let isSelected: Bool
    let isDisabled: Bool
    let expandWidth: Bool
    let action: () -> Void

    init(
        title: String,
        systemImage: String? = nil,
        count: Int? = nil,
        isSelected: Bool,
        isDisabled: Bool = false,
        expandWidth: Bool = false,
        action: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.count = count
        self.isSelected = isSelected
        self.isDisabled = isDisabled
        self.expandWidth = expandWidth
        self.action = action
    }

    var body: some View {
        styledButton
            .disabled(isDisabled)
            .frame(minHeight: BroLayoutMetrics.minimumHitSize)
            .contentShape(Rectangle())
            .hoverEffect()
            .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var styledButton: some View {
        if isSelected {
            Button(action: action) {
                labelContent
                    .foregroundStyle(isDisabled ? Color.secondary : BroColor.onAccent)
            }
            .buttonStyle(.glassProminent)
            .controlSize(.regular)
            .tint(BroColor.glassTint(BroColor.accent))
        } else {
            Button(action: action) {
                labelContent
                    .foregroundStyle(isDisabled ? Color.secondary.opacity(0.5) : Color.primary)
            }
            .buttonStyle(.glass)
            .controlSize(.regular)
        }
    }

    private var labelContent: some View {
        HStack(spacing: 5) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }

            Text(title)
                .font(BroTypography.chipLabel)
                .lineLimit(1)
                .minimumScaleFactor(0.8)

            if let count {
                Text("\(count)")
                    .font(.caption2.weight(.bold))
                    .monospacedDigit()
                    .foregroundStyle(isSelected ? BroColor.onAccent.opacity(0.9) : Color.secondary)
            }
        }
        .frame(maxWidth: expandWidth ? .infinity : nil)
    }
}

/// Read-only borderless soft-tinted WCAG AA status badge (`D04` & `D11` Decision 4B).
struct BroStatusPill: View {
    @Environment(\.colorScheme) private var colorScheme

    let text: String
    let systemImage: String?
    let tint: Color?
    let filled: Bool
    let filledForeground: Color?
    let allowShrinking: Bool

    init(
        _ text: String,
        systemImage: String? = nil,
        tint: Color? = nil,
        filled: Bool = false,
        filledForeground: Color? = nil,
        allowShrinking: Bool = false
    ) {
        self.text = text
        self.systemImage = systemImage
        self.tint = tint
        self.filled = filled
        self.filledForeground = filledForeground
        self.allowShrinking = allowShrinking
    }

    var body: some View {
        let resolvedTint = tint ?? BroColor.accent
        let fill: Color = filled
            ? resolvedTint
            : BroColor.statusPillFill(for: resolvedTint, colorScheme: colorScheme)
        let foreground: Color = filled
            ? (filledForeground ?? BroColor.onAccent)
            : BroColor.statusPillForeground(
                for: resolvedTint,
                colorScheme: colorScheme,
                palette: BroActivePalette.shared.palette
            )

        HStack(spacing: BroSpacing.xs) {
            if let systemImage {
                Image(systemName: systemImage)
                    .font(BroTypography.pillLabel)
                    .accessibilityHidden(true)
            }
            Text(text)
                .font(BroTypography.pillLabel)
                .monospacedDigit()
                .lineLimit(1)
                .minimumScaleFactor(allowShrinking ? 0.75 : 1.0)
        }
        .foregroundStyle(foreground)
        .padding(.horizontal, BroSpacing.sm)
        .padding(.vertical, 3)
        .background(fill, in: Capsule())
        .fixedSize(horizontal: !allowShrinking, vertical: true)
    }
}

// MARK: - Inline Status Banner

struct BroInlineStatusBanner: View {
    enum Style: Sendable {
        case info
        case warning
        case error
        case success
    }

    @Environment(\.broTheme) private var theme
    @Environment(\.colorScheme) private var colorScheme

    let title: String?
    let message: String
    let style: Style
    let actionTitle: String?
    let actionAccessibilityIdentifier: String?
    let actionDisabled: Bool
    let onAction: (() -> Void)?
    let onDismiss: (() -> Void)?

    init(
        title: String? = nil,
        message: String,
        style: Style = .info,
        actionTitle: String? = nil,
        actionAccessibilityIdentifier: String? = nil,
        actionDisabled: Bool = false,
        onAction: (() -> Void)? = nil,
        onDismiss: (() -> Void)? = nil
    ) {
        self.title = title
        self.message = message
        self.style = style
        self.actionTitle = actionTitle
        self.actionAccessibilityIdentifier = actionAccessibilityIdentifier
        self.actionDisabled = actionDisabled
        self.onAction = onAction
        self.onDismiss = onDismiss
    }

    var body: some View {
        let radius = BroLayoutMetrics.innerCornerRadius(for: theme.metrics.cardRadius)
        let shape = RoundedRectangle(cornerRadius: radius, style: .continuous)
        let tintColor: Color = switch style {
        case .info: BroColor.accent
        case .warning: BroColor.statusWarning
        case .error: BroColor.statusNegative
        case .success: BroColor.statusPositive
        }
        let iconName = switch style {
        case .info: "info.circle.fill"
        case .warning: "exclamationmark.triangle.fill"
        case .error: "exclamationmark.triangle.fill"
        case .success: "checkmark.circle.fill"
        }

        HStack(alignment: .center, spacing: 10) {
            Image(systemName: iconName)
                .font(.subheadline.weight(.semibold))
                .foregroundStyle(tintColor)
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: 2) {
                if let title, !title.isEmpty {
                    Text(title)
                        .font(.footnote.weight(.bold))
                        .foregroundStyle(.primary)
                }
                Text(message)
                    .font(.footnote.weight(.medium))
                    .foregroundStyle(.primary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(.vertical, BroSpacing.xs)

            if let actionTitle, let onAction {
                actionButton(title: actionTitle, action: onAction)
            }

            if let onDismiss {
                Button(action: onDismiss) {
                    Image(systemName: "xmark")
                        .font(.caption.weight(.bold))
                        .foregroundStyle(.secondary)
                        .frame(
                            minWidth: BroLayoutMetrics.minimumHitSize,
                            minHeight: BroLayoutMetrics.minimumHitSize
                        )
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Dismiss")
            }
        }
        .padding(.leading, BroSpacing.md)
        .padding(.trailing, (onDismiss != nil || actionTitle != nil) ? BroSpacing.xs : BroSpacing.md)
        .padding(.vertical, BroSpacing.sm)
        .background(BroColor.statusPillFill(for: tintColor, colorScheme: colorScheme), in: shape)
        .overlay {
            shape.strokeBorder(tintColor.opacity(0.28), lineWidth: BroBorder.standard)
        }
    }

    @ViewBuilder
    private func actionButton(title: String, action: @escaping () -> Void) -> some View {
        let button = Button(action: action) {
            Text(title)
                .font(.caption.weight(.bold))
                .foregroundStyle(BroColor.accent)
                .padding(.horizontal, 10)
                .frame(
                    minWidth: BroLayoutMetrics.minimumHitSize,
                    minHeight: BroLayoutMetrics.minimumHitSize
                )
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(actionDisabled)

        if let actionAccessibilityIdentifier {
            button.accessibilityIdentifier(actionAccessibilityIdentifier)
        } else {
            button
        }
    }
}

// MARK: - Hero Banner

struct BroHeroBanner<Accessory: View>: View {
    @Environment(\.broTheme) private var theme

    let systemImage: String
    let title: String
    let subtitle: String
    let titleLineLimit: Int?
    let subtitleLineLimit: Int?
    private let accessory: Accessory

    init(
        systemImage: String,
        title: String,
        subtitle: String,
        titleLineLimit: Int? = 1,
        subtitleLineLimit: Int? = nil,
        @ViewBuilder accessory: () -> Accessory
    ) {
        self.systemImage = systemImage
        self.title = title
        self.subtitle = subtitle
        self.titleLineLimit = titleLineLimit
        self.subtitleLineLimit = subtitleLineLimit
        self.accessory = accessory()
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: theme.metrics.cardRadius, style: .continuous)

        HStack(spacing: 14) {
            Image(systemName: systemImage)
                .font(.title2.weight(.semibold))
                .foregroundStyle(BroColor.heroHighlight)
                .frame(width: 48, height: 48)
                .background(Color.white.opacity(0.12), in: Circle())
                .accessibilityHidden(true)

            VStack(alignment: .leading, spacing: BroSpacing.xs) {
                HStack(spacing: BroSpacing.sm) {
                    Text(title)
                        .font(.headline.weight(.bold))
                        .foregroundStyle(.white)
                        .lineLimit(titleLineLimit)
                    accessory
                }

                Text(subtitle)
                    .font(.subheadline)
                    .foregroundStyle(BroColor.heroHighlight.opacity(0.92))
                    .lineLimit(subtitleLineLimit)
                    .fixedSize(horizontal: false, vertical: subtitleLineLimit == nil)
            }

            Spacer(minLength: 0)
        }
        .padding(BroSpacing.lg)
        .background(BroColor.heroSurface, in: shape)
        .overlay {
            shape.stroke(BroColor.heroHighlight.opacity(0.22), lineWidth: BroBorder.standard)
        }
        .accessibilityElement(children: .combine)
    }
}

extension BroHeroBanner where Accessory == EmptyView {
    init(
        systemImage: String,
        title: String,
        subtitle: String,
        titleLineLimit: Int? = 1,
        subtitleLineLimit: Int? = nil
    ) {
        self.init(
            systemImage: systemImage,
            title: title,
            subtitle: subtitle,
            titleLineLimit: titleLineLimit,
            subtitleLineLimit: subtitleLineLimit
        ) {
            EmptyView()
        }
    }
}

// MARK: - Sticky Footer Bar

struct BroStickyFooterBar<Content: View>: View {
    private let content: Content

    init(@ViewBuilder content: () -> Content) {
        self.content = content()
    }

    var body: some View {
        VStack(spacing: 0) {
            Divider()
            content
                .padding(.horizontal, BroLayoutMetrics.screenHorizontalPadding)
                .padding(.vertical, 10)
        }
        .background(.ultraThinMaterial)
    }
}

// MARK: - Keyboard Done Toolbar

struct BroKeyboardDoneToolbar: ViewModifier {
    let title: String

    init(title: String = "Done") {
        self.title = title
    }

    func body(content: Content) -> some View {
        content.toolbar {
            ToolbarItemGroup(placement: .keyboard) {
                Spacer()
                Button(title) {
                    UIApplication.shared.sendAction(
                        #selector(UIResponder.resignFirstResponder),
                        to: nil,
                        from: nil,
                        for: nil
                    )
                }
                .fontWeight(.semibold)
            }
        }
    }
}

// MARK: - iOS 26 Scroll-Minimizing Tab Bar & Floating Action Button Coordination

extension BroLayoutMetrics {
    /// Computes the safe-area-clamped bottom padding for a minimized floating action button
    /// so it aligns horizontally with the collapsed bottom-left tab pill on Face ID devices
    /// while preserving at least `fabMinimizedBottomFloor` points above the physical screen edge.
    static func minimizedFabBottomPadding(safeAreaBottom: CGFloat) -> CGFloat {
        max(fabMinimizedBottomFloor - safeAreaBottom, -fabMinimizedTargetOffset)
    }

    /// Computes the downward `.offset(y:)` relative to the expanded `.padding(.bottom, fabBottomPadding)`
    /// position when the tab bar is minimized. Using `.offset(y:)` avoids SwiftUI clamping a
    /// `48pt` view's layout height at `>= 0` when negative bottom padding exceeds the view height.
    static func minimizedFabVerticalOffset(safeAreaBottom: CGFloat) -> CGFloat {
        fabBottomPadding - minimizedFabBottomPadding(safeAreaBottom: safeAreaBottom)
    }
}

/// Shared tab-bar collapse state for synchronizing floating action overlays with iOS 26's
/// scroll-minimizing tab bar. When a live native `UITabBar` observer is attached
/// (`hasNativeTabBarObserver == true`), Apple's native `UITabBar.hitTest(_:with:)` state is
/// the sole runtime source of truth. When no native observer is attached (e.g. headless unit
/// tests), single active-scroll-owner gating applies for full backward compatibility.
@MainActor
@Observable
final class BroTabBarCollapseState {
    private(set) var isMinimized: Bool = false
    private(set) var activeScrollOwnerID: UUID?
    private(set) var hasNativeTabBarObserver: Bool = false

    @ObservationIgnored
    private var nativeObserverToken: UUID?
    @ObservationIgnored
    private var nativeSyncHandler: (() -> Void)?
    @ObservationIgnored
    private var nativeExpandHandler: (() -> Void)?
    @ObservationIgnored
    private var nativeDisplayLinkActiveProvider: (() -> Bool)?

    var isDisplayLinkActive: Bool {
        nativeDisplayLinkActiveProvider?() ?? false
    }

    init() {}

    func activateScrollOwner(_ ownerID: UUID) {
        activeScrollOwnerID = ownerID
    }

    func deactivateScrollOwner(_ ownerID: UUID) {
        if activeScrollOwnerID == ownerID {
            activeScrollOwnerID = nil
        }
    }

    @discardableResult
    func registerNativeTabBarObserver(
        onSync: @escaping () -> Void,
        onExpand: (() -> Void)? = nil,
        isDisplayLinkActive: (() -> Bool)? = nil
    ) -> UUID {
        let token = UUID()
        nativeObserverToken = token
        nativeSyncHandler = onSync
        nativeExpandHandler = onExpand
        nativeDisplayLinkActiveProvider = isDisplayLinkActive
        if !hasNativeTabBarObserver {
            hasNativeTabBarObserver = true
        }
        return token
    }

    func unregisterNativeTabBarObserver(_ token: UUID) {
        guard nativeObserverToken == token else { return }
        nativeObserverToken = nil
        nativeSyncHandler = nil
        nativeExpandHandler = nil
        nativeDisplayLinkActiveProvider = nil
        if hasNativeTabBarObserver {
            hasNativeTabBarObserver = false
        }
    }

    func syncWithNativeTabBar() {
        guard hasNativeTabBarObserver else { return }
        nativeSyncHandler?()
    }

    func syncFromNativeTabBar(isCollapsed: Bool) {
        if isMinimized != isCollapsed {
            isMinimized = isCollapsed
        }
    }

    func setMinimized(_ minimized: Bool, ownerID: UUID) {
        guard activeScrollOwnerID == ownerID else { return }
        if hasNativeTabBarObserver {
            syncWithNativeTabBar()
            return
        }
        if isMinimized != minimized {
            isMinimized = minimized
        }
    }

    func expand() {
        if hasNativeTabBarObserver {
            if let nativeExpandHandler {
                nativeExpandHandler()
            } else {
                syncWithNativeTabBar()
            }
            return
        }
        if isMinimized {
            isMinimized = false
        }
    }
}

extension EnvironmentValues {
    @Entry var broTabBarCollapseState: BroTabBarCollapseState? = nil
}

/// Pure scroll-delta hysteresis tracker for coordinating floating action buttons with
/// iOS 26 `.tabBarMinimizeBehavior(.onScrollDown)`.
///
/// Guards against non-scrollable content, top rubber-band / pull-to-refresh snap-back,
/// bottom rubber-band bounce, and programmatic/non-user scrolls.
struct BroScrollDeltaTracker: Sendable {
    static let collapseThreshold: CGFloat = 20
    static let expandThreshold: CGFloat = -20
    static let topZoneThreshold: CGFloat = 4
    static let bottomRubberBandTolerance: CGFloat = 2

    private var lastOffsetY: CGFloat?
    private var accumulatedDelta: CGFloat = 0
    private var lastEmittedMinimized: Bool = false

    init() {}

    mutating func reset(anchorOffsetY: CGFloat? = nil) {
        if let anchorOffsetY, anchorOffsetY.isFinite {
            lastOffsetY = max(0, anchorOffsetY)
        } else {
            lastOffsetY = nil
        }
        accumulatedDelta = 0
        lastEmittedMinimized = false
    }

    /// Consumes a normalized scroll offset (`contentOffset.y + topInset`), full scrollable range
    /// (`max(0, contentHeight + topInset + bottomInset - visibleHeight)`), and whether the user
    /// is actively scrolling (`interacting`/`decelerating` or `isTracking || isDragging || isDecelerating`).
    ///
    /// - Returns: `true` to minimize, `false` to expand, or `nil` for no state transition.
    mutating func update(
        offsetY: CGFloat,
        scrollableRange: CGFloat,
        isUserScrolling: Bool
    ) -> Bool? {
        guard offsetY.isFinite, scrollableRange.isFinite, scrollableRange > 0 else {
            lastOffsetY = nil
            accumulatedDelta = 0
            return nil
        }

        // Top zone / pull-to-refresh rubber-band guard: clamp anchor to 0 and clear delta
        // so snapping back from negative pull-to-refresh offsets to 0 never emits downward delta.
        if offsetY <= Self.topZoneThreshold {
            lastOffsetY = 0
            accumulatedDelta = 0
            if lastEmittedMinimized {
                lastEmittedMinimized = false
                return false
            }
            return nil
        }

        let clampedOffset = min(max(0, offsetY), scrollableRange)

        // Ignore programmatic / layout-driven scrolls; keep anchor synced without accumulating delta.
        guard isUserScrolling else {
            lastOffsetY = clampedOffset
            accumulatedDelta = 0
            return nil
        }

        // Bottom rubber-band guard: ignore overscroll bounce near or beyond the bottom edge.
        if offsetY >= scrollableRange - Self.bottomRubberBandTolerance {
            lastOffsetY = clampedOffset
            accumulatedDelta = 0
            return nil
        }

        guard let previous = lastOffsetY else {
            lastOffsetY = clampedOffset
            accumulatedDelta = 0
            return nil
        }

        let delta = clampedOffset - previous
        lastOffsetY = clampedOffset

        if delta == 0 {
            return nil
        }

        // Direction reversal clears previously accumulated opposite-sign delta.
        if (delta > 0 && accumulatedDelta < 0) || (delta < 0 && accumulatedDelta > 0) {
            accumulatedDelta = delta
        } else {
            accumulatedDelta += delta
        }

        if accumulatedDelta > Self.collapseThreshold {
            accumulatedDelta = 0
            lastEmittedMinimized = true
            return true
        }

        if accumulatedDelta < Self.expandThreshold {
            accumulatedDelta = 0
            lastEmittedMinimized = false
            return false
        }

        return nil
    }
}

/// Marker subclass used so `BroTabBarTapObserverController` identifies and manages only
/// its own simultaneous tap recognizer on a `UITabBar` instance.
final class BroTabBarTapGestureRecognizer: UITapGestureRecognizer {}

/// Marker subclass used so `BroTabBarTapObserverController` identifies and manages only
/// its own simultaneous pan recognizer on a `UITabBarController.view` instance.
final class BroTabBarScrollPanGestureRecognizer: UIPanGestureRecognizer {}

/// Hosts a single simultaneous `UITapGestureRecognizer` on `UITabBarController.tabBar` and
/// a single simultaneous `UIPanGestureRecognizer` on `UITabBarController.view` (`cancelsTouchesInView = false`,
/// `delaysTouchesBegan = false`, `shouldRecognizeSimultaneouslyWith = true`) so `BroTabBarCollapseState`
/// stays in lockstep with Apple's native `UITabBar.hitTest(_:with:)` state using a bounded,
/// zero-idle-drain `CADisplayLink` settle window.
@MainActor
final class BroTabBarTapObserverController: UIViewController, UIGestureRecognizerDelegate {
    static let activeSettleDuration: CFTimeInterval = 0.8
    static let momentumSettleDuration: CFTimeInterval = 1.5

    var onTabBarTap: (() -> Void)?

    private weak var collapseState: BroTabBarCollapseState?
    private weak var attachedTabBarController: UITabBarController?
    private weak var attachedTabBar: UITabBar?
    private weak var attachedContainerView: UIView?
    private var tapRecognizer: BroTabBarTapGestureRecognizer?
    private var panRecognizer: BroTabBarScrollPanGestureRecognizer?
    private var nativeObserverToken: UUID?
    private var displayLink: CADisplayLink?
    private var settleDeadline: CFTimeInterval = 0

    var isDisplayLinkActive: Bool {
        displayLink != nil
    }

    private final class WindowTrackingView: UIView {
        var onDidMoveToWindow: (() -> Void)?

        override func didMoveToWindow() {
            super.didMoveToWindow()
            onDidMoveToWindow?()
        }
    }

    @MainActor
    private final class DisplayLinkProxy: NSObject {
        weak var owner: BroTabBarTapObserverController?

        init(owner: BroTabBarTapObserverController) {
            self.owner = owner
        }

        @objc func handleTick(_ link: CADisplayLink) {
            guard let owner else {
                link.invalidate()
                return
            }
            owner.handleDisplayLinkTick()
        }
    }

    override func loadView() {
        let trackingView = WindowTrackingView(frame: .zero)
        trackingView.backgroundColor = .clear
        trackingView.isUserInteractionEnabled = false
        trackingView.onDidMoveToWindow = { [weak self] in
            self?.attachIfNeeded()
        }
        self.view = trackingView
    }

    override func viewDidAppear(_ animated: Bool) {
        super.viewDidAppear(animated)
        attachIfNeeded()
    }

    override func didMove(toParent parent: UIViewController?) {
        super.didMove(toParent: parent)
        if parent == nil {
            detach()
        } else {
            attachIfNeeded()
        }
    }

    isolated deinit {
        detach()
    }

    func bind(collapseState: BroTabBarCollapseState?) {
        if self.collapseState === collapseState {
            if attachedTabBar != nil {
                registerWithCollapseStateIfNeeded()
            }
            return
        }

        unregisterFromCollapseState()
        self.collapseState = collapseState
        if attachedTabBar != nil {
            registerWithCollapseStateIfNeeded()
            sampleNativeTabBar()
        }
    }

    /// Samples pure public UIKit collapse state on a live, visible, laid-out `UITabBar`.
    /// Returns `true` when collapsed to the floating pill (`hitTest(mid) == nil`),
    /// `false` when expanded (`hitTest(mid) != nil`), or `nil` if the bar is hidden or unlaid-out.
    static func nativeCollapsedState(for tabBar: UITabBar) -> Bool? {
        guard tabBar.window != nil,
              !tabBar.isHidden,
              tabBar.alpha >= 0.01,
              tabBar.bounds.width > 0,
              tabBar.bounds.height > 0 else {
            return nil
        }
        let midPoint = CGPoint(x: tabBar.bounds.midX, y: tabBar.bounds.midY)
        return tabBar.hitTest(midPoint, with: nil) == nil
    }

    func attachIfNeeded() {
        guard let tabBarController = self.tabBarController
            ?? Self.findTabBarController(from: view.window?.rootViewController) else {
            return
        }
        attach(to: tabBarController)
    }

    func attach(to tabBarController: UITabBarController) {
        let tabBar = tabBarController.tabBar
        let containerView = tabBarController.view

        let tapStillAttached = attachedTabBar === tabBar
            && tapRecognizer != nil
            && tabBar.gestureRecognizers?.contains(where: { $0 === tapRecognizer }) == true
        let panStillAttached = attachedContainerView === containerView
            && panRecognizer != nil
            && containerView?.gestureRecognizers?.contains(where: { $0 === panRecognizer }) == true

        if attachedTabBarController === tabBarController && tapStillAttached && panStillAttached {
            registerWithCollapseStateIfNeeded()
            return
        }

        if (attachedTabBarController != nil && attachedTabBarController !== tabBarController)
            || (attachedTabBar != nil && attachedTabBar !== tabBar)
            || (attachedContainerView != nil && attachedContainerView !== containerView) {
            detach()
        }

        attachedTabBarController = tabBarController
        attachTapRecognizer(to: tabBar)
        if let containerView {
            attachPanRecognizer(to: containerView)
        }
        registerWithCollapseStateIfNeeded()
        sampleNativeTabBar()
    }

    func attach(to tabBar: UITabBar) {
        if attachedTabBar === tabBar,
           let tapRecognizer,
           tabBar.gestureRecognizers?.contains(where: { $0 === tapRecognizer }) == true {
            registerWithCollapseStateIfNeeded()
            return
        }

        if attachedTabBar != nil && attachedTabBar !== tabBar {
            detach()
        }

        attachTapRecognizer(to: tabBar)
        registerWithCollapseStateIfNeeded()
        sampleNativeTabBar()
    }

    private func attachTapRecognizer(to tabBar: UITabBar) {
        if attachedTabBar === tabBar,
           let tapRecognizer,
           tabBar.gestureRecognizers?.contains(where: { $0 === tapRecognizer }) == true {
            return
        }

        attachedTabBar = tabBar

        // Enforce at most one BroTabBarTapGestureRecognizer per UITabBar instance.
        if tabBar.gestureRecognizers?.contains(where: { $0 is BroTabBarTapGestureRecognizer }) == true {
            return
        }

        let recognizer = BroTabBarTapGestureRecognizer(
            target: self,
            action: #selector(handleTabBarTap(_:))
        )
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        tabBar.addGestureRecognizer(recognizer)
        tapRecognizer = recognizer
    }

    private func attachPanRecognizer(to containerView: UIView) {
        if attachedContainerView === containerView,
           let panRecognizer,
           containerView.gestureRecognizers?.contains(where: { $0 === panRecognizer }) == true {
            return
        }

        attachedContainerView = containerView

        // Enforce at most one BroTabBarScrollPanGestureRecognizer per UITabBarController.view instance.
        if containerView.gestureRecognizers?.contains(where: { $0 is BroTabBarScrollPanGestureRecognizer }) == true {
            return
        }

        let recognizer = BroTabBarScrollPanGestureRecognizer(
            target: self,
            action: #selector(handleScrollPan(_:))
        )
        recognizer.cancelsTouchesInView = false
        recognizer.delaysTouchesBegan = false
        recognizer.delaysTouchesEnded = false
        recognizer.delegate = self
        containerView.addGestureRecognizer(recognizer)
        panRecognizer = recognizer
    }

    func detach() {
        stopDisplayLink()
        unregisterFromCollapseState()

        if let recognizer = tapRecognizer {
            recognizer.delegate = nil
            recognizer.view?.removeGestureRecognizer(recognizer)
            attachedTabBar?.removeGestureRecognizer(recognizer)
        }
        if let recognizer = panRecognizer {
            recognizer.delegate = nil
            recognizer.view?.removeGestureRecognizer(recognizer)
            attachedContainerView?.removeGestureRecognizer(recognizer)
        }

        tapRecognizer = nil
        panRecognizer = nil
        attachedTabBar = nil
        attachedContainerView = nil
        attachedTabBarController = nil
    }

    private func registerWithCollapseStateIfNeeded() {
        guard let collapseState, nativeObserverToken == nil else { return }
        nativeObserverToken = collapseState.registerNativeTabBarObserver(
            onSync: { [weak self] in
                self?.syncNowAndArmSettleWindow(duration: Self.activeSettleDuration)
            },
            onExpand: { [weak self] in
                self?.syncNowAndArmSettleWindow(
                    duration: Self.activeSettleDuration,
                    resetToExpandedIfUnavailable: true
                )
            },
            isDisplayLinkActive: { [weak self] in
                self?.isDisplayLinkActive ?? false
            }
        )
    }

    private func unregisterFromCollapseState() {
        if let token = nativeObserverToken {
            collapseState?.unregisterNativeTabBarObserver(token)
            nativeObserverToken = nil
        }
    }

    func sampleNativeTabBar(resetToExpandedIfUnavailable: Bool = false) {
        guard let collapseState else { return }
        guard let tabBar = attachedTabBar,
              let isCollapsed = Self.nativeCollapsedState(for: tabBar) else {
            if resetToExpandedIfUnavailable {
                collapseState.syncFromNativeTabBar(isCollapsed: false)
            }
            return
        }
        collapseState.syncFromNativeTabBar(isCollapsed: isCollapsed)
    }

    func syncNowAndArmSettleWindow(
        duration: CFTimeInterval = BroTabBarTapObserverController.activeSettleDuration,
        resetToExpandedIfUnavailable: Bool = false
    ) {
        sampleNativeTabBar(resetToExpandedIfUnavailable: resetToExpandedIfUnavailable)
        guard attachedTabBar != nil, duration > 0 else { return }
        let deadline = CACurrentMediaTime() + duration
        if deadline > settleDeadline {
            settleDeadline = deadline
        }
        startDisplayLinkIfNeeded()
    }

    private func startDisplayLinkIfNeeded() {
        guard displayLink == nil else { return }
        let proxy = DisplayLinkProxy(owner: self)
        let link = CADisplayLink(target: proxy, selector: #selector(DisplayLinkProxy.handleTick(_:)))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    private func stopDisplayLink() {
        displayLink?.invalidate()
        displayLink = nil
        settleDeadline = 0
    }

    fileprivate func handleDisplayLinkTick() {
        sampleNativeTabBar()
        if attachedTabBar == nil || CACurrentMediaTime() >= settleDeadline {
            stopDisplayLink()
        }
    }

    @objc private func handleTabBarTap(_ recognizer: UITapGestureRecognizer) {
        guard recognizer.state == .ended else { return }
        syncNowAndArmSettleWindow(duration: Self.activeSettleDuration)
        onTabBarTap?()
    }

    @objc private func handleScrollPan(_ recognizer: UIPanGestureRecognizer) {
        switch recognizer.state {
        case .began, .changed:
            syncNowAndArmSettleWindow(duration: Self.activeSettleDuration)
        case .ended, .cancelled, .failed:
            syncNowAndArmSettleWindow(duration: Self.momentumSettleDuration)
        default:
            break
        }
    }

    func gestureRecognizer(
        _ gestureRecognizer: UIGestureRecognizer,
        shouldRecognizeSimultaneouslyWith otherGestureRecognizer: UIGestureRecognizer
    ) -> Bool {
        true
    }

    static func findTabBarController(from root: UIViewController?) -> UITabBarController? {
        var visited = Set<ObjectIdentifier>()
        return findTabBarController(from: root, visited: &visited)
    }

    private static func findTabBarController(
        from current: UIViewController?,
        visited: inout Set<ObjectIdentifier>
    ) -> UITabBarController? {
        guard let current else { return nil }
        let id = ObjectIdentifier(current)
        guard visited.insert(id).inserted else { return nil }

        if let tabBarController = current as? UITabBarController {
            return tabBarController
        }

        if let navigationController = current as? UINavigationController {
            for candidate in [navigationController.topViewController, navigationController.visibleViewController] + navigationController.viewControllers {
                if let found = findTabBarController(from: candidate, visited: &visited) {
                    return found
                }
            }
        }

        for child in current.children {
            if let found = findTabBarController(from: child, visited: &visited) {
                return found
            }
        }

        if let presented = current.presentedViewController {
            if let found = findTabBarController(from: presented, visited: &visited) {
                return found
            }
        }

        return nil
    }
}

/// Public-API native tab-bar observer hosted exclusively by `.broTabBarStyle(collapseState:)`.
/// Never host this inside `.broFloatingActionOverlay`.
struct BroTabBarTapObserver: UIViewControllerRepresentable {
    let collapseState: BroTabBarCollapseState

    func makeUIViewController(context: Context) -> BroTabBarTapObserverController {
        let controller = BroTabBarTapObserverController()
        controller.bind(collapseState: collapseState)
        return controller
    }

    func updateUIViewController(_ uiViewController: BroTabBarTapObserverController, context: Context) {
        uiViewController.bind(collapseState: collapseState)
        uiViewController.attachIfNeeded()
    }

    static func dismantleUIViewController(
        _ uiViewController: BroTabBarTapObserverController,
        coordinator: ()
    ) {
        uiViewController.onTabBarTap = nil
        uiViewController.detach()
        uiViewController.bind(collapseState: nil)
    }
}

struct BroTabBarStyleModifier: ViewModifier {
    let minimizeBehavior: TabBarMinimizeBehavior
    let collapseState: BroTabBarCollapseState?

    func body(content: Content) -> some View {
        content
            .tint(BroColor.accent)
            .tabBarMinimizeBehavior(minimizeBehavior)
            .environment(\.broTabBarCollapseState, collapseState)
            .background {
                if let collapseState {
                    BroTabBarTapObserver(collapseState: collapseState)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
    }
}

private struct BroScrollMetrics: Equatable, Sendable {
    let normalizedOffsetY: CGFloat
    let scrollableRange: CGFloat
}

struct BroTrackTabBarScrollModifier: ViewModifier {
    @Environment(\.broTabBarCollapseState) private var collapseState

    @State private var ownerID = UUID()
    @State private var tracker = BroScrollDeltaTracker()
    @State private var isUserScrolling = false

    func body(content: Content) -> some View {
        content
            .onAppear {
                tracker.reset()
                collapseState?.activateScrollOwner(ownerID)
                if collapseState?.hasNativeTabBarObserver == true,
                   collapseState?.isMinimized == true {
                    collapseState?.syncWithNativeTabBar()
                }
            }
            .onDisappear {
                collapseState?.deactivateScrollOwner(ownerID)
            }
            .onScrollPhaseChange { oldPhase, newPhase in
                isUserScrolling = (newPhase == .interacting || newPhase == .decelerating)
                if oldPhase != newPhase,
                   collapseState?.hasNativeTabBarObserver == true {
                    collapseState?.syncWithNativeTabBar()
                }
            }
            .onScrollGeometryChange(for: BroScrollMetrics.self) { geo in
                let normalizedOffsetY = geo.contentOffset.y + geo.contentInsets.top
                let scrollableRange = max(
                    0,
                    geo.contentSize.height + geo.contentInsets.top + geo.contentInsets.bottom - geo.containerSize.height
                )
                return BroScrollMetrics(
                    normalizedOffsetY: normalizedOffsetY,
                    scrollableRange: scrollableRange
                )
            } action: { _, metrics in
                guard let collapseState else { return }
                if let next = tracker.update(
                    offsetY: metrics.normalizedOffsetY,
                    scrollableRange: metrics.scrollableRange,
                    isUserScrolling: isUserScrolling
                ) {
                    collapseState.setMinimized(next, ownerID: ownerID)
                } else if collapseState.hasNativeTabBarObserver,
                          collapseState.isMinimized,
                          metrics.normalizedOffsetY <= BroScrollDeltaTracker.topZoneThreshold {
                    collapseState.syncWithNativeTabBar()
                }
            }
    }
}

/// Canonical `48x48pt` circular Liquid Glass floating action button chrome (`BroLayoutMetrics.fabSize`).
/// Reuse directly as a `Menu` label or inside `BroFloatingActionButton`.
struct BroFloatingActionButtonLabel: View {
    let systemImage: String

    init(systemImage: String = "plus") {
        self.systemImage = systemImage
    }

    var body: some View {
        Image(systemName: systemImage)
            .font(.title2.weight(.semibold))
            .foregroundStyle(BroColor.onAccent)
            .frame(width: BroLayoutMetrics.fabSize, height: BroLayoutMetrics.fabSize)
            .glassEffect(
                .regular.tint(BroColor.glassTint(BroColor.accent)).interactive(),
                in: .circle
            )
            .contentShape(Circle())
    }
}

/// Canonical circular Liquid Glass floating action button backed by `BroFloatingActionButtonLabel`.
struct BroFloatingActionButton: View {
    let label: String
    let systemImage: String
    let identifier: String?
    let action: () -> Void

    init(
        label: String,
        systemImage: String = "plus",
        identifier: String? = nil,
        action: @escaping () -> Void
    ) {
        self.label = label
        self.systemImage = systemImage
        self.identifier = identifier
        self.action = action
    }

    var body: some View {
        Button(action: action) {
            BroFloatingActionButtonLabel(systemImage: systemImage)
        }
        .buttonStyle(.plain)
        .hoverEffect()
        .accessibilityLabel(label)
        .modifier(BroOptionalAccessibilityIdentifierModifier(identifier: identifier))
    }
}

struct BroFloatingActionOverlayModifier<FABContent: View>: ViewModifier {
    @Environment(\.broTabBarCollapseState) private var collapseState
    @State private var safeAreaBottom: CGFloat = 0

    let isVisible: Bool
    private let fabContent: FABContent

    init(
        isVisible: Bool = true,
        @ViewBuilder content: () -> FABContent
    ) {
        self.isVisible = isVisible
        self.fabContent = content()
    }

    func body(content: Content) -> some View {
        let isMinimized = collapseState?.isMinimized ?? false

        content
            .onGeometryChange(for: CGFloat.self) { proxy in
                proxy.safeAreaInsets.bottom
            } action: { newValue in
                safeAreaBottom = newValue
            }
            .overlay(alignment: .bottomTrailing) {
                if isVisible {
                    fabContent
                        .padding(.trailing, BroLayoutMetrics.fabTrailingPadding)
                        .padding(.bottom, BroLayoutMetrics.fabBottomPadding)
                        .offset(y: isMinimized ? BroLayoutMetrics.minimizedFabVerticalOffset(safeAreaBottom: safeAreaBottom) : 0)
                        .animation(.snappy(duration: BroMotion.standard), value: isMinimized)
                }
            }
    }
}

extension View {
    /// Applies the canonical iOS 26 scroll-minimizing tab-bar style, injects `BroTabBarCollapseState`
    /// into the environment, and hosts the sole `BroTabBarTapObserver` when `collapseState` is provided.
    func broTabBarStyle(
        minimizeBehavior: TabBarMinimizeBehavior = .onScrollDown,
        collapseState: BroTabBarCollapseState? = nil
    ) -> some View {
        modifier(
            BroTabBarStyleModifier(
                minimizeBehavior: minimizeBehavior,
                collapseState: collapseState
            )
        )
    }

    /// Tracks SwiftUI scroll geometry and user scroll phases to drive the active-owner
    /// `BroTabBarCollapseState` from the environment.
    func broTrackTabBarScroll() -> some View {
        modifier(BroTrackTabBarScrollModifier())
    }

    /// Places a floating action button or menu at `.bottomTrailing` and animates its vertical
    /// offset smoothly between expanded and minimized tab-bar positions.
    func broFloatingActionOverlay<FABContent: View>(
        isVisible: Bool = true,
        @ViewBuilder content: () -> FABContent
    ) -> some View {
        modifier(BroFloatingActionOverlayModifier(isVisible: isVisible, content: content))
    }
}

// MARK: - Internal Helpers

private struct BroOptionalAccessibilityIdentifierModifier: ViewModifier {
    let identifier: String?

    @ViewBuilder
    func body(content: Content) -> some View {
        if let identifier, !identifier.isEmpty {
            content.accessibilityIdentifier(identifier)
        } else {
            content
        }
    }
}
