import SwiftUI

enum AppTab: String, Hashable {
    case overview, lan, live, tools, about
}

struct RootView: View {
    @Environment(\.scenePhase) private var scenePhase
    @Environment(SnapshotStore.self) private var store
    @Environment(AppSettings.self) private var settings
    @Environment(ExternalStore.self) private var external
    @Environment(AppNavigation.self) private var navigation
    @State private var showsExternalPrompt = false
    @State private var showsOnboarding = false

    var body: some View {
        @Bindable var navigation = navigation
        TabView(selection: $navigation.tab) {
            Tab("Overview", systemImage: "square.grid.2x2", value: AppTab.overview) { StatusView() }
            Tab("LAN", systemImage: "network", value: AppTab.lan) { LANView() }
            Tab("Live", systemImage: "waveform.path.ecg", value: AppTab.live) {
                LiveView(isVisible: navigation.tab == .live && scenePhase == .active)
            }
            Tab("Tools", systemImage: "wrench.and.screwdriver", value: AppTab.tools) { ToolsView() }
            Tab("About", systemImage: "info.circle", value: AppTab.about) { AboutView() }
        }
        .tabViewStyle(.sidebarAdaptable)
        #if !SWIFT_PACKAGE
        // Widgets and Control Center open a page with `pingscape://…`.
        .onOpenURL { url in
            if let page = AppPage(url: url) { navigation.open(page) }
        }
        #endif
        .onChange(of: scenePhase) { _, phase in
            guard phase == .active else { return }
            Task {
                await store.refresh()
                // Not offline: closing Control Center after switching on
                // Airplane Mode made this load, and fail, every time.
                if store.snapshot?.isOnline != false { external.load() }
            }
        }
        // A new network usually means a new public address.
        .onChange(of: store.pathChanges) { _, _ in
            external.networkChanged(isOnline: store.snapshot?.isOnline ?? true)
        }
        .onChange(of: settings.externalLookups) { _, isOn in
            if isOn { external.load(force: true) } else { external.reset() }
        }
        .task {
            let firstRunAllowed = !DemoLaunch.isDemo || DemoLaunch.value(after: "-demo-firstrun") != nil
            if !settings.onboardingShown, firstRunAllowed {
                showsOnboarding = true
            } else if !settings.externalPromptShown, firstRunAllowed {
                showsExternalPrompt = true
            }
            external.load()
        }
        // The tour first, then the one question about external requests —
        // never both sheets at once.
        .fullScreenCover(isPresented: $showsOnboarding) {
            OnboardingView {
                settings.onboardingShown = true
                showsOnboarding = false
                if !settings.externalPromptShown { showsExternalPrompt = true }
            }
        }
        .sheet(isPresented: $showsExternalPrompt) {
            ExternalPromptSheet()
        }
    }
}

/// The one question at first launch: may the app ask the internet for the
/// public address and the provider? Asked once, and it can be changed under About.
struct ExternalPromptSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(AppSettings.self) private var settings

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                Image(systemName: "globe")
                    .font(.largeTitle)
                    .foregroundStyle(.tint)
                    .accessibilityHidden(true)
                Text("Show public IP and provider?")
                    .font(.title2.bold())
                Text(
                    "For this, Pingscape asks two services on the internet: ipify (ipify.org, with icanhazip.com as a backup) for your public IP address, and RIPEstat (RIPE NCC) for the provider and organization. Each of them sees your public IP address, as with any request, and nothing else is sent. There is no server of ours. You can change this at any time under About."
                )
                .foregroundStyle(.subdued)
                Button {
                    settings.externalLookups = true
                    settings.externalPromptShown = true
                    dismiss()
                } label: {
                    Text("Yes, show").frame(maxWidth: .infinity).foregroundStyle(.onAccent)
                }
                .buttonStyle(.borderedProminent)
                .controlSize(.large)
                .accessibilityIdentifier("externalPrompt.yes")
                Button {
                    settings.externalPromptShown = true
                    dismiss()
                } label: {
                    Text("Not now").frame(maxWidth: .infinity)
                }
                .buttonStyle(.bordered)
                .controlSize(.large)
                .accessibilityIdentifier("externalPrompt.no")
            }
            .padding(24)
        }
        // At the accessibility sizes half a screen showed the title and two
        // words, with both buttons far below; there it opens in full.
        .presentationDetents(dynamicTypeSize.isAccessibilitySize ? [.large] : [.medium, .large])
        .interactiveDismissDisabled()
    }
}
