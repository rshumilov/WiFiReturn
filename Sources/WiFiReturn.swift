import AppKit
import SwiftUI
import CoreLocation
import ServiceManagement
import Network
import OSLog

final class Monitor: NSObject, ObservableObject, CLLocationManagerDelegate {
    private let defaults = UserDefaults.standard
    private let location = CLLocationManager()
    private let service = SMAppService.agent(plistName: "io.github.rshumilov.WiFiReturn.watch.plist")
    private let paths = NWPathMonitor(requiredInterfaceType: .wifi)
    private let worker = DispatchQueue(label: "io.github.rshumilov.WiFiReturn.radio", qos: .utility)
    private var timer: Timer?
    private var activeCheck: DispatchWorkItem?
    private var pending = false
    private var retryAfter = Date.distantPast
    @Published private(set) var pair: Networks
    @Published private(set) var enabled: Bool
    @Published private(set) var login = false
    @Published private(set) var approvalNeeded = false
    @Published private(set) var reading = Reading(.starting)
    @Published private(set) var checked: Date?
    @Published private(set) var preparing = false
    @Published private(set) var checking = false
    @Published var error: String?

    override init() {
        let saved = Networks(reserve: UserDefaults.standard.string(forKey: "reserve") ?? "",
                             work: UserDefaults.standard.string(forKey: "work") ?? "")
        pair = saved
        enabled = UserDefaults.standard.bool(forKey: "on") && saved.valid
        super.init()
    }

    func start() {
        location.delegate = self
        refreshLogin()
        paths.pathUpdateHandler = { [weak self] _ in DispatchQueue.main.async { self?.check() } }
        paths.start(queue: DispatchQueue(label: "io.github.rshumilov.WiFiReturn.path"))
        NSWorkspace.shared.notificationCenter.addObserver(self, selector: #selector(woke),
            name: NSWorkspace.didWakeNotification, object: nil)
        timer = Timer.scheduledTimer(withTimeInterval: 45, repeats: true) { [weak self] _ in self?.check() }
        timer?.tolerance = 3
        check()
    }

    @objc private func woke() {
        DispatchQueue.main.asyncAfter(deadline: .now() + 4) { self.check() }
    }

    func refreshLogin() {
        login = service.status == .enabled
        approvalNeeded = service.status == .requiresApproval
    }

    func setLogin(_ value: Bool) {
        error = nil
        do {
            if value {
                if service.status == .notRegistered || service.status == .notFound { try service.register() }
                if service.status == .requiresApproval { SMAppService.openSystemSettingsLoginItems() }
                if service.status == .notFound { error = "macOS couldn’t find the WiFiReturn background service." }
                if service.status == .enabled && SMAppService.mainApp.status == .enabled {
                    try SMAppService.mainApp.unregister()
                }
            } else if service.status == .enabled || service.status == .requiresApproval {
                try service.unregister()
            }
        } catch { self.error = "Couldn’t update Launch at Login. \(error.localizedDescription)" }
        refreshLogin()
    }

    func setEnabled(_ value: Bool) {
        guard !value || pair.valid else { error = "Choose two different networks."; return }
        defaults.set(value, forKey: "on")
        enabled = value
        invalidate()
        if value && location.authorizationStatus == .notDetermined { requestLocation() }
        check()
    }

    func setNetworks(_ value: Networks) {
        guard value.valid, value != pair else { return }
        defaults.set(value.reserve, forKey: "reserve")
        defaults.set(value.work, forKey: "work")
        pair = value
        invalidate()
        check()
    }

    private func invalidate() {
        activeCheck?.cancel()
        retryAfter = .distantPast
        checked = nil
        error = nil
    }

