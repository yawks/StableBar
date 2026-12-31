import AppKit
import ApplicationServices
import Observation
import Testing
@testable import StableBar

private func visibilityWidget(_ properties: String = "") throws -> WidgetConfiguration {
    try JSONDecoder().decode(WidgetConfiguration.self, from: Data(
        #"{"id":"items","type":"menuBarItems","position":"right"\#(properties)}"#.utf8))
}

@MainActor private func visibilityItem(app: String, identifier: String = "status") -> MenuBarItem {
    MenuBarItem(entry: AppMenuEntry(title: identifier, element: AXUIElementCreateSystemWide(), isEnabled: true,
                                    isChecked: false, hasSubmenu: false,
                                    icon: NSImage(systemSymbolName: "circle.fill", accessibilityDescription: nil)),
                bundleID: app, appName: app, identifier: identifier)
}

@Test func menuBarItemsHideWhenEmptyDefaultsAndDecoding() throws {
    let original = try visibilityWidget()
    #expect(!original.hideWhenEmpty)
    #expect(!original.drawsMenuBarItems)
    #expect(original.showsMenuBarItemsSymbol(among: []))
    #expect(try !visibilityWidget(#","hideWhenEmpty":null"#).hideWhenEmpty)
    #expect(try !visibilityWidget(#","hideWhenEmpty":false"#).hideWhenEmpty)
    let automatic = try visibilityWidget(#","hideWhenEmpty":true"#)
    #expect(automatic.hideWhenEmpty)
    #expect(automatic.drawsMenuBarItems)
    #expect(!automatic.showsMenuBarItemsSymbol(among: []))
    #expect(throws: (any Error).self) { try visibilityWidget(#","hideWhenEmpty":"yes""#) }
}

@Test @MainActor func menuBarItemsHideGridUsesOnlyRowItems() throws {
    let widget = try visibilityWidget(#","hideWhenEmpty":true,"shown":[{"app":"pinned","item":"first"},"symbol"],"hidden":[{"app":"hidden"}]"#)
    let pinned = visibilityItem(app: "pinned", identifier: "first")
    let hidden = visibilityItem(app: "hidden")
    let row = visibilityItem(app: "pinned", identifier: "second")
    #expect(!widget.showsMenuBarItemsSymbol(among: [pinned, hidden]))
    #expect(widget.hasVisibleMenuBarItems(among: [pinned, hidden]))
    #expect(!widget.hasVisibleMenuBarItems(among: [hidden]))
    #expect(widget.showsMenuBarItemsSymbol(among: [pinned, hidden, row]))
    #expect(widget.hasVisibleMenuBarItems(among: [row]))
    #expect(!widget.showsMenuBarItemsSymbol(among: []))
    #expect(!widget.hasVisibleMenuBarItems(among: []))

    let noGrid = try visibilityWidget(#","hideWhenEmpty":true,"hidden":["symbol"]"#)
    #expect(!noGrid.showsMenuBarItemsSymbol(among: [row]))
    #expect(!noGrid.hasVisibleMenuBarItems(among: [row]))
}

@Test @MainActor func menuBarItemsEmptyWidgetLeavesNoGapAndReturnsWithRowItems() throws {
    let fixture = try ThemeGalleryFixture(#"{"widgets":[{"id":"items","type":"menuBarItems","position":"right","hideWhenEmpty":true}]}"#)
    defer { fixture.close() }
    let store = try fixture.store()
    defer { store.stop() }
    let widget = try #require(store.configuration?.widgets.first)
    let display = BarDisplay(id: 1, isBuiltIn: true, isMain: true, notch: nil)

    store.appMenu.showSampleMenuBarItems([])
    #expect(store.barEditing.visibility(of: widget, on: display).isHidden)
    #expect(!store.barEditing.hasContent(widget))
    #expect(store.barEditing.widgets(on: display).isEmpty)

    store.appMenu.showSampleMenuBarItems([visibilityItem(app: "new")])
    #expect(!store.barEditing.visibility(of: widget, on: display).isHidden)
    #expect(store.barEditing.hasContent(widget))
    #expect(store.barEditing.widgets(on: display).map(\.id) == ["items"])

    store.appMenu.showSampleMenuBarItems([])
    #expect(store.barEditing.visibility(of: widget, on: display).isHidden)
}

@Test @MainActor func menuBarItemsHideWhenEmptyCanBeEditedAndShared() throws {
    let fixture = try ThemeGalleryFixture(#"{"widgets":[{"id":"items","type":"menuBarItems","position":"right"}]}"#)
    defer { fixture.close() }
    let store = try fixture.store()
    defer { store.stop() }
    let editor = ConfigurationEditor(store: store)
    editor.set(["hideWhenEmpty": .bool(true)], for: "items")
    #expect(store.configuration?.widgets.first?.hideWhenEmpty == true)
    #expect(editor.error == nil)
    #expect(BarLink.carried(editor.properties(for: "items"))?["hideWhenEmpty"] == .bool(true))
    editor.set(["hideWhenEmpty": .null], for: "items")
    #expect(store.configuration?.widgets.first?.hideWhenEmpty == false)
    #expect(editor.error == nil)
}

@Test @MainActor func menuBarItemsHideWhenEmptyKeepsCustomLayoutsAndEditPlaceholders() throws {
    let fixture = try ThemeGalleryFixture(#"""
    {"widgets":[{"id":"items","type":"menuBarItems","position":"right","hideWhenEmpty":true},
                {"id":"custom","type":"menuBarItems","position":"right","hideWhenEmpty":true,
                 "layout":{"type":"text","text":"Custom"}}]}
    """#)
    defer { fixture.close() }
    let store = try fixture.store()
    defer { store.stop() }
    let display = BarDisplay(id: 1, isBuiltIn: true, isMain: true, notch: nil)
    store.appMenu.showSampleMenuBarItems([])
    #expect(store.barEditing.widgets(on: display).map(\.id) == ["custom"])
    store.barEditing.begin()
    #expect(store.barEditing.widgets(on: display).map(\.id) == ["items", "custom"])
    #expect(store.barEditing.entries(on: display).first?.usesPlaceholder == true)
    store.barEditing.end()
}

@Test @MainActor func menuBarItemsVisibilityDoesNotObserveItemsUnlessAutomaticHidingIsEnabled() async throws {
    let fixture = try ThemeGalleryFixture(#"{"widgets":[{"id":"items","type":"menuBarItems","position":"right"}]}"#)
    defer { fixture.close() }
    let store = try fixture.store()
    defer { store.stop() }
    let widget = try #require(store.configuration?.widgets.first)
    let display = BarDisplay(id: 1, isBuiltIn: true, isMain: true, notch: nil)
    await confirmation("A default widget's visibility ignores menu bar item updates", expectedCount: 0) { changed in
        withObservationTracking {
            _ = store.barEditing.visibility(of: widget, on: display)
        } onChange: { changed() }
        store.appMenu.showSampleMenuBarItems([visibilityItem(app: "new")])
    }

    let automatic = try visibilityWidget(#","hideWhenEmpty":true"#)
    await confirmation("Automatic visibility follows items without hovering the widget") { changed in
        withObservationTracking {
            _ = store.barEditing.visibility(of: automatic, on: display)
        } onChange: { changed() }
        store.appMenu.showSampleMenuBarItems([])
    }
}

@Test func menuBarItemsHideWhenEmptyLoadsFromIncludedTemplatesAndTokens() throws {
    let fixture = try ThemeGalleryFixture(#"""
    {"includes":["items.json"],"tokens":{"autoHideItems":true}}
    """#)
    defer { fixture.close() }
    try fixture.write(#"""
    {"templates":{"items":{"type":"menuBarItems","position":"right","hideWhenEmpty":"@token.autoHideItems"}},
     "widgets":[{"id":"items","template":"items"}]}
    """#, to: fixture.directory.appending(path: "items.json"))
    var loader = ConfigurationLoader()
    let configuration = try loader.load(fixture.url)
    #expect(configuration.widgets.first?.hideWhenEmpty == true)
}
