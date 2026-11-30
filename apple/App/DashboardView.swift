import SwiftUI

struct AirkeepWindow: View {
    var model: MonitorModel

    var body: some View {
        Group {
            if model.hasConnection || model.demo {
                DashboardView(model: model)
            } else {
                ConnectionView(model: model, onboarding: true)
            }
        }
        .preferredColorScheme(.dark)
        #if os(macOS)
        .frame(minWidth: 390, idealWidth: 430, minHeight: 560)
        #endif
    }
}

struct DashboardView: View {
    @Bindable var model: MonitorModel
    @Environment(\.scenePhase) private var scenePhase
    #if os(macOS)
    @Environment(\.openSettings) private var openSettings
    #endif
    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 24) {
                HStack {
                    AirkeepWordmark()
                    Spacer()
                    if !model.demo {
                        Button { Task { await model.refresh(forceHistory: true) } } label: { Image(systemName: "arrow.clockwise") }
                            .buttonStyle(AirkeepActionStyle(iconOnly: true))
                            .disabled(model.refreshing).accessibilityLabel("Refresh readings")
                        AirkeepActionButton(kind: .settings) {
                            #if os(macOS)
                            openSettings()
                            NSApplication.shared.activate()
                            #else
                            model.settingsSection = nil
                            model.showSettings = true
                            #endif
                        }
                    }
                }
                HStack(spacing: 8) {
                    Text("P2S / \(model.reading?.amsName ?? "AMS")").font(.subheadline.weight(.medium))
                    Circle().fill(statusColor).frame(width: 7, height: 7).accessibilityHidden(true)
                    Text(model.demo ? "Sample data" : status)
                        .font(.caption).foregroundStyle(AirkeepTheme.secondary)
                }
                if !model.demo { setupStatus }
                if let units = model.snapshot?.readings, units.count > 1 {
                    Picker("AMS", selection: $model.selectedAMS) {
                        ForEach(units, id: \.amsID) { unit in Text(unit.amsName).tag(unit.amsID) }
                    }.onChange(of: model.selectedAMS) { Task { await model.refresh(forceHistory: true) } }
                }
                Divider().overlay(.white.opacity(0.1))
                VStack(alignment: .leading, spacing: 0) {
                    Text("RELATIVE HUMIDITY").font(.caption.weight(.medium)).tracking(1.7).foregroundStyle(AirkeepTheme.secondary)
                    HumidityValue(reading: model.reading, size: 132, stale: model.isStale && !model.demo)
                }
                HStack {
                    Text("Last \(model.hours == 1 ? "hour" : "\(model.hours) hours")").font(.caption).foregroundStyle(AirkeepTheme.secondary)
                    Spacer()
                    Group {
                        #if os(iOS)
                        AirkeepHistoryRangeControl(selection: $model.hours).frame(height: 32)
                        #else
                        Picker("History range", selection: $model.hours) {
                            Text("1h").tag(1); Text("6h").tag(6); Text("24h").tag(24)
                        }.pickerStyle(.segmented).labelsHidden()
                        #endif
                    }.frame(maxWidth: 150)
                        .onChange(of: model.hours) { Task { await model.refresh(forceHistory: true) } }
                }
                HumidityChart(readings: model.history).frame(height: 215)
                Divider().overlay(.white.opacity(0.1))
                HStack(spacing: 16) {
                    Image(systemName: "thermometer.medium").font(.title2).foregroundStyle(AirkeepTheme.secondary)
                    if let temperature = model.reading?.temperature {
                        Text("\(temperature.formatted(.number.precision(.fractionLength(1)))) °C")
                            .font(.title2.monospacedDigit())
                    } else { Text("— °C").font(.title2) }
                    Spacer()
                    Text("Temperature").font(.caption).foregroundStyle(AirkeepTheme.secondary)
                }
                #if os(iOS)
                if !model.demo, let activity = LiveMonitor.shared.currentActivity {
                    Button {
                        model.settingsSection = .liveActivities
                        model.showSettings = true
                    } label: {
                        HStack {
                            VStack(alignment: .leading, spacing: 6) {
                                Label("Live Activity · \(activity.attributes.amsName)", systemImage: "waveform.path")
                                Text("Ends \(activity.attributes.endsAt, format: .dateTime.hour().minute())")
                                    .font(.caption).foregroundStyle(AirkeepTheme.secondary)
                            }
                            Spacer()
                            Image(systemName: "chevron.right").font(.caption).foregroundStyle(.secondary)
                        }.padding(16).background(AirkeepTheme.ivory.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
                    }
                    .buttonStyle(.plain)
                    .accessibilityHint("Open Live Activity settings")
                }
                #endif
                if !model.demo, let error = model.error {
                    Text(error).font(.caption).foregroundStyle(AirkeepTheme.amber).textSelection(.enabled)
                }
                TimelineView(.periodic(from: .now, by: 15)) { context in
                    if !model.demo, let reading = model.reading {
                        HStack(spacing: 4) {
                            Text("Updated")
                            Text(reading.date, style: .relative)
                            Text("ago\(reading.isStale(after: model.snapshot?.staleAfter ?? 90, now: context.date) ? " · stale" : "")")
                        }
                    }
                }.font(.caption).foregroundStyle(AirkeepTheme.secondary).frame(maxWidth: .infinity)
            }.padding(24)
        }
        .background(AirkeepTheme.background).foregroundStyle(AirkeepTheme.ivory)
        .tint(AirkeepTheme.amber).preferredColorScheme(.dark)
        .task {
            model.start()
            if !model.demo, model.hasConnection {
                await NotificationManager.shared.refresh()
                await model.alertRules.refresh()
            }
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active, !model.demo, model.hasConnection {
                Task {
                    await model.refresh(forceHistory: true)
                    if model.hasConnection {
                        await NotificationManager.shared.refresh()
                        await model.alertRules.refresh()
                    }
                }
            }
        }
        .sheet(isPresented: $model.showSettings) { SettingsView(model: model) }
    }

    private var status: String {
        if model.relayCheckedAt == nil { return "Checking connection…" }
        if !model.relayReachable { return "Server unavailable" }
        if let status = model.hostedRelayStatus {
            switch status {
            case .unpaired: return "Printer setup needed"
            case .offline: return "Airkeep agent offline"
            case .printerDisconnected: return "Printer disconnected"
            case .waitingForAMS: return "Waiting for the AMS"
            case .stale: return "Waiting for fresh data"
            case .connected: break
            }
        }
        if model.snapshot?.printerConnected == false { return "Printer disconnected" }
        return model.isStale ? "Waiting for readings" : "Connected"
    }

    private var statusColor: Color {
        if model.demo { return AirkeepTheme.amber }
        let connected = model.relayReachable && model.snapshot?.printerConnected == true
        return connected && !model.isStale ? .green : .gray
    }

    private static let hostedSetup = URL(string: SharedConfiguration.hostedEndpoint + "/setup")!
    private static let dockerGuide = URL(string: "https://github.com/danohn/airkeep/blob/main/docs/docker-deployment.md")!

    @ViewBuilder private var setupStatus: some View {
        if model.relayReachable {
            if model.hostedRelayStatus == .unpaired {
                VStack(alignment: .leading, spacing: 8) {
                    Text("Connect your printer").font(.headline)
                    Text("Run the Airkeep agent on a computer on your printer’s network. Enter your printer details there, then approve pairing with this Airkeep account.")
                        .foregroundStyle(AirkeepTheme.secondary)
                    HStack {
                        Link("Open setup guide", destination: Self.hostedSetup).buttonStyle(.glassProminent)
                        #if os(iOS)
                        ShareLink(item: Self.hostedSetup) { Label("Share setup link", systemImage: "square.and.arrow.up") }
                        #endif
                    }
                }.padding(16).background(AirkeepTheme.ivory.opacity(0.06), in: RoundedRectangle(cornerRadius: 14))
            } else if model.isHosted {
                switch model.hostedRelayStatus {
                case .offline:
                    Text("Check that the computer running your Airkeep agent is on and connected to the internet.")
                    Link("Open printer setup", destination: Self.hostedSetup)
                case .printerDisconnected:
                    Text("The agent is online. Check the printer’s power, address, and LAN access code.")
                    Link("Open printer setup", destination: Self.hostedSetup)
                case .waitingForAMS, .stale:
                    Text("The printer is connected. Readings will appear here when the AMS sends a fresh measurement.")
                default: EmptyView()
                }
            } else if model.reading == nil || model.snapshot?.printerConnected == false {
                Text("Check your printer connection in your Airkeep server dashboard. Readings will appear here when the AMS sends data.")
                HStack {
                    if let url = URL(string: SharedConfiguration.endpoint) {
                        Link("Open server dashboard", destination: url)
                    }
                    Link("Docker setup guide", destination: Self.dockerGuide)
                }
            }
        } else if model.relayCheckedAt != nil {
            Button("Retry connection") { Task { await model.refresh(forceHistory: true) } }
                .buttonStyle(.glass)
        }
    }
}
