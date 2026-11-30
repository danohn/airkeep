import Foundation
import Observation
import WidgetKit

@MainActor @Observable final class MonitorModel {
    enum SettingsSection: String, CaseIterable, Identifiable {
        case alerts, notifications, liveActivities, relay
        var id: String { rawValue }
        var title: String {
            switch self {
            case .alerts: "Humidity alerts"
            case .notifications: "Notifications"
            case .liveActivities: "Live Activities"
            case .relay: "Relay"
            }
        }
        var symbol: String {
            switch self {
            case .alerts: "bell"
            case .notifications: "app.badge"
            case .liveActivities: "waveform.path"
            case .relay: "network"
            }
        }
    }

    var reading: Reading?
    var history: [Reading] = []
    var snapshot: Snapshot?
    var error: String?
    var refreshing = false
    var hours = 1
    var selectedAMS = SharedConfiguration.amsID
    var showSettings = false
    var settingsSection: SettingsSection?
    var settingsVisible = false
    var relayReachable = false
    var relayCheckedAt: Date?
    private(set) var hasConnection = !TokenStore.read().isEmpty
    private(set) var onboardingCompleted = UserDefaults.standard.bool(forKey: "onboardingCompleted")
    private(set) var connecting = false
    private(set) var reconnectMessage: String?
    private(set) var hostedRelayStatus: HostedRelayStatus?
    let alertRules = AlertRulesModel()
    #if DEBUG
    private(set) var demo = ProcessInfo.processInfo.arguments.contains("--demo")
    #else
    let demo = false
    #endif
    private var task: Task<Void, Never>?
    private var generation = UUID()
    private var lastHistory = Date.distantPast
    private var lastWidget = Date.distantPast
    var isStale: Bool { reading?.isStale(after: snapshot?.staleAfter ?? 90) ?? true }
    var isHosted: Bool { SharedConfiguration.endpoint == SharedConfiguration.hostedEndpoint }

    init() {
        if hasConnection { completeOnboarding() }
        if demo {
            reading = PreviewData.reading
            history = PreviewData.history
        } else if hasConnection {
            reading = SharedConfiguration.cached
        }
    }

    private func completeOnboarding() {
        onboardingCompleted = true
        UserDefaults.standard.set(true, forKey: "onboardingCompleted")
    }

    func connect(_ draft: ConnectionDraft) async throws {
        guard !connecting else { return }
        let endpoint = try draft.endpoint
        connecting = true
        defer { connecting = false }
        let previous = RelayClient()
        if !draft.hosted { try await RelaySignIn.checkServer(endpoint) }
        let installation = UUID().uuidString
        let tokens = try await RelaySignIn().signIn(endpoint: endpoint, installation: installation)
        let marker = RelayOAuth.marker(tokens.grant_id)
        let candidate = RelayClient(endpoint: endpoint, token: tokens.access_token)
        let verified: Snapshot
        do {
            verified = try await candidate.snapshot()
            guard previous.isCurrent else { throw RelayClient.RelayError.connectionChanged }
            try RelayOAuth.save(tokens, endpoint: endpoint, clientID: RelaySignIn.clientID)
            try TokenStore.save(marker)
        } catch {
            try? TokenStore.delete(account: marker)
            _ = try? await candidate.request("auth/revoke", method: "POST")
            throw error
        }
        SharedConfiguration.clearAccountData(endpoint: previous.endpoint, token: previous.token)
        SharedConfiguration.deviceID = installation
        SharedConfiguration.endpoint = endpoint
        draft.save()
        completeOnboarding()
        reconnectMessage = nil
        #if DEBUG
        demo = false
        #endif
        connectionChanged()
        applySnapshot(verified, client: RelayClient())
        #if os(iOS)
        WatchCompanion.shared.clearConnection()
        if !previous.token.isEmpty { await LiveMonitor.shared.stopAll(relay: previous) }
        #endif
        if previous.token.hasPrefix("oauth:"), previous.token != marker {
            _ = try? await previous.request("auth/revoke", method: "POST")
            try? TokenStore.delete(account: previous.token)
        }
        await refresh(forceHistory: true)
        if hasConnection {
            await alertRules.refresh()
            await NotificationManager.shared.refresh()
        }
    }

