import AppKit
import SwiftUI

@main
struct TunerApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) private var appDelegate
    @State private var model = TunerModel()

    init() {
        // `--snapshot <path.png>`: render the main view with sample data and exit (used for UI checks).
        let args = ProcessInfo.processInfo.arguments
        if let i = args.firstIndex(of: "--snapshot"), i + 1 < args.count {
            Snapshot.render(to: args[i + 1])
            exit(0)
        }
    }

    var body: some Scene {
        Window("Tuner", id: "main") {
            ContentView(model: model)
                .frame(minWidth: 980, minHeight: 760)
                .onAppear {
                    appDelegate.model = model
                    model.start()
                }
        }
        .windowStyle(.hiddenTitleBar)
        .defaultSize(width: 1180, height: 840)
        // Without this, a single Window scene alongside Settings isn't reliably opened at launch.
        .defaultLaunchBehavior(.presented)
        .commands {
            CommandGroup(replacing: .newItem) {}
            // A Settings scene stops the single main Window opening at launch, so settings are a sheet.
            CommandGroup(replacing: .appSettings) {
                Button("Settings…") { model.showingSettings = true }
                    .keyboardShortcut(",", modifiers: .command)
            }
            CommandMenu("Tuner") {
                Toggle("Drone", isOn: $model.droneOn)
                    .keyboardShortcut("d", modifiers: .command)
                Button("Reset Session") { model.resetTendencies() }
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                Divider()
                Button(model.status == .demo ? "Use Microphone" : "Demo Mode") { model.toggleDemo() }
                Button("Save Diagnostic Clip") { model.saveDiagnosticClip() }
                    .keyboardShortcut("s", modifiers: [.command, .option])
            }
        }
    }
}

@MainActor
final class AppDelegate: NSObject, NSApplicationDelegate {
    var model: TunerModel?

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }

    func applicationWillTerminate(_ notification: Notification) {
        model?.shutdown()
    }
}

@MainActor
enum Snapshot {
    static func render(to path: String) {
        let model = TunerModel(defaults: UserDefaults(suiteName: "tuner.snapshot") ?? .standard)
        model.loadPreviewState(now: ProcessInfo.processInfo.systemUptime)
        let view = ContentView(model: model)
            .frame(width: 1180, height: 840)
            .environment(\.colorScheme, .dark)
        let renderer = ImageRenderer(content: view)
        renderer.scale = 2
        guard let image = renderer.nsImage,
              let tiff = image.tiffRepresentation,
              let png = NSBitmapImageRep(data: tiff)?.representation(using: .png, properties: [:]) else {
            FileHandle.standardError.write(Data("snapshot failed\n".utf8))
            return
        }
        try? png.write(to: URL(fileURLWithPath: path))
    }
}
