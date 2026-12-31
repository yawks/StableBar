import SwiftUI

/// Shared by Sound and System controls; no mixer or audio tap is started for these device controls.
struct AudioDeviceControls: View {
    let input: Bool
    let fields: [String: String]
    let volume: Double?
    let devices: [[String: String]]
    let style: WidgetStyle
    let context: BlockContext
    let appearance: WidgetAppearance
    var explainsUnavailable = false
    @State private var showsDevices = false

    private var radius: Double { max(appearance.cornerRadius - 2, 0) }
    private var name: String { input ? "Microphone" : "Sound" }
    private var muted: Bool { fields["muted"] == "true" }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            VStack(alignment: .leading, spacing: 10) {
                HStack(spacing: 8) {
                    VStack(alignment: .leading, spacing: 1) {
                        Text(name).font(.system(size: 13, weight: .semibold)).accessibilityAddTraits(.isHeader)
                        Text(fields["device"] ?? (input ? "No input" : "No output"))
                            .font(.system(size: 11)).opacity(0.6).lineLimit(1)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    if devices.count > 1 {
                        RoundButton(symbol: "chevron.down", active: false, label: showsDevices ? "Hide devices" : "Show devices",
                                    iconRotation: showsDevices ? 180 : 0, appearance: appearance) { showsDevices.toggle() }
                    }
                }
                if volume != nil || fields["muted"] != nil {
                    HStack(spacing: 8) {
                        if let volume {
                            level(volume)
                        } else {
                            Spacer()
                        }
                        if fields["muted"] != nil {
                            RoundButton(symbol: input ? "mic.slash.fill" : "speaker.slash.fill", active: muted,
                                        label: muted ? "Unmute \(name.lowercased())" : "Mute \(name.lowercased())", appearance: appearance) {
                                context.runAction(.set(input ? .inputMuted : .muted), ["VALUE": String(!muted)])
                            }
                        }
                    }
                }
                if explainsUnavailable, volume == nil {
                    Text(input ? "This input has no adjustable gain." : "Use this device’s own volume controls.")
                        .font(.system(size: 11)).opacity(0.6).fixedSize(horizontal: false, vertical: true)
                }
            }
            CollapsibleDetails(open: showsDevices && devices.count > 1, radius: radius, topGap: 10) {
                VStack(spacing: 2) {
                    ForEach(devices, id: \.["id"]) { device in
                        let name = device["name"] ?? ""
                        if let id = device["id"] {
                            SoundDeviceRow(name: name, symbol: SoundDetails.deviceSymbol(named: name, input: input),
                                           selected: device["selected"] == "true", radius: radius, appearance: appearance) {
                                context.runAction(.selectAudioDevice(id, input: input), ["VALUE": id])
                            }
                        }
                    }
                }
                .hoverLens(appearance.foreground.opacity(0.1), cornerRadius: radius)
            }
        }
    }

    private func level(_ value: Double) -> some View {
        let block = PopupBlock(content: .filledSlider(title: input ? "Input volume" : "Volume", source: "level",
                                                      minimum: 0, maximum: 1, step: 0.01, endStop: nil,
                                                      icon: input ? "mic.fill" : (muted || value <= 0.005 ? "speaker.slash.fill" : "speaker.wave.3.fill"),
                                                      action: .set(.volume)),
                               role: .slider, style: WidgetStyle(iconSize: 28 * 0.43, height: 28))
        return PopupBlockView(block: block, inheritedStyle: style, fields: [:],
                              context: BlockContext(values: ["level": value], roles: context.roles, continuousSliders: true,
                                                    open: { _ in }, runAction: { _, values in
                                  guard let value = values["VALUE"] else { return }
                                  context.runAction(.latest(.set(input ? .inputVolume : .volume)), ["VALUE": value])
                              }))
    }
}
