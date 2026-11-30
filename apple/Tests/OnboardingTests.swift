import Foundation
import Testing

struct OnboardingTests {
    @Test(arguments: [
        ("Airkeep.Example.com", "", "https://airkeep.example.com"),
        ("airkeep.local", "00443", "https://airkeep.local"),
        ("192.168.1.8", "8443", "https://192.168.1.8:8443"),
        ("fd00::1", "8443", "https://[fd00::1]:8443"),
        ("[fd00::1]", "", "https://[fd00::1]"),
    ])
    func validatesSelfHostedOrigin(host: String, port: String, expected: String) throws {
        var draft = ConnectionDraft(endpoint: "")
        draft.hosted = false
        draft.host = host
        draft.port = port
        #expect(try draft.endpoint == expected)
        let resumed = ConnectionDraft(endpoint: expected)
        #expect(try resumed.endpoint == expected)
    }

    @Test(arguments: [
        ("https://airkeep.example.com", ""), ("airkeep.local/path", ""), ("user@airkeep.local", ""),
        ("192.168.0.400", ""), ("airkeep.local", "65536"), ("airkeep.local", "0"), ("airkeep.local", "-1"),
    ])
    func rejectsInvalidServerAddresses(host: String, port: String) {
        var draft = ConnectionDraft(endpoint: "")
        draft.hosted = false
        draft.host = host
        draft.port = port
        #expect(throws: ConnectionDraft.AddressError.self) { try draft.endpoint }
    }

    @Test func hostedDoesNotUseCustomServerFields() throws {
        var draft = ConnectionDraft(endpoint: SharedConfiguration.hostedEndpoint)
        draft.host = "unused.example.com"
        draft.port = "8443"
        #expect(try draft.endpoint == SharedConfiguration.hostedEndpoint)
    }

    @Test(arguments: ["https://dashboard.airkeep.io", "https://airkeep.local:8443"])
    func signOutForgetsSavedModeAndAddressAfterRelaunch(endpoint: String) throws {
        let suite = "AirkeepOnboardingTests.\(UUID().uuidString)"
        let defaults = try #require(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(true, forKey: "unrelatedSetting")

        let draft = ConnectionDraft(endpoint: endpoint)
        draft.save(to: defaults)
        defaults.set(true, forKey: "onboardingCompleted")
        #expect(ConnectionDraft.saved(from: defaults) == draft)

        ConnectionDraft.resetOnboarding(in: defaults)

        let relaunchedDefaults = try #require(UserDefaults(suiteName: suite))
        let persisted = try #require(relaunchedDefaults.persistentDomain(forName: suite))
        #expect(Set(persisted.keys) == ["unrelatedSetting"])
    }

    @Test(arguments: [1, 6, 24])
    func sampleHistoryCoversSelectedRange(hours: Int) {
        let end: Double = 100_000
        let history = PreviewData.history(hours: hours, endingAt: end)
        #expect(history.first?.observedAt == end - Double(hours * 3600))
        #expect(history.last?.observedAt == end)
    }
}
