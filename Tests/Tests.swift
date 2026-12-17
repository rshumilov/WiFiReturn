import Foundation

@main
enum Tests {
    static func main() {
        let pair = Networks(reserve: "Home", work: "Studio")
        let reserve = Data(pair.reserve.utf8)
        let work = Data(pair.work.utf8)
        let empty = Networks(reserve: "", work: "")
        precondition(!empty.valid && !empty.mayScan(current: Data(), enabled: true, coolingDown: false))
        precondition(Networks(reserve: "Home", work: "Café") != Networks(reserve: "Home", work: "Cafe\u{301}"))
        precondition(pair.mayScan(current: reserve, enabled: true, coolingDown: false))
        for other in [nil, work, Data("Office".utf8), Data("Home ".utf8)] as [Data?] {
            precondition(!pair.mayScan(current: other, enabled: true, coolingDown: false))
        }
        precondition(!pair.mayScan(current: reserve, enabled: false, coolingDown: false))
        precondition(!pair.mayScan(current: reserve, enabled: true, coolingDown: true))
        precondition(pair.matches(work, secure: true, signal: -75))
        precondition(!pair.matches(work, secure: true, signal: -76))
        precondition(!pair.matches(work, secure: true, signal: 0))
        precondition(!pair.matches(work, secure: false, signal: -40))
        precondition(!pair.matches(reserve, secure: true, signal: -40))
        precondition(!pair.matches(nil, secure: true, signal: -40))
        for name in ["", "Home", String(repeating: "я", count: 17), "bad\0name"] {
            precondition(!Networks(reserve: "Home", work: name).valid)
        }
        precondition(Networks(reserve: "Home", work: String(repeating: "я", count: 16)).valid)
        print("Passed network selection, pause, cooldown, signal, security and SSID checks")
    }
}
