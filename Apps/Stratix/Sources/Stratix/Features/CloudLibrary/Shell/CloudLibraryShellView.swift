// CloudLibraryShellView.swift
// Defines the cloud library shell view used in the CloudLibrary / Shell surface.
//

import SwiftUI
import PlayStationKit

struct CloudLibraryShellView<Content: View>: View {
    let sideRail: SideRailNavigationViewState
    let selectedNavID: SideRailNavID
    let activeUtilityRoute: ShellUtilityRoute?
    let heroBackgroundURL: URL?
    let contentTopPadding: CGFloat
    let contentHorizontalPadding: CGFloat
    let contentLeadingAdjustment: CGFloat
    let contentBottomPadding: CGFloat
    let sideRailSurfaceID: String
    let onSelectNav: (SideRailNavID) -> Void
    var onSelectSideRailAction: (String) -> Void = { _ in }
    var onMoveFromSideRailToContent: (() -> Void)? = nil
    var isSideRailExpanded: Binding<Bool> = .constant(false)
    var forceCollapsedSideRail: Bool = false
    var collapsedSelectedNavFocusable: Bool = true
    var onExpansionChanged: ((Bool) -> Void)? = nil
    /// iPhone: shown as a back button when a game page or Settings/Profile is open.
    var onBack: (@MainActor () -> Void)? = nil
    let content: () -> Content

    init(
        sideRail: SideRailNavigationViewState,
        selectedNavID: SideRailNavID,
        activeUtilityRoute: ShellUtilityRoute? = nil,
        heroBackgroundURL: URL?,
        contentTopPadding: CGFloat = StratixTheme.Shell.contentTopPadding,
        contentHorizontalPadding: CGFloat = StratixTheme.Layout.outerPadding,
        contentLeadingAdjustment: CGFloat = 0,
        contentBottomPadding: CGFloat = 18,
        sideRailSurfaceID: String = "game_pass",
        onSelectNav: @escaping (SideRailNavID) -> Void,
        onSelectSideRailAction: @escaping (String) -> Void = { _ in },
        onMoveFromSideRailToContent: (() -> Void)? = nil,
        isSideRailExpanded: Binding<Bool> = .constant(false),
        forceCollapsedSideRail: Bool = false,
        collapsedSelectedNavFocusable: Bool = true,
        onExpansionChanged: ((Bool) -> Void)? = nil,
        onBack: (@MainActor () -> Void)? = nil,
        @ViewBuilder content: @escaping () -> Content
    ) {
        self.onBack = onBack
        self.sideRail = sideRail
        self.selectedNavID = selectedNavID
        self.activeUtilityRoute = activeUtilityRoute
        self.heroBackgroundURL = heroBackgroundURL
        self.contentTopPadding = contentTopPadding
        self.contentHorizontalPadding = contentHorizontalPadding
        self.contentLeadingAdjustment = contentLeadingAdjustment
        self.contentBottomPadding = contentBottomPadding
        self.sideRailSurfaceID = sideRailSurfaceID
        self.onSelectNav = onSelectNav
        self.onSelectSideRailAction = onSelectSideRailAction
        self.onMoveFromSideRailToContent = onMoveFromSideRailToContent
        self.isSideRailExpanded = isSideRailExpanded
        self.forceCollapsedSideRail = forceCollapsedSideRail
        self.collapsedSelectedNavFocusable = collapsedSelectedNavFocusable
        self.onExpansionChanged = onExpansionChanged
        self.content = content
    }

