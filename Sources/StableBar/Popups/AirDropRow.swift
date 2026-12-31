import SwiftUI

struct AirDropRow: View {
    let control: AirDropControl
    let context: BlockContext
    let appearance: WidgetAppearance

    private var on: Bool { control.display.current.map { $0 != .off } ?? false }
    private var radius: Double { max(appearance.cornerRadius - 2, 0) }
    static let settings = OpenTarget("x-apple.systempreferences:com.apple.AirDrop-Handoff-Settings.extension")!

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: 10) {
                RoundFace(symbol: "dot.radiowaves.up.forward", active: on, size: 32, appearance: appearance)
                VStack(alignment: .leading, spacing: 1) {
                    Text("AirDrop").font(.system(size: 13, weight: .semibold))
                    Text(status).font(.system(size: 11)).opacity(0.6)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                PhysicalSwitch(isOn: on, label: "AirDrop", appearance: appearance) { control.setOn($0) }
                    .disabled(control.display.current == nil || control.display.isChanging)
            }
            CollapsibleDetails(open: control.display.error != nil || control.display == .unavailable, radius: radius, topGap: 8) {
                VStack(alignment: .leading, spacing: 4) {
                    if let error = control.display.error {
                        Text(error).font(.system(size: 11)).opacity(0.7).fixedSize(horizontal: false, vertical: true)
                    }
                    SoundLink(title: "AirDrop Settings…", appearance: appearance) { context.open(Self.settings) }
                }
            }
        }
    }

    private var status: String {
        switch control.display {
        case .loading: "Checking…"
        case .unavailable: "Unavailable on this Mac"
        case .changing: "Changing…"
        case let .ready(mode), let .failed(mode, _): mode.title
        }
    }
}
