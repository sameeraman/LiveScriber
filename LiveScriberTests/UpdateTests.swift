import Foundation
import Testing
@testable import livescriber

@MainActor struct UpdateTests {
    @Test(arguments: [("1.10.0", "1.9.9", true), ("2.0.0", "1.99.9", true),
                      ("1.2.1", "1.2", true), ("1.2.0", "1.2", false),
                      ("1.2.0", "1.3.0", false), ("1.3.0", "1.3.0", false)])
    func numericVersions(next: String, installed: String, expected: Bool) {
        #expect(UpdateChecker.newer(next, than: installed) == expected)
    }

    @Test(arguments: ["v1.5.0-beta", "v1.5.", "1.5.0", "v2..0", "v2.1.0/path", "v1.5.0+build"])
    func rejectsInvalidTags(tag: String) {
        let release = UpdateChecker.Release(tag_name: tag, draft: false, prerelease: false,
                                            assets: [.init(name: "LiveScriber.zip")])
        #expect(release.version == nil)
    }

    @Test(arguments: [(true, false, "LiveScriber.zip"), (false, true, "LiveScriber.zip"), (false, false, "sources.zip")])
    func rejectsUnavailableBuilds(draft: Bool, prerelease: Bool, asset: String) {
        let release = UpdateChecker.Release(tag_name: "v2.0.0", draft: draft, prerelease: prerelease,
                                            assets: [.init(name: asset)])
        #expect(release.version == nil)
    }

    @Test func manualCheckAndCachedResult() async throws {
        let suite = UUID().uuidString
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let sample = #"{"tag_name":"v1.4.0","draft":false,"prerelease":false,"assets":[{"name":"LiveScriber.zip"}]}"#
        let checker = UpdateChecker(installed: "1.3.0", defaults: defaults) {
            try JSONDecoder().decode(UpdateChecker.Release.self, from: Data(sample.utf8))
        }
        checker.automatic = false
        await checker.check()
        #expect(checker.status == .available)
        #expect(checker.availableVersion == "1.4.0")
        let offline = UpdateChecker(installed: "1.3.0", defaults: defaults) { throw URLError(.notConnectedToInternet) }
        #expect(!offline.automatic)
        await offline.check()
        #expect(offline.status == .failed)
        #expect(offline.availableVersion == "1.4.0")
        let updated = UpdateChecker(installed: "1.4.0", defaults: defaults)
        #expect(updated.availableVersion == nil)
    }
}
