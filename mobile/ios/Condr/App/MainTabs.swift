import SwiftUI

struct MainTabs: View {
    @EnvironmentObject private var session: Session
    @EnvironmentObject private var router: Router

    var body: some View {
        TabView(selection: $router.tab) {
            AgentsView()
                .tabItem { Label("Agents", image: "tab-agents") }
                .tag(AppTab.agents)
                .badge(session.agents(.blocked, .error).count)
            DevicesView()
                .tabItem { Label("Devices", systemImage: "desktopcomputer") }
                .tag(AppTab.devices)
            SettingsView()
                .tabItem { Label("Settings", systemImage: "gearshape") }
                .tag(AppTab.settings)
        }
    }
}
