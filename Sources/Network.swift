import Foundation
import CoreWLAN
import Security
import LocalAuthentication

struct Networks: Equatable {
    let reserve: String
    let work: String

    static func == (lhs: Networks, rhs: Networks) -> Bool {
        lhs.reserve.utf8.elementsEqual(rhs.reserve.utf8) && lhs.work.utf8.elementsEqual(rhs.work.utf8)
    }

    var valid: Bool {
        [reserve, work].allSatisfy { (1...32).contains($0.utf8.count) && !$0.contains("\0") }
            && Data(reserve.utf8) != Data(work.utf8)
    }

    func mayScan(current: Data?, enabled: Bool, coolingDown: Bool) -> Bool {
        valid && enabled && !coolingDown && current == Data(reserve.utf8)
    }

    func matches(_ ssid: Data?, secure: Bool, signal: Int) -> Bool {
        ssid == Data(work.utf8) && secure && (-75 ... -1).contains(signal)
    }
}

enum Password {
    private static func item(_ name: String) -> [String: Any] {
        [kSecClass as String: kSecClassGenericPassword,
         kSecAttrService as String: "io.github.rshumilov.WiFiReturn.network",
         kSecAttrAccount as String: name,
         kSecAttrSynchronizable as String: false]
    }

    private static func read(_ query: [String: Any], interactive: Bool) -> Data? {
        var request = query
        request[kSecReturnData as String] = true
        request[kSecMatchLimit as String] = kSecMatchLimitOne
        if !interactive {
            let context = LAContext()
            context.interactionNotAllowed = true
            request[kSecUseAuthenticationContext as String] = context
        }
        var result: CFTypeRef?
        guard SecItemCopyMatching(request as CFDictionary, &result) == errSecSuccess,
              let data = result as? Data, !data.isEmpty else { return nil }
        return data
    }

    static func saved(_ name: String) -> String? {
        guard let data = read(item(name), interactive: false) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    // Only an explicit click may open a Keychain dialog. Background joins read our local item.
    static func prepare(_ name: String) -> Bool {
        let network: [String: Any] = [
            kSecClass as String: kSecClassGenericPassword,
            kSecAttrDescription as String: "AirPort network password",
            kSecAttrAccount as String: name
        ]
        var data = read(network, interactive: true)
        if data == nil {
            for domain in [CWKeychainDomain.user, .system] {
                var value: NSString?
                if CWKeychainFindWiFiPassword(domain, Data(name.utf8), &value) == errSecSuccess,
                   let password = value as String?, !password.isEmpty {
                    data = Data(password.utf8)
                    break
                }
            }
        }
        guard let data, !data.isEmpty else { return false }
        let changes: [String: Any] = [
            kSecValueData as String: data,
            kSecAttrLabel as String: "WiFiReturn · \(name)"
        ]
        let query = item(name)
        let status = SecItemAdd(query.merging(changes) { _, new in new } as CFDictionary, nil)
        if status == errSecDuplicateItem {
            guard SecItemUpdate(query as CFDictionary, changes as CFDictionary) == errSecSuccess else { return false }
        } else if status != errSecSuccess { return false }
        return read(query, interactive: false) == data
    }
}

enum ResultState: Equatable {
    case starting, paused, location, password, off, disconnected, home, elsewhere
    case waiting, joining, returned, failed, scanFailed, cooldown
}

struct Reading {
    let state: ResultState
    let current: String?

    init(_ state: ResultState, _ current: String? = nil) {
        self.state = state
        self.current = current
    }
}

enum Radio {
    static func candidate(_ wifi: CWInterface, _ pair: Networks) throws -> CWNetwork? {
        try wifi.scanForNetworks(withSSID: nil).filter { network in
            let secure = network.supportsSecurity(.wpa2Personal) ||
                network.supportsSecurity(.wpa3Personal) || network.supportsSecurity(.wpa3Transition)
            return pair.matches(network.ssidData, secure: secure, signal: network.rssiValue)
        }.max { $0.rssiValue < $1.rssiValue }
    }

    static func check(_ pair: Networks, coolingDown: Bool, cancelled: () -> Bool,
                      joining: () -> Void) -> Reading {
        guard let wifi = CWWiFiClient.shared().interface(), wifi.powerOn() else { return Reading(.off) }
        let current = wifi.ssid()
        guard let ssid = wifi.ssidData() else { return Reading(.disconnected) }
        guard ssid == Data(pair.work.utf8) || ssid == Data(pair.reserve.utf8) else {
            return Reading(.elsewhere, current)
        }
        guard let password = Password.saved(pair.work) else { return Reading(.password, current) }
        if ssid == Data(pair.work.utf8) { return Reading(.home, current) }
        if coolingDown { return Reading(.cooldown, current) }

        let target: CWNetwork
        do {
            guard let match = try candidate(wifi, pair) else { return Reading(.waiting, wifi.ssid()) }
            target = match
        } catch { return Reading(.scanFailed, wifi.ssid()) }

        // A scan can take seconds. Recheck the live source and cancellation immediately before joining.
        guard pair.mayScan(current: wifi.ssidData(), enabled: !cancelled(), coolingDown: false)
        else { return Reading(.starting, wifi.ssid()) }
        joining()
        do { try wifi.associate(to: target, password: password) }
        catch { return Reading(.failed, wifi.ssid()) }
        for _ in 0..<24 {
            if wifi.ssidData() == Data(pair.work.utf8) { return Reading(.returned, wifi.ssid()) }
            if cancelled() { break }
            Thread.sleep(forTimeInterval: 0.5)
        }
        return Reading(.failed, wifi.ssid())
    }
}