    func requestLocation() {
        if location.authorizationStatus == .notDetermined {
            location.requestWhenInUseAuthorization()
        } else if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocationServices") {
            NSWorkspace.shared.open(url)
        }
    }

    func locationManagerDidChangeAuthorization(_ manager: CLLocationManager) {
        activeCheck?.cancel()
        check()
    }

    func prepare() {
        guard !preparing else { return }
        let name = pair.work
        preparing = true
        error = nil
        activeCheck?.cancel()
        worker.async {
            let ok = Password.prepare(name)
            DispatchQueue.main.async {
                self.preparing = false
                guard name == self.pair.work else { self.check(); return }
                if !ok { self.error = "Save the password for “\(name)” in Wi-Fi settings, then try again." }
                self.check(manual: ok)
            }
        }
    }

    func check(manual: Bool = false) {
        if manual { retryAfter = .distantPast }
        guard enabled else { reading = Reading(.paused); return }
        guard location.authorizationStatus == .authorizedAlways || location.authorizationStatus == .authorized
        else { reading = Reading(.location); return }
        guard !preparing else { return }
        guard activeCheck == nil else { pending = true; return }
        checking = true
        let networks = pair
        let coolingDown = Date() < retryAfter
        let cancellation = DispatchWorkItem {}
        activeCheck = cancellation
        worker.async {
            let result = Radio.check(networks, coolingDown: coolingDown, cancelled: { cancellation.isCancelled }) {
                DispatchQueue.main.async {
                    if !cancellation.isCancelled { self.reading = Reading(.joining, networks.reserve) }
                }
            }
            DispatchQueue.main.async {
                self.activeCheck = nil
                self.checking = false
                if !cancellation.isCancelled {
                    self.checked = Date()
                    if result.state == .failed { self.retryAfter = Date().addingTimeInterval(300) }
                    if result.state == .home || result.state == .returned { self.retryAfter = .distantPast }
                    if result.state == .returned {
                        self.defaults.set(Date(), forKey: "lastReturn")
                        self.defaults.set(networks.work, forKey: "lastTarget")
                    }
                    self.reading = result
                }
                if self.pending || cancellation.isCancelled || result.state == .starting {
                    self.pending = false
                    self.check()
                }
            }
        }
    }

    var summary: String {
        switch reading.state {
        case .starting: return "Checking connection…"
        case .paused: return "Auto-return paused"
        case .location: return "Allow location access to read Wi-Fi network names."
        case .password: return "Allow access to the saved password for “\(pair.work)”."
        case .off: return "Wi-Fi is off or unavailable"
        case .disconnected: return "Waiting for a Wi-Fi connection"
        case .home: return "Connected to your preferred network"
        case .elsewhere: return "Auto-return starts when you join “\(pair.reserve)”."
        case .waiting: return "Waiting for a stronger signal from “\(pair.work)”"
        case .joining: return "Connecting to “\(pair.work)”…"
        case .returned: return "Back on your preferred network"
        case .scanFailed: return "Scan failed. Retrying in 45 seconds."
        case .failed, .cooldown:
            return "Couldn’t connect. Retrying at \(retryAfter.formatted(date: .omitted, time: .standard))."
        }
    }

    var lastReturn: Date? {
        guard defaults.string(forKey: "lastTarget") == pair.work else { return nil }
        return defaults.object(forKey: "lastReturn") as? Date
    }

    var symbol: String {
        switch reading.state {
        case .paused: return "pause.circle"
        case .location, .password, .failed, .cooldown, .scanFailed: return "exclamationmark.triangle"
        case .off, .disconnected: return "wifi.slash"
        case .home, .returned: return "wifi"
        default: return "arrow.triangle.2.circlepath"
        }
    }
}

// Accessory apps lack the Edit menu that normally routes shortcuts to field editors.
final class WiFiApplication: NSApplication {
    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown,
           event.modifierFlags.intersection(.deviceIndependentFlagsMask) == .command,
           let editor = keyWindow?.firstResponder as? NSTextView {
            switch event.charactersIgnoringModifiers {
            case "a": editor.selectAll(nil); return
            case "c": editor.copy(nil); return
            case "v": editor.pasteAsPlainText(nil); return
            case "x": editor.cut(nil); return
            default: break
            }
        }
        super.sendEvent(event)
    }
}

final class SettingsWindow: NSWindow {
    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask)
        if modifiers == .command, event.charactersIgnoringModifiers == "w", attachedSheet == nil {
            performClose(nil)
            return true
        }
        return super.performKeyEquivalent(with: event)
    }
}

final class Controller: NSObject, NSApplicationDelegate, NSWindowDelegate {
    private let monitor = Monitor()
    private let log = Logger(subsystem: "io.github.rshumilov.WiFiReturn", category: "Lifecycle")
    private var settings: NSWindow?

    func applicationDidFinishLaunching(_ notification: Notification) {
        monitor.start()
        if CommandLine.arguments.contains("--background") {
            log.notice("Started in the background")
        } else {
            showSettings()
        }
    }

    func applicationDidBecomeActive(_ notification: Notification) {
        guard settings?.isVisible == true else { return }
        monitor.refreshLogin()
        monitor.check()
    }

    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows: Bool) -> Bool {
        showSettings()
        return false
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
        false
    }

    func windowWillClose(_ notification: Notification) {
        settings = nil
        log.notice("Settings closed")
    }

    private func showSettings() {
        monitor.refreshLogin()
        if settings == nil {
            let content = NSHostingView(rootView: Panel(model: monitor, quit: { [weak self] in self?.quit() }))
            content.sizingOptions = [.minSize, .maxSize, .intrinsicContentSize]
            let window = SettingsWindow(contentRect: NSRect(origin: .zero, size: content.fittingSize),
                                        styleMask: [.titled, .closable], backing: .buffered, defer: false)
            window.contentView = content
            window.title = "WiFiReturn"
            window.delegate = self
            window.titlebarAppearsTransparent = true
            window.isReleasedWhenClosed = false
            window.isRestorable = false
            window.collectionBehavior = [.moveToActiveSpace]
            window.center()
            settings = window
            log.notice("Created settings window")
        }
        settings?.makeKeyAndOrderFront(nil)
        NSApp.activate()
    }

    private func quit() {
        monitor.refreshLogin()
        if monitor.login || monitor.approvalNeeded {
            let alert = NSAlert()
            alert.messageText = "Turn off Launch at Login and quit WiFiReturn?"
            alert.addButton(withTitle: "Cancel")
            alert.addButton(withTitle: "Turn Off and Quit")
            guard alert.runModal() == .alertSecondButtonReturn else { return }
            monitor.setLogin(false)
            guard !monitor.login && !monitor.approvalNeeded else { return }
        }
        NSApp.terminate(nil)
    }
}

@main
enum WiFiReturn {
    static func main() {
        let app = WiFiApplication.shared
        let controller = Controller()
        app.setActivationPolicy(.accessory)
        app.delegate = controller
        withExtendedLifetime(controller) { app.run() }
    }
}
