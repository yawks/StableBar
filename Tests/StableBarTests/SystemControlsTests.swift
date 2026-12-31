import Foundation
import Testing
@testable import StableBar

private func controlsConfiguration(_ extra: String = "") throws -> Configuration {
    try JSONDecoder().decode(Configuration.self, from: Data("""
    {"widgets":[{"id":"controls","type":"systemControls","position":"right"\(extra)}]}
    """.utf8))
}

@Test func systemControlsIsSeparateFromBothMacOSControlCenterAndQuickToggles() throws {
    let configuration = try controlsConfiguration()
    let widget = try #require(configuration.widgets.first)
    #expect(widget.content == .systemControls)
    #expect(widget.content != .controlCenter)
    #expect(widget.content != .quickToggles(tiles: QuickTile.standard))
    #expect(WidgetDisplayName.title(for: widget.content) == "System controls")
    #expect(widget.label(output: nil, activeApp: nil, date: .now).icon == "switch.2")
    #expect(widget.hasKeepAwakeIndicator)
    let popup = try #require(widgetPopup(widget, popups: [:], chrome: nil, providerType: nil))
    guard case .systemControls = popup.layout.content else {
        Issue.record("Expected the independent system controls panel")
        return
    }
    #expect(popup.animation != nil)
    #expect(popup.layout.dataNeeds(liveLeaves: false).readsAll)
}

@Test func systemControlsHasOnlyFourPanelProvidersAndNeverStartsTheMixerOrNowPlaying() throws {
    let configuration = try controlsConfiguration()
    #expect(configuration.activeProviders == ["wifi", "bluetooth", "audio", "microphone"])
    #expect(configuration.panelOnlyProviders == configuration.activeProviders)
    #expect(Set(configuration.providerNames(readByPanelOf: configuration.widgets[0])) == configuration.activeProviders)
    #expect(configuration.providerNames(readBy: configuration.widgets[0]).isEmpty)
    let disabled = try controlsConfiguration(#","enabled":false"#)
    #expect(disabled.activeProviders.isEmpty)
    #expect(disabled.panelOnlyProviders.isEmpty)
}

@Test func systemControlsSharesProvidersWithoutSuspendingAnotherWidgetsSound() throws {
    let configuration = try JSONDecoder().decode(Configuration.self, from: Data(#"""
    {"widgets":[{"id":"controls","type":"systemControls","position":"right"},
                {"id":"sound","type":"audio","position":"right","details":true},
                {"id":"quick","type":"quickToggles","position":"right"}]}
    """#.utf8))
    #expect(configuration.panelOnlyProviders == ["wifi", "bluetooth"])
    #expect(configuration.activeProviders == ["wifi", "bluetooth", "audio", "microphone", "nowPlaying"])
}

@Test func systemControlsDoesNotReadACustomProviderThatUsesANativeName() throws {
    let configuration = try JSONDecoder().decode(Configuration.self, from: Data(#"""
    {"providers":{"wifi":{"type":"command","command":"false"}},
     "widgets":[{"id":"controls","type":"systemControls","position":"right"}]}
    """#.utf8))
    #expect(!configuration.activeProviders.contains("wifi"))
    #expect(!configuration.providerNames(readByPanelOf: configuration.widgets[0]).contains("wifi"))
}

@Test func systemControlsHonorsCustomClicksAndPopups() throws {
    let command = try controlsConfiguration(#","onClick":"true""#).widgets[0]
    #expect(widgetPopup(command, popups: [:], chrome: nil, providerType: nil) == nil)
    let custom = try controlsConfiguration(#","popup":{"style":{},"layout":{"type":"text","text":"Own popup"}} "#).widgets[0]
    let popup = try #require(widgetPopup(custom, popups: [:], chrome: nil, providerType: nil))
    guard case .text("Own popup") = popup.layout.content else {
        Issue.record("Expected the widget’s own popup")
        return
    }
}

@Test @MainActor func systemControlsOffersOffAndExactlyTheRequestedDurations() {
    #expect(SystemControlsDetails.durations.map(\.title) == ["Off", "15 min", "30 min", "1 h", "4 h"])
    #expect(SystemControlsDetails.durations.map(\.until) == [nil, .minutes(15), .minutes(30), .minutes(60), .minutes(240)])
    let now = Date(timeIntervalSince1970: 1_000_000)
    var state = KeepAwakeState()
    #expect(SystemControlsDetails.awakeStatus(state, at: now) == "Off")
    _ = state.handle(.turnOn(.minutes(30), now: now))
    #expect(SystemControlsDetails.awakeStatus(state, at: now + 60) == "29 min left")
    _ = state.handle(.setOptions(.init(displaySleeps: false, onPowerOnly: true)))
    _ = state.handle(.powerChanged(onPower: false))
    #expect(SystemControlsDetails.awakeStatus(state, at: now + 60) == "Paused on battery")
    _ = state.handle(.turnOff)
    #expect(SystemControlsDetails.awakeStatus(state, at: now + 60) == "Off")
}

@Test func wifiAddressDoesNotFallBackToTheDefaultInterface() {
    #expect(NetworkDetails.ipv4Address(on: "stablebar-no-such-interface") == nil)
    #expect(NetworkDetails.ipv4Address(on: "lo0") == "127.0.0.1")
}

@Test func systemControlsWorksThroughIncludesTemplatesAndProfileOverrides() throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    try Data(#"""
    {"templates":{"controls":{"type":"systemControls","position":"right"}},
     "widgets":[{"id":"controls","template":"controls"}]}
    """#.utf8).write(to: directory.appending(path: "included.json"))
    let root = directory.appending(path: "config.json")
    try Data(#"""
    {"includes":["included.json"],
     "profiles":[{"name":"work","configuration":{"widgetOverrides":{"controls":{"position":"left"}}}}]}
    """#.utf8).write(to: root)
    var loader = ConfigurationLoader()
    let configuration = try loader.load(root)
    #expect(configuration.widgets[0].content == .systemControls)
    #expect(configuration.widgets[0].position == .left)
    #expect(configuration.panelOnlyProviders == ["wifi", "bluetooth", "audio", "microphone"])
}
