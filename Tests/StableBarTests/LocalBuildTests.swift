import Foundation
import Testing
@testable import StableBar

private let localBuildRoot = URL(filePath: #filePath)
    .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

@Test(arguments: ["", "Another Local Certificate"])
func localBuildWrapperKeepsTheStandardIdentityAndPersistentSigner(identity: String) async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    let scripts = directory.appending(path: "scripts")
    try FileManager.default.createDirectory(at: scripts, withIntermediateDirectories: true)
    defer { try? FileManager.default.removeItem(at: directory) }
    let wrapper = scripts.appending(path: "build-local.sh")
    try FileManager.default.copyItem(at: localBuildRoot.appending(path: "scripts/build-local.sh"), to: wrapper)
    let build = scripts.appending(path: "build.sh")
    try Data(#"""
    #!/bin/zsh
    print -rl -- "$STABLEBAR_LOCAL_BUILD" "$STABLEBAR_DEV_BUILD" "$STABLEBAR_RELEASE_BUILD" "$SIGNING_IDENTITY" "$1"
    """#.utf8).write(to: build)
    try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: build.path)
    let destination = directory.appending(path: "App builds/StableBar.app").path
    let result = try await runCommand("/bin/zsh", arguments: [wrapper.path, destination], timeout: 60, environment: [
        "SIGNING_IDENTITY": identity, "STABLEBAR_DEV_BUILD": "1", "STABLEBAR_RELEASE_BUILD": "1"
    ])
    #expect(String(decoding: result, as: UTF8.self).split(separator: "\n").map(String.init) == [
        "1", "0", "0", identity.isEmpty ? "StableBar Local Development" : identity, destination
    ])
}

@Test(arguments: [("", "0"), ("-", "0"), ("StableBar Local Development", "1")])
func localBuildRejectsAdHocSigningAndReleaseMode(identity: String, release: String) async throws {
    await #expect(throws: CommandFailure.self) {
        try await runCommand("/bin/zsh", arguments: [localBuildRoot.appending(path: "scripts/build.sh").path],
                             timeout: 60, environment: [
                                 "STABLEBAR_LOCAL_BUILD": "1", "STABLEBAR_DEV_BUILD": "0",
                                 "STABLEBAR_RELEASE_BUILD": release, "SIGNING_IDENTITY": identity
                             ])
    }
}