    func signOut() async {
        guard !connecting else { return }
        let previous = RelayClient()
        do {
            try clearConnection(previous)
            #if os(iOS)
            await LiveMonitor.shared.stopAll(relay: previous)
            #endif
            _ = try? await previous.request("auth/revoke", method: "POST")
            if previous.token.hasPrefix("oauth:") { try? TokenStore.delete(account: previous.token) }
            await NotificationManager.shared.refresh()
        } catch {
            self.error = RelaySignIn.recoveryMessage(for: error)
        }
    }

    private func clearConnection(_ previous: RelayClient) throws {
        try TokenStore.delete(account: "bearer-token")
        SharedConfiguration.clearAccountData(endpoint: previous.endpoint, token: previous.token)
        ConnectionDraft(endpoint: previous.endpoint).save()
        #if os(iOS)
        WatchCompanion.shared.clearConnection()
        #endif
        connectionChanged()
    }
    func start() {
        guard task == nil else { return }
        task = Task { [weak self] in
            while !Task.isCancelled {
                guard let self else { return }
                await self.refresh()
                try? await Task.sleep(for: .seconds(5))
            }
        }
    }
    func refresh(forceHistory: Bool = false) async {
        if demo {
            if let reading { history = PreviewData.history(hours: hours, endingAt: reading.observedAt) }
            return
        }
        guard hasConnection, !refreshing else { return }
        let id = generation
        let range = hours
        refreshing = true
        defer { if generation == id { refreshing = false } }
        var snapshotReceived = false
        let client = RelayClient()
        do {
            let data = try await client.snapshot()
            guard generation == id && client.isCurrent else { return }
            snapshotReceived = true
            let previousAMS = selectedAMS
            applySnapshot(data, client: client)
            let ams = selectedAMS
            if isHosted {
                do {
                    let status = try await client.hostedRelayStatus()
                    guard generation == id && client.isCurrent else { return }
                    hostedRelayStatus = status
                } catch RelayClient.RelayError.http(401) {
                    throw RelayClient.RelayError.http(401)
                } catch {
                    guard generation == id && client.isCurrent else { return }
                    hostedRelayStatus = nil
                }
            }
            if forceHistory || previousAMS != ams || Date.now.timeIntervalSince(lastHistory) > 30 {
                let loaded = try await client.history(amsID: ams, hours: range)
                guard generation == id && client.isCurrent else { return }
                guard ams == selectedAMS && range == hours else { return }
                history = loaded
                lastHistory = .now
            }
            error = nil
            if Date.now.timeIntervalSince(lastWidget) > 60 {
                WidgetCenter.shared.reloadAllTimelines()
                lastWidget = .now
            }
            #if os(iOS)
            WatchCompanion.shared.share(data)
            await LiveMonitor.shared.update(data.readings, staleAfter: data.staleAfter)
            #endif
        } catch {
            guard generation == id && client.isCurrent else { return }
            if (error as? RelayClient.RelayError) == .http(401) {
                do {
                    try clearConnection(client)
                    if client.token.hasPrefix("oauth:") { try? TokenStore.delete(account: client.token) }
                    reconnectMessage = "Your connection has expired or was revoked. Sign in again to reconnect."
                    #if os(iOS)
                    await LiveMonitor.shared.stopAll(relay: client)
                    #endif
                    return
                } catch {
                    self.error = error.localizedDescription
                    return
                }
            }
            if !snapshotReceived { relayReachable = false; relayCheckedAt = .now }
            self.error = RelaySignIn.recoveryMessage(for: error)
        }
    }

    private func applySnapshot(_ data: Snapshot, client: RelayClient) {
        relayReachable = true
        relayCheckedAt = .now
        snapshot = data
        if let current = data.readings.first(where: { $0.amsID == selectedAMS }) ?? data.readings.first {
            if reading?.amsID != current.amsID { history = []; lastHistory = .distantPast }
            reading = current
            selectedAMS = current.amsID
            SharedConfiguration.cacheReading(current, endpoint: client.endpoint, token: client.token)
            SharedConfiguration.amsID = selectedAMS
        }
    }

    func connectionChanged() {
        generation = UUID()
        refreshing = false
        hasConnection = !TokenStore.read().isEmpty
        if hasConnection { completeOnboarding() }
        selectedAMS = SharedConfiguration.amsID
        alertRules.connectionChanged()
        NotificationManager.shared.connectionChanged()
        WidgetCenter.shared.reloadAllTimelines()
        snapshot = nil; reading = nil; history = []; error = nil
        relayReachable = false; relayCheckedAt = nil
        hostedRelayStatus = nil
        lastHistory = .distantPast; lastWidget = .distantPast
    }
}
