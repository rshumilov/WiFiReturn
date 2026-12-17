import AppKit

// launchd supervises this helper. Launch Services starts the app in the user's
// graphical session so macOS attributes Location and Keychain access to the app.
// BundleProgram can be launched by file descriptor. Resolve the running image through the kernel.
var path = [CChar](repeating: 0, count: 4096)
guard proc_pidpath(getpid(), &path, 4096) > 0 else { exit(2) }
let executable = URL(fileURLWithPath: String(cString: path)).resolvingSymlinksInPath()
let bundle = executable.deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
guard bundle.pathExtension == "app" else { exit(3) }
let info = bundle.appendingPathComponent("Contents/Info.plist")
guard let metadata = NSDictionary(contentsOf: info),
      metadata["CFBundleIdentifier"] as? String == "io.github.rshumilov.WiFiReturn",
      metadata["CFBundleExecutable"] as? String == "WiFiReturn" else { exit(4) }
let main = bundle.appendingPathComponent("Contents/MacOS/WiFiReturn")
guard FileManager.default.isExecutableFile(atPath: main.path) else { exit(5) }
var observation: NSKeyValueObservation?
var monitoredApp: NSRunningApplication?
func watch(_ app: NSRunningApplication) {
    monitoredApp = app
    observation = app.observe(\.isTerminated, options: [.initial, .new]) { running, _ in
        if running.isTerminated { exit(0) }
    }
}
if let app = NSRunningApplication.runningApplications(withBundleIdentifier: "io.github.rshumilov.WiFiReturn")
    .first(where: { $0.bundleURL?.standardizedFileURL.path == bundle.standardizedFileURL.path && !$0.isTerminated }) {
    watch(app)
} else {
    let config = NSWorkspace.OpenConfiguration()
    config.activates = false
    config.promptsUserIfNeeded = false
    config.arguments = ["--background"]
    NSWorkspace.shared.openApplication(at: bundle, configuration: config) { app, _ in
        guard let app else { exit(1) }
        watch(app)
    }
}
RunLoop.main.run()