    #if os(iOS)
    /// iPhone and iPhone Duo: the TV layout fitted to the screen, with a tab bar instead of the
    /// Siri-Remote side rail.
    var body: some View {
        VStack(spacing: 0) {
            content()
                .padding(.top, contentTopPadding)
                .padding(.leading, StratixTheme.Shell.contentLeadingInset + contentLeadingAdjustment)
                .padding(.trailing, contentHorizontalPadding)
                .padding(.bottom, contentBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
                .phoneCanvas()
                .overlay(alignment: .topLeading) {
                    if let onBack {
                        Button(action: onBack) {
                            Image(systemName: "chevron.left")
                                .font(.system(size: 17, weight: .bold))
                                .foregroundStyle(.white)
                                .frame(width: 40, height: 40)
                                .background(.ultraThinMaterial, in: Circle())
                        }
                        .accessibilityLabel("Back")
                        .padding(10)
                    }
                }

            PhoneTabBar(
                sideRail: sideRail,
                selectedNavID: selectedNavID,
                activeUtilityRoute: activeUtilityRoute,
                onSelectNav: onSelectNav,
                onSelectAction: onSelectSideRailAction
            )
        }
        .background {
            ZStack {
                CloudLibraryAmbientBackground(imageURL: heroBackgroundURL)
                LinearGradient(
                    colors: [Color.clear, StratixTheme.Colors.bgBottom.opacity(0.64)],
                    startPoint: .top,
                    endPoint: .bottom
                )
            }
            .ignoresSafeArea()
        }
    }
    #else
    var body: some View {
        let railInsetLeading = StratixTheme.Shell.sideRailInsetLeading
        let contentLeadingInset = StratixTheme.Shell.contentLeadingInset + contentLeadingAdjustment

        ZStack(alignment: .top) {
            CloudLibraryAmbientBackground(imageURL: heroBackgroundURL)
            LinearGradient(
                stops: [
                    .init(color: Color.clear, location: 0.0),
                    .init(color: Color.black.opacity(0.07), location: 0.56),
                    .init(color: StratixTheme.Colors.bgBottom.opacity(0.64), location: 1.0)
                ],
                startPoint: .top,
                endPoint: .bottom
            )
            .ignoresSafeArea()

            content()
                .padding(.top, contentTopPadding)
                .padding(.leading, contentLeadingInset)
                .padding(.trailing, contentHorizontalPadding)
                .padding(.bottom, contentBottomPadding)
                .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)

            SideRailNavigationView(
                state: sideRail,
                selectedNavID: selectedNavID,
                activeUtilityRoute: activeUtilityRoute,
                onSelectNav: onSelectNav,
                onSelectAction: onSelectSideRailAction,
                onMoveFromSideRailToContent: onMoveFromSideRailToContent,
                surfaceID: sideRailSurfaceID,
                isExpanded: isSideRailExpanded,
                onExpansionChanged: onExpansionChanged,
                forceCollapsed: forceCollapsedSideRail,
                collapsedSelectedNavFocusable: collapsedSelectedNavFocusable
            )
            .padding(.top, StratixTheme.Shell.sideRailTopPadding)
            .padding(.bottom, StratixTheme.Shell.sideRailBottomPadding)
            .padding(.leading, railInsetLeading)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }
    #endif
}

#if os(iOS)
/// iPhone tab bar: the side rail's pages, then Settings and your profile.
private struct PhoneTabBar: View {
    let sideRail: SideRailNavigationViewState
    let selectedNavID: SideRailNavID
    let activeUtilityRoute: ShellUtilityRoute?
    let onSelectNav: (SideRailNavID) -> Void
    let onSelectAction: (String) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(sideRail.navItems) { item in
                tab(
                    title: item.id == .consoles ? "Xbox & PS5" : item.title,
                    systemImage: item.systemImage,
                    isSelected: activeUtilityRoute == nil && item.id == selectedNavID
                ) {
                    onSelectNav(item.id)
                }
                .accessibilityIdentifier("phone_tab_\(item.id.rawValue)")
            }
            tab(title: "Settings", systemImage: "gearshape", isSelected: activeUtilityRoute == .settings) {
                onSelectAction("settings")
            }
            Button {
                onSelectAction("profile-menu")
            } label: {
                VStack(spacing: 3) {
                    avatar
                        .frame(width: 26, height: 26)
                        .clipShape(Circle())
                        .overlay(
                            Circle().stroke(
                                activeUtilityRoute == .profile ? StratixTheme.Colors.focusTint : Color.white.opacity(0.3),
                                lineWidth: 1.5
                            )
                        )
                    Text("Profile")
                        .font(.system(size: 10, weight: .semibold))
                        .foregroundStyle(activeUtilityRoute == .profile ? StratixTheme.Colors.focusTint : Color.white.opacity(0.7))
                }
                .frame(maxWidth: .infinity, minHeight: 48)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("Profile")
        }
        .padding(.horizontal, 6)
        .padding(.top, 6)
        .background(.ultraThinMaterial.opacity(0.95), ignoresSafeAreaEdges: .bottom)
        .overlay(alignment: .top) {
            Rectangle().fill(Color.white.opacity(0.08)).frame(height: 0.5)
        }
    }

    private func tab(title: String, systemImage: String, isSelected: Bool, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            VStack(spacing: 3) {
                Image(systemName: systemImage)
                    .font(.system(size: 20, weight: isSelected ? .semibold : .regular))
                    .frame(height: 26)
                Text(title)
                    .font(.system(size: 10, weight: .semibold))
                    .lineLimit(1)
                    .minimumScaleFactor(0.8)
            }
            .foregroundStyle(isSelected ? StratixTheme.Colors.focusTint : Color.white.opacity(0.7))
            .frame(maxWidth: .infinity, minHeight: 48)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }

