import SwiftUI
import Combine
import Sparkle

/// Holds the Sparkle updater for the lifetime of the app. `canCheckForUpdates`
/// mirrors the updater's own state so the menu item greys out while a check is
/// already running.
final class UpdaterModel: ObservableObject {
    @Published var canCheckForUpdates = false

    /// Written straight back to Sparkle, which persists it in user defaults.
    @Published var checksAutomatically: Bool {
        didSet { controller.updater.automaticallyChecksForUpdates = checksAutomatically }
    }

    let controller: SPUStandardUpdaterController

    init() {
        let controller = SPUStandardUpdaterController(
            startingUpdater: true,
            updaterDelegate: nil,
            userDriverDelegate: nil
        )
        self.controller = controller
        // Read the existing preference rather than forcing a value, so a user who
        // already opted out stays opted out. `didSet` doesn't fire during init.
        self.checksAutomatically = controller.updater.automaticallyChecksForUpdates

        controller.updater.publisher(for: \.canCheckForUpdates)
            .assign(to: &$canCheckForUpdates)
    }
}

struct UpdateSettingsView: View {
    @ObservedObject var updater: UpdaterModel
    @AppStorage(SharedPreferences.autoRotateByDefaultKey, store: SharedPreferences.defaults)
    private var autoRotateByDefault = true
    @AppStorage(SharedPreferences.zoomThumbnailsKey, store: SharedPreferences.defaults)
    private var zoomThumbnails = true
    @AppStorage(SharedPreferences.orthographicThumbnailsKey, store: SharedPreferences.defaults)
    private var orthographicThumbnails = true

    var body: some View {
        Form {
            Toggle("Auto-rotate models by default", isOn: $autoRotateByDefault)
            Text("Start 3D previews spinning automatically; you can always pause or resume inside a preview.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
                .padding(.vertical, 4)

            Toggle("Zoom Finder icons to fit the model", isOn: $zoomThumbnails)
                .onChange(of: zoomThumbnails) { _ in FinderIcons.refresh() }
            Text("Crops the empty space around the model. Finder may take a moment to redraw icons it has already made.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Use an orthographic view for Finder icons", isOn: $orthographicThumbnails)
                .onChange(of: orthographicThumbnails) { _ in FinderIcons.refresh() }
            Text("Draws models without perspective, so parallel edges stay parallel. Icons that use the slicer's own picture don't change.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Divider()
                .padding(.vertical, 4)

            Toggle("Check for updates automatically", isOn: $updater.checksAutomatically)
            Text("Updates are verified against Preview3MF's signing key before they install.")
                .font(.caption)
                .foregroundColor(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(20)
        .frame(width: 440)
    }
}

enum FinderIcons {
    /// Drops the thumbnails macOS has cached. It keeps each until its file changes, so
    /// without this a new icon setting would only show on new files.
    static func refresh() {
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/usr/bin/qlmanage")
        process.arguments = ["-r", "cache"]
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        try? process.run()
    }
}

/// Where the app points people back to the project.
enum ProjectLinks {
    static let repository = URL(string: "https://github.com/cavoco/Preview3MF")!

    /// A new issue with the app and macOS versions already filled in.
    static var reportProblem: URL {
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "unknown"
        let macOS = ProcessInfo.processInfo.operatingSystemVersionString
        var components = URLComponents(url: repository.appendingPathComponent("issues/new"),
                                       resolvingAgainstBaseURL: false)!
        components.queryItems = [URLQueryItem(
            name: "body",
            value: "Preview3MF \(version), macOS \(macOS)\n\nWhat happened:\n"
        )]
        return components.url!
    }
}

@main
struct Preview3MFApp: App {
    @StateObject private var updater = UpdaterModel()
    /// Shared with the Quick Look extension, so this also decides whether Space-bar
    /// previews open with the info pill showing.
    @AppStorage(SharedPreferences.showModelInfoKey, store: SharedPreferences.defaults)
    private var showModelInfo = true

    var body: some Scene {
        WindowGroup {
            ContentView()
        }
        .commands {
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") {
                    updater.controller.checkForUpdates(nil)
                }
                .disabled(!updater.canCheckForUpdates)
            }
            CommandGroup(before: .toolbar) {
                Button(showModelInfo ? "Hide Model Info" : "Show Model Info") {
                    showModelInfo.toggle()
                }
                .keyboardShortcut("i", modifiers: .command)
                Divider()
            }
            CommandGroup(replacing: .help) {
                Link("Star on GitHub", destination: ProjectLinks.repository)
                Link("Report a Problem…", destination: ProjectLinks.reportProblem)
            }
        }

        Settings {
            UpdateSettingsView(updater: updater)
        }
    }
}
