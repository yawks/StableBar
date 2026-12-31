import Foundation
import Testing
@testable import StableBar

@Test func medgeYawksCopiesMeltEdgeWithSeparatePopups() throws {
    let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
    let themes = root.appending(path: "Resources/themes")
    let decoder = JSONDecoder()
    let original = try decoder.decode([String: ConfigurationValue].self, from: Data(contentsOf: themes.appending(path: "melt-edge/config.json")))
    var copy = try decoder.decode([String: ConfigurationValue].self, from: Data(contentsOf: themes.appending(path: "medge-yawks/config.json")))
    var bar = try #require(try copy["bar"]?.decoded([String: ConfigurationValue].self))
    #expect(bar["flow"] == .bool(false))
    bar["flow"] = .bool(true)
    copy["bar"] = .object(bar)
    #expect(copy == original)
    #expect(includedThemeIDs.contains("medge-yawks"))
    var loader = ConfigurationLoader()
    loader.themesDirectory = themes
    let data = Data(#"{"theme":{"id":"medge-yawks"},"widgets":[]}"#.utf8)
    let configuration = try loader.load(root.appending(path: "test-config.json"), data: data)
    #expect(!configuration.bar.flows)
    #expect(configuration.bar.glass.enabled)
}
