import Foundation
import Testing
@testable import RelayMockups

@MainActor
struct RealAppTests {
    @Test func plistVariantWins() {
        for variant in [Variant.a, .b, .c, .d] {
            #expect(Variant.resolve(info: ["LifeVariant": variant.rawValue],
                                    bundleID: "com.milan.life.protoB", args: ["--variant", "a"]) == variant)
        }
    }

    @Test func legacySuffixFallback() {
        for (bundleID, expected) in [("com.milan.life.protoA", Variant.a),
                                     ("com.milan.life.protoB", .b),
                                     ("com.milan.life.thread", .c),
                                     ("com.milan.life.canvas", .d),
                                     ("com.example.life", .a)] {
            #expect(Variant.resolve(info: [:], bundleID: bundleID, args: []) == expected)
            #expect(Variant.resolve(info: ["LifeVariant": "invalid"], bundleID: bundleID, args: []) == expected)
        }
    }

    @Test func launchVariantIsDebugOnly() {
        let resolved = Variant.resolve(info: [:], bundleID: "com.milan.life.thread", args: ["--variant", "b"])
        #if DEBUG
        #expect(resolved == .b)
        #else
        #expect(resolved == .c)
        #expect(LaunchArgs.value("--variant") == nil)
        #expect(!LaunchArgs.has("--reset"))
        #endif
        #expect(Variant.resolve(info: [:], bundleID: "com.milan.life.thread", args: ["--variant"]) == .c)
        #expect(Variant.resolve(info: [:], bundleID: "com.milan.life.thread", args: ["--variant", "invalid"]) == .c)
    }

    @Test func configuredServerURL() {
        let url = "https://example.com/life"
        #expect(LiveStore.serverURL(info: ["LifeServerURL": url]).absoluteString == url)
    }

    @Test func defaultServerURL() {
        let expected = "https://example.invalid"
        #expect(LiveStore.serverURL(info: [:]).absoluteString == expected)
        #expect(LiveStore.serverURL(info: ["LifeServerURL": ""]).absoluteString == expected)
    }
}
