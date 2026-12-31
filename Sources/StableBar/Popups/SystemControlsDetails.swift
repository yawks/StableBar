import SwiftUI

struct SystemControlsDetails: View {
    let style: WidgetStyle
    let context: BlockContext
    let appearance: WidgetAppearance
    let toggles: QuickToggles
    @Environment(\.fixedDate) private var fixedDate
    @State private var lastPickedColor: NSColor?
    @State private var mirroring = SystemPanelStateMachine()
    @State private var mirroringTask: Task<Void, Never>?

    private var radius: Double { max(appearance.cornerRadius - 2, 0) }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            QuickTogglesDetails(tiles: [.wifi, .bluetooth], style: style, context: context, appearance: appearance,
                               toggles: toggles, stackedConnections: true, airDrop: toggles.airDrop)
            card {
                if let fixedDate {
                    awake(at: fixedDate)
                } else if case .on(.minutes, _) = toggles.keepAwake.state.mode {
                    TimelineView(.periodic(from: .now, by: 30)) { awake(at: $0.date) }
                } else {
                    awake(at: .distantPast)
                }
            }
            card {
                audio(input: false)
                Rectangle().fill(appearance.foreground.opacity(0.08)).frame(height: 1)
                audio(input: true)
            }
            screenMirroring
            HStack(spacing: 10) {
                card {
                    HStack(spacing: 6) {
                        Image(systemName: QuickTile.darkMode.symbol)
                        Text("Dark Mode").font(.system(size: 12, weight: .medium))
                        Spacer(minLength: 0)
                        PhysicalSwitch(isOn: toggles.states[.darkMode] == true, label: "Dark Mode", appearance: appearance) { _ in
                            toggles.toggle(.darkMode, from: toggles.states[.darkMode] == true)
                        }
                        .disabled(toggles.states[.darkMode] == nil || toggles.running.contains(.darkMode))
                    }
                    if toggles.running.contains(.darkMode) {
                        Text("Changing…").font(.system(size: 10)).opacity(0.6)
                    }
                }
                card {
                    Button { toggles.press(.colorPicker) } label: {
                        HStack(spacing: 6) {
                            Image(systemName: toggles.done == .colorPicker ? "checkmark" : QuickTile.colorPicker.symbol)
                            Text("Color Picker").font(.system(size: 12, weight: .medium))
                            Spacer(minLength: 0)
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(PressButtonStyle())
                    .help("Pick a color on screen and copy its hex code")
                    .modifier(FocusRing(cornerRadius: radius))
                }
            }
            CollapsibleDetails(open: toggles.pickedColor != nil, radius: radius, topGap: 0) {
                if let color = toggles.pickedColor ?? lastPickedColor {
                    HStack(spacing: 6) {
                        Circle().fill(Color(nsColor: color)).frame(width: 14, height: 14)
                            .overlay(Circle().pixelBorder(appearance.foreground.opacity(0.25)))
                        Text("Copied \(QuickToggles.hex(color))").font(.system(size: 11, weight: .medium))
                    }
                    .frame(maxWidth: .infinity)
                }
            }
        }
        .foregroundStyle(appearance.foreground)
        .tint(appearance.accent)
        .task { await toggles.airDrop.follow() }
        .onDisappear {
            mirroringTask?.cancel()
            _ = mirroring.handle(.cancelled)
        }
        .onChange(of: toggles.pickedColor, initial: true) { _, color in
            if let color { lastPickedColor = color }
        }
    }

