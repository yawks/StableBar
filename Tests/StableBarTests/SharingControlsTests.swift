import Foundation
import Testing
@testable import StableBar

@Test func airDropEnableAlwaysChoosesContactsAndNeverRestoresEveryone() {
    var state = AirDropStateMachine(sample: .everyone)
    _ = state.handle(.opened)
    #expect(state.handle(.setOn(false)) == [.write(.off)])
    #expect(state.current == .off)
    #expect(state.handle(.setOn(true)).isEmpty)
    #expect(state.handle(.observed(.off)).isEmpty)
    #expect(state.mode == .ready(.off))
    #expect(state.handle(.setOn(true)) == [.write(.contactsOnly)])
    #expect(state.handle(.observed(.contactsOnly)).isEmpty)
    #expect(state.mode == .ready(.contactsOnly))
}

@Test func airDropWaitsForTheSystemAndReportsARejectedChangeInsteadOfLeavingAnOptimisticSwitch() {
    var state = AirDropStateMachine(sample: .off)
    _ = state.handle(.opened)
    _ = state.handle(.setOn(true))
    for _ in 0..<19 {
        #expect(state.handle(.observed(.off)).isEmpty)
        #expect(state.isChanging)
    }
    _ = state.handle(.observed(.off))
    #expect(!state.isChanging)
    #expect(state.current == .off)
    #expect(state.error != nil)
    let failed = state.mode
    _ = state.handle(.observed(.off))
    #expect(state.mode == failed)
    #expect(state.handle(.setOn(true)) == [.write(.contactsOnly)])
}

@Test func airDropClosingDuringAChangeKeepsTheClientUntilConfirmation() {
    var state = AirDropStateMachine(sample: .off)
    _ = state.handle(.opened)
    _ = state.handle(.setOn(true))
    #expect(state.handle(.closed).isEmpty)
    #expect(state.readers == 0)
    #expect(state.handle(.observed(.contactsOnly)) == [.release])
    #expect(state.mode == .ready(.contactsOnly))
}

@Test func airDropMultipleOpenPanelsReleaseOnlyAfterTheLastOneCloses() {
    var state = AirDropStateMachine(sample: .off)
    _ = state.handle(.opened)
    _ = state.handle(.opened)
    #expect(state.handle(.closed).isEmpty)
    #expect(state.readers == 1)
    #expect(state.handle(.closed) == [.release])
}

@Test func airDropUnavailableAPIsDisableTheControlAndCannotWrite() {
    var state = AirDropStateMachine()
    _ = state.handle(.opened)
    _ = state.handle(.observed(nil))
    #expect(state.mode == .unavailable)
    #expect(state.handle(.setOn(true)).isEmpty)
    #expect(state.current == nil)
    #expect(state.handle(.closed) == [.release])
}

@Test func airDropMissingSetterEndsAPendingChangeAndReleasesAHiddenClient() {
    var state = AirDropStateMachine(sample: .off)
    _ = state.handle(.setOn(true))
    #expect(state.handle(.writeUnavailable) == [.release])
    #expect(state.mode == .unavailable)
}

@Test func airDropUnrecognizedSystemValuesNeverPretendToBeOff() {
    #expect(AirDropMode(systemPreference: "Off") == .off)
    #expect(AirDropMode(systemPreference: "Contacts Only") == .contactsOnly)
    #expect(AirDropMode(systemPreference: "Everyone") == .everyone)
    #expect(AirDropMode(systemPreference: "new mode") == nil)
    #expect(AirDropMode(systemPreference: nil) == nil)
}

@Test @MainActor func airDropSamplesNeverReadOrChangeTheMac() async {
    let sample = AirDropControl(sample: .contactsOnly)
    await sample.follow()
    sample.setOn(false)
    #expect(sample.state.mode == .ready(.contactsOnly))
    let unavailable = AirDropControl(sample: nil)
    #expect(unavailable.state.mode == .unavailable)
}

@Test func screenMirroringRequestIgnoresDuplicateClicksAndCanRetryAnError() {
    var state = SystemPanelStateMachine()
    #expect(state.handle(.open) == .open)
    #expect(state.mode == .opening)
    #expect(state.handle(.open) == nil)
    _ = state.handle(.failed("Not found"))
    #expect(state.mode == .failed("Not found"))
    #expect(state.handle(.open) == .open)
    _ = state.handle(.opened)
    #expect(state.mode == .idle)
    _ = state.handle(.open)
    _ = state.handle(.cancelled)
    #expect(state.mode == .idle)
}

@Test func screenMirroringSearchMatchesOnlyTheModuleAndNeverAReceiver() {
    struct Node { let id: String; var children: [Node] = [] }
    let root = Node(id: "window", children: [
        .init(id: "screen-mirroring-device-Living-Room"),
        .init(id: "controlcenter-screen-mirroring"),
        .init(id: "screen-mirroring-preferences")
    ])
    let found = ScreenMirroring.first(in: [root], identifiers: ScreenMirroring.moduleIdentifiers,
                                      identifier: { $0.id }, children: { $0.children })
    #expect(found?.id == "controlcenter-screen-mirroring")
    #expect(!ScreenMirroring.moduleIdentifiers.contains("screen-mirroring-device-Living-Room"))
    #expect(!ScreenMirroring.moduleIdentifiers.contains("screen-mirroring-preferences"))
    #expect(ScreenMirroring.menuExtraIdentifiers.contains("com.apple.menuextra.screen-mirroring"))
}

@Test func screenMirroringSearchIsBoundedEvenWhenAccessibilityContainsCycles() {
    let found = ScreenMirroring.first(in: [0], identifiers: ScreenMirroring.moduleIdentifiers,
                                      identifier: { _ in "other" }, children: { [$0] }, limit: 10)
    #expect(found == nil)
}
