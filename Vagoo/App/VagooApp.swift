import SwiftUI
import CoreData

/// The typeface the whole app is set in. Applied once at the root, so every view
/// inherits it; pass it to `.fontDesign(_:)` wherever a view needs to set it again,
/// like a sheet or a view drawn outside the window's hierarchy.
///
/// SF Compact Rounded is not one of the choices: iOS ships it, but keeps it for
/// the system's own use and offers no API to pick it.
let appFontDesign: Font.Design = .rounded

@main
struct VagooApp: App {
    @UIApplicationDelegateAdaptor private var appDelegate: AppDelegate

    let container: NSPersistentContainer = {
        // a screenshot run never opens the user's store
        if ScreenshotMode.isTimedFromNow { return PreviewMockData.makeStatusContainer() }
        if ScreenshotMode.isActive { return PreviewMockData.makeContainer() }
        do {
            return try AppStore.makeContainer()
        } catch {
            fatalError("Could not create NSPersistentContainer: \(error)")
        }
    }()

    init() {
        Onboarding.prepare()
        StationLookup.warmUp()
        RailNetwork.warmUp()
        StationFile.refresh()
        NotificationManager.shared.registerDelegate()
        TrainActivityManager.shared.observeEnablement()
        CloudSyncMonitor.shared.start()
        JourneySharing.shared.start(in: container.viewContext)
    }

    var body: some Scene {
        WindowGroup {
            mainScene
        }
        .environment(\.managedObjectContext, container.viewContext)
    }

    @ViewBuilder
    private var mainScene: some View {
        if let scene = ScreenshotMode.scene {
            ScreenshotRoot(scene: scene)
                .fontDesign(appFontDesign)
        } else {
            RootView()
                .fontDesign(appFontDesign)
                #if DEBUG
                // `-rail-test-activity` puts a made-up journey on the Lock Screen
                .task {
                    guard TrainActivityDebug.isLaunchTestRequested else { return }
                    await TrainActivityDebug.startTestActivity()
                }
                #endif
        }
    }
}
