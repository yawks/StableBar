extension WidgetConfiguration {
    func showsMenuBarItemsSymbol(among items: [MenuBarItem]) -> Bool {
        guard shownMenuBarItems.contains(.symbol) else { return false }
        guard hideWhenEmpty, case let .menuBarItems(_, _, _, _, hidden, _) = content else { return true }
        let excluded = shownMenuBarItems.references + hidden.references
        return items.contains { item in !excluded.contains { $0.matches(item) } }
    }

    func hasVisibleMenuBarItems(among items: [MenuBarItem]) -> Bool {
        showsMenuBarItemsSymbol(among: items)
            || shownMenuBarItems.references.contains { reference in items.contains(where: reference.matches) }
    }
}
