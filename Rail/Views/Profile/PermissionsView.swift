import SwiftUI

/// Settings › Permissions: what Rail may use, each with its own page.
struct PermissionsView: View {
    let profile: UserProfile

    var body: some View {
        Form {
            ForEach(Permission.allCases, id: \.self) { permission in
                NavigationLink {
                    page(permission)
                } label: {
                    LabeledContent {
                        if let access = Permissions.shared.access[permission] { Text(access.title) }
                    } label: {
                        Label(permission.title, systemImage: permission.icon)
                            .labelReservedIconWidth(24)
                    }
                }
            }
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle("Permissions")
        .fontDesign(appFontDesign)
        .refreshesPermissions()
    }

    /// Calendar and notifications also have options of their own.
    @ViewBuilder
    private func page(_ permission: Permission) -> some View {
        switch permission {
        case .calendar:
            CalendarSettingsView(profile: profile)
        case .notifications:
            NotificationSettingsView(profile: profile)
        case .contacts:
            accessPage(permission, "Shows the names and photos of the people you invite. Contacts are read on this device and never uploaded.")
        case .location:
            accessPage(permission, "Shows the train's speed and suggests the stations nearby.")
        }
    }

    private func accessPage(_ permission: Permission, _ use: LocalizedStringKey) -> some View {
        Form {
            AccessSection(permission: permission, use: use)
        }
        .scrollEdgeEffectStyle(.soft, for: .all)
        .navigationTitle(permission.title)
        .fontDesign(appFontDesign)
    }
}

/// The top of each permission's page: the answer given, and the way to give or change it.
struct AccessSection: View {
    let permission: Permission
    /// What it's for, where the page doesn't say it already.
    var use: LocalizedStringKey?

    @Environment(\.openURL) private var openURL

    var body: some View {
        let access = Permissions.shared.access[permission]

        Section {
            LabeledContent("Access") {
                if let access { Text(access.title) }
            }

            if access == .notAsked {
                Button("Allow Access") {
                    Task { await Permissions.shared.ask(for: permission) }
                }
            } else {
                Button("Open Settings") {
                    let page = permission == .notifications ? UIApplication.openNotificationSettingsURLString : UIApplication.openSettingsURLString
                    if let url = URL(string: page) { openURL(url) }
                }
            }
        } footer: {
            if let use { Text(use) }
        }
        .refreshesPermissions()
    }
}

extension View {
    /// Reads the permissions when it appears and on the way back from the Settings app.
    func refreshesPermissions() -> some View { modifier(PermissionsRefresh()) }
}

private struct PermissionsRefresh: ViewModifier {
    @Environment(\.scenePhase) private var scenePhase

    func body(content: Content) -> some View {
        content.task(id: scenePhase) {
            if scenePhase == .active { await Permissions.shared.refresh() }
        }
    }
}
