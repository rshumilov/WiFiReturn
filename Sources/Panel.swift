import SwiftUI

// The standalone Command Line Tools ship the property wrapper without the Xcode State macro plugin.
private typealias ViewState<Value> = SwiftUI.State<Value>

struct Panel: View {
    @ObservedObject var model: Monitor
    let quit: () -> Void
    @ViewState private var editing = false

    private var tint: Color {
        switch model.reading.state {
        case .home, .returned: return .green
        case .password, .location, .failed, .cooldown, .scanFailed: return .orange
        case .paused, .off, .disconnected: return .secondary
        default: return .accentColor
        }
    }

    var body: some View {
        if !model.pair.valid {
            NetworkEditor(model: model, pair: model.pair, cancel: quit)
        } else {
            settings
        }
    }

    private var settings: some View {
        VStack(alignment: .leading, spacing: 22) {
            HStack(spacing: 16) {
                Image(systemName: model.symbol)
                    .font(.system(size: 28, weight: .medium))
                    .foregroundStyle(tint)
                    .frame(width: 48, height: 48)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 4) {
                    Text(model.reading.current ?? "Wi-Fi")
                        .font(.system(size: 27, weight: .semibold))
                        .lineLimit(1).truncationMode(.middle)
                    Text(model.summary).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 0)
            }
            if model.reading.state == .location {
                Button("Allow Location Access") { model.requestLocation() }
                    .buttonStyle(.borderedProminent)
            } else if model.reading.state == .password {
                Button(model.preparing ? "Requesting Access…" : "Allow Password Access") { model.prepare() }
                    .buttonStyle(.borderedProminent).disabled(model.preparing)
            }
            VStack(spacing: 14) {
                HStack {
                    Text("Preferred network")
                    Spacer()
                    Text(model.pair.work).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                }
                HStack {
                    Text("Backup network")
                    Spacer()
                    Text(model.pair.reserve).fontWeight(.medium).lineLimit(1).truncationMode(.middle)
                }
                HStack {
                    Button("Edit Networks…") { editing = true }.buttonStyle(.link)
                    Spacer()
                }
            }
            .padding(16)
            .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 14))
            VStack(alignment: .leading, spacing: 13) {
                HStack {
                    Text("Auto-return")
                    Spacer()
                    Toggle("Auto-return", isOn: Binding(get: { model.enabled }, set: model.setEnabled)).labelsHidden()
                }
                HStack {
                    Text("Launch at login")
                    Spacer()
                    Toggle("Launch at login", isOn: Binding(get: { model.login }, set: model.setLogin)).labelsHidden()
                }
                if model.approvalNeeded {
                    Button("Allow in System Settings…") { model.setLogin(true) }.buttonStyle(.link)
                }
            }
            .toggleStyle(.switch)
            if let error = model.error {
                Text(error).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true)
            }
            VStack(spacing: 6) {
                if let date = model.checked {
                    HStack {
                        Text("Last check")
                        Spacer()
                        Text(date, format: .dateTime.hour().minute().second())
                    }
                }
                if let date = model.lastReturn {
                    HStack {
                        Text("Last return")
                        Spacer()
                        Text(date, format: .dateTime.month().day().hour().minute())
                    }
                }
            }
            .font(.callout).foregroundStyle(.secondary).monospacedDigit()
            HStack {
                Button(model.login || model.approvalNeeded ? "Quit…" : "Quit", action: quit)
                Spacer()
                Button { model.check(manual: true) } label: {
                    Label("Check Now", systemImage: "arrow.clockwise")
                }
                .keyboardShortcut("r")
                .disabled(!model.enabled || model.checking || model.preparing)
            }
        }
        .padding(.horizontal, 26).padding(.top, 20).padding(.bottom, 24)
        .frame(width: 408)
        .fixedSize(horizontal: false, vertical: true)
        .sheet(isPresented: $editing) {
            NetworkEditor(model: model, pair: model.pair, cancel: { editing = false })
        }
    }
}

private struct NetworkEditor: View {
    @ObservedObject var model: Monitor
    let cancel: () -> Void
    @ViewState private var reserve: String
    @ViewState private var work: String

    init(model: Monitor, pair: Networks, cancel: @escaping () -> Void) {
        self.model = model
        self.cancel = cancel
        _reserve = State(initialValue: pair.reserve)
        _work = State(initialValue: pair.work)
    }

    var body: some View {
        let pair = Networks(reserve: reserve, work: work)
        VStack(alignment: .leading, spacing: 18) {
            Text("Wi-Fi Networks").font(.title2.weight(.semibold))
            Form {
                TextField("Preferred network", text: $work)
                TextField("Backup network", text: $reserve)
            }
            if !pair.valid && !work.isEmpty && !reserve.isEmpty {
                Text("Enter two different network names, each up to 32 bytes.").foregroundStyle(.red)
            }
            if model.pair.valid && pair.work == model.pair.work {
                Button("Update Saved Password…") { cancel(); model.prepare() }
                    .buttonStyle(.link).disabled(model.preparing)
            }
            HStack {
                Spacer()
                Button(model.pair.valid ? "Cancel" : "Quit", action: cancel).keyboardShortcut(.cancelAction)
                Button("Save") {
                    if model.pair.valid { cancel() }
                    model.setNetworks(pair)
                }
                    .keyboardShortcut(.defaultAction).disabled(!pair.valid)
            }
        }.padding(24).frame(width: model.pair.valid ? 384 : 408)
    }
}