    @ViewBuilder
    private var avatar: some View {
        if let url = sideRail.profileImageURL {
            CachedRemoteImage(url: url, kind: .avatar, priority: .normal, maxPixelSize: 128, contentMode: .fill) {
                initials
            }
        } else {
            initials
        }
    }

    private var initials: some View {
        Circle()
            .fill(Color.white.opacity(0.15))
            .overlay(
                Text(sideRail.profileInitials)
                    .font(.system(size: 11, weight: .bold))
                    .foregroundStyle(.white)
            )
    }
}
#endif

struct CloudLibraryStatusPanel: View {
    let state: CloudLibraryStatusViewState
    var onPrimaryAction: (() -> Void)? = nil

    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @FocusState private var isPrimaryActionFocused: Bool

    var body: some View {
        VStack {
            Spacer()

            GlassCard(cornerRadius: StratixTheme.Radius.xl, fill: Color.black.opacity(0.38), stroke: Color.white.opacity(0.12), shadowOpacity: 0.28) {
                VStack(spacing: 18) {
                    icon
                    Text(state.title)
                        .font(StratixTypography.rounded(34, weight: .bold, dynamicTypeSize: dynamicTypeSize))
                        .foregroundStyle(StratixTheme.Colors.textPrimary)

                    Text(state.message)
                        .font(StratixTypography.rounded(18, weight: .medium, dynamicTypeSize: dynamicTypeSize))
                        .foregroundStyle(StratixTheme.Colors.textSecondary)
                        .multilineTextAlignment(.center)
                        .frame(maxWidth: 760)

                    if let title = state.primaryActionTitle, let onPrimaryAction {
                        Button(action: onPrimaryAction) {
                            FocusAwareView { isFocused in
                                CloudLibraryActionButton(
                                    action: .init(id: "primary", title: title, systemImage: "arrow.clockwise", style: .primary),
                                    isFocused: isFocused
                                )
                                .gamePassFocusRing(isFocused: isFocused, cornerRadius: 24)
                            }
                        }
                        .focused($isPrimaryActionFocused)
                        .defaultFocus($isPrimaryActionFocused, true)
                        .buttonStyle(CloudLibraryTVButtonStyle())
                        .gamePassDisableSystemFocusEffect()
                    }
                }
                .padding(.horizontal, 44)
                .padding(.vertical, 34)
                .frame(maxWidth: 920)
            }

            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .center)
    }

    @ViewBuilder
    private var icon: some View {
        switch state.kind {
        case .loading:
            ProgressView()
                .controlSize(.large)
                .tint(StratixTheme.Colors.focusTint)
                .scaleEffect(1.4)
        case .error:
            Image(systemName: "exclamationmark.triangle.fill")
                .font(.system(size: 54))
                .foregroundStyle(StratixTheme.Colors.warning)
        case .empty:
            Image(systemName: "cloud.fill")
                .font(.system(size: 54))
                .foregroundStyle(StratixTheme.Colors.textMuted)
        }
    }
}

#if DEBUG
#Preview("Loading", traits: .fixedLayout(width: 1920, height: 1080)) {
    CloudLibraryShellView(
        sideRail: CloudLibraryPreviewData.sideRail,
        selectedNavID: .home,
        heroBackgroundURL: CloudLibraryPreviewData.home.heroBackgroundURL,
        onSelectNav: { _ in }
    ) {
        CloudLibraryStatusPanel(state: CloudLibraryPreviewData.statusLoading)
    }
}

#Preview("Error", traits: .fixedLayout(width: 1920, height: 1080)) {
    CloudLibraryShellView(
        sideRail: CloudLibraryPreviewData.sideRail,
        selectedNavID: .home,
        heroBackgroundURL: CloudLibraryPreviewData.home.heroBackgroundURL,
        onSelectNav: { _ in }
    ) {
        CloudLibraryStatusPanel(state: CloudLibraryPreviewData.statusError)
    }
}

#Preview("Empty", traits: .fixedLayout(width: 1920, height: 1080)) {
    CloudLibraryShellView(
        sideRail: CloudLibraryPreviewData.sideRail,
        selectedNavID: .library,
        heroBackgroundURL: CloudLibraryPreviewData.library.heroBackdropURL,
        onSelectNav: { _ in }
    ) {
        CloudLibraryStatusPanel(state: CloudLibraryPreviewData.statusEmpty)
    }
}
#endif