    private var screenMirroring: some View {
        card {
            Button(action: openScreenMirroring) {
                HStack(spacing: 8) {
                    Image(systemName: "rectangle.on.rectangle")
                    Text(mirroring.mode == .opening ? "Opening Screen Mirroring…" : "Screen Mirroring")
                        .font(.system(size: 12, weight: .medium))
                    Spacer(minLength: 0)
                    Image(systemName: "chevron.right").font(.system(size: 10, weight: .semibold)).opacity(0.5)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(PressButtonStyle())
            .disabled(mirroring.mode == .opening)
            .help("Choose an AirPlay display or iPad in macOS Screen Mirroring")
            .modifier(FocusRing(cornerRadius: radius))
            if case let .failed(message) = mirroring.mode {
                Text(message).font(.system(size: 11)).opacity(0.7).fixedSize(horizontal: false, vertical: true)
                SoundLink(title: "Displays Settings…", appearance: appearance) {
                    context.open(OpenTarget("x-apple.systempreferences:com.apple.Displays-Settings.extension")!)
                }
            }
        }
    }

    private func openScreenMirroring() {
        guard mirroring.handle(.open) != nil else { return }
        mirroringTask = Task {
            do {
                try await context.openScreenMirroring()
                try Task.checkCancellation()
                _ = mirroring.handle(.opened)
                context.close()
            } catch is CancellationError {
                _ = mirroring.handle(.cancelled)
            } catch {
                _ = mirroring.handle(.failed(errorMessage(error)))
            }
        }
    }

    private func card(@ViewBuilder _ content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: 10, content: content)
            .padding(12)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(RoundedRectangle(cornerRadius: radius).fill(appearance.foreground.opacity(0.07)))
    }

    private func awake(at date: Date) -> some View {
        let state = toggles.keepAwake.state
        let chosen: KeepAwakeState.Until? = if case let .on(until, _) = state.mode { until } else { nil }
        return VStack(alignment: .leading, spacing: 10) {
            HStack(spacing: 6) {
                Image(systemName: QuickTile.keepAwake.symbol)
                Text("Keep Awake").font(.system(size: 13, weight: .semibold))
                Spacer(minLength: 4)
                Text(Self.awakeStatus(state, at: date)).font(.system(size: 11)).monospacedDigit().opacity(0.6).lineLimit(1)
            }
            KeepAwakeDurationControl(choices: Self.durations, chosen: chosen, radius: min(radius, 8), appearance: appearance) { until in
                if let until { toggles.keepAwake.turnOn(until) } else { toggles.keepAwake.turnOff() }
            }
        }
    }

    static let durations: [(title: String, label: String, until: KeepAwakeState.Until?)] = [
        ("Off", "Off", nil), ("15 min", "15 minutes", .minutes(15)), ("30 min", "30 minutes", .minutes(30)),
        ("1 h", "1 hour", .minutes(60)), ("4 h", "4 hours", .minutes(240))
    ]

    static func awakeStatus(_ state: KeepAwakeState, at date: Date) -> String {
        switch state.mode {
        case .off: return "Off"
        case _ where state.holding == nil: return "Paused on battery"
        case .on(.minutes, _): return "\(state.minutesLeft(at: date) ?? 0) min left"
        case let .on(.appQuits(app), _): return "Until \(app.name) quits"
        case .on: return "Until turned off"
        }
    }

    @ViewBuilder private func audio(input: Bool) -> some View {
        if let output = context.providerOutput(input ? DataSourceType.microphone.name : DataSourceType.audio.name) {
            AudioDeviceControls(input: input, fields: output.fields ?? [:], volume: output.values?["volume"],
                                devices: output.lists?["devices"] ?? [], style: style, context: context, appearance: appearance,
                                explainsUnavailable: true)
        } else {
            Text(input ? "Microphone unavailable" : "Sound unavailable").font(.system(size: 12)).opacity(0.6)
        }
    }
}

/// Kept inside the expanded Wi-Fi details, so address reads stop as soon as the details close.
struct WiFiConnectionInfo: View {
    let fields: [String: String]
    var sampleAddress: String?
    @State private var address: String?
    @Environment(\.fixedDate) private var fixedDate

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if fields["power"] == "on" {
                if let rssi = fields["rssi"] {
                    info("Signal", "\(rssi) dBm")
                }
                info("IPv4 address", (fixedDate != nil ? sampleAddress : address) ?? "Unavailable")
                    .textSelection(.enabled)
            }
        }
        .font(.system(size: 11))
        .padding(.bottom, 4)
        .task(id: [fields["interface"], fields["power"]]) {
            guard fixedDate == nil, fields["power"] == "on", let interface = fields["interface"] else { return }
            while !Task.isCancelled {
                let next = try? await BlockingWork.run { NetworkDetails.ipv4Address(on: interface) }
                guard !Task.isCancelled else { return }
                if next != address { address = next }
                try? await Task.sleep(for: .seconds(2))
            }
        }
    }

    private func info(_ title: String, _ value: String) -> some View {
        HStack {
            Text(title).opacity(0.6)
            Spacer()
            Text(verbatim: value).monospacedDigit()
        }
    }
}
