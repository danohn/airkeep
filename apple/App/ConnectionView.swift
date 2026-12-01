import SwiftUI

struct ConnectionView: View {
    var model: MonitorModel
    var onboarding = false
    @Environment(\.dismiss) private var dismiss
    @State private var draft: ConnectionDraft
    @State private var choosing: Bool
    @State private var error: String?

    init(model: MonitorModel, onboarding: Bool = false) {
        self.model = model
        self.onboarding = onboarding
        _draft = State(initialValue: onboarding ? .saved() : ConnectionDraft(endpoint: SharedConfiguration.endpoint))
        _choosing = State(initialValue: onboarding)
    }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 22) {
                HStack {
                    AirkeepWordmark()
                    Spacer()
                    if !onboarding { Button("Cancel") { dismiss() }.disabled(model.connecting) }
                }
                if choosing {
                    Text("How do you want to connect?").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("See humidity and temperature inside your Bambu Lab P2S’s AMS, and get alerts when humidity stays high.")
                        .foregroundStyle(AirkeepTheme.secondary)
                    if let message = model.reconnectMessage {
                        Text(message).foregroundStyle(AirkeepTheme.amber)
                    }
                    choice("Use Airkeep Hosted", detail: "Sign in or create an account", symbol: "cloud", hosted: true)
                    choice("Connect to my own server", detail: "Use the Airkeep server you run yourself.", symbol: "server.rack", hosted: false)
                } else {
                    Button("Connection options", systemImage: "chevron.backward") {
                        choosing = true
                        error = nil
                    }.buttonStyle(.plain)
                    Text(draft.hosted ? "Use Airkeep Hosted" : "Connect to my own server")
                        .font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    if draft.hosted {
                        Text("Sign in with your Airkeep account. To connect a new printer, you’ll need a computer running the Airkeep agent on your printer’s network.")
                        Text("New to Airkeep? Choose Create an account in the sign-in window. Enter the code we email you, then choose a password.")
                            .foregroundStyle(AirkeepTheme.secondary)
                    } else {
                        Text("Enter the address of your Airkeep server. This device needs to be able to reach it and trust its HTTPS certificate.")
                        VStack(alignment: .leading, spacing: 8) {
                            Text("Hostname or IP address").font(.subheadline.weight(.medium)).accessibilityHidden(true)
                            HStack {
                                Text("https://").foregroundStyle(AirkeepTheme.secondary).accessibilityHidden(true)
                                TextField("Hostname or IP address", text: $draft.host, prompt: Text("airkeep.example.com"))
                                    .textContentType(.URL).autocorrectionDisabled().textFieldStyle(.roundedBorder)
                                    #if os(iOS)
                                    .keyboardType(.URL).textInputAutocapitalization(.never)
                                    #endif
                            }
                            Text("Port (optional)").font(.subheadline.weight(.medium)).accessibilityHidden(true)
                            TextField("Port (optional)", text: $draft.port, prompt: Text("443"))
                                .textFieldStyle(.roundedBorder).frame(maxWidth: 120)
                                #if os(iOS)
                                .keyboardType(.numberPad)
                                #endif
                            if let endpoint = try? draft.endpoint {
                                Text(endpoint).font(.footnote.monospaced()).foregroundStyle(AirkeepTheme.secondary)
                                    .textSelection(.enabled)
                            }
                        }
                    }
                    if let message = error ?? (onboarding ? model.reconnectMessage : nil) {
                        Text(message).foregroundStyle(AirkeepTheme.amber).textSelection(.enabled)
                            .accessibilityAddTraits(.updatesFrequently)
                    }
                    #if os(iOS)
                    if !onboarding, LiveMonitor.shared.currentActivity != nil {
                        Text("Changing connections ends your current Live Activity.").font(.footnote)
                    }
                    #endif
                    Button(model.connecting ? "Connecting…" : "Sign in") { Task { await connect() } }
                        .buttonStyle(.glassProminent).keyboardShortcut(.defaultAction)
                }
            }
            .frame(maxWidth: 490, alignment: .leading)
            .padding(28)
            .frame(maxWidth: .infinity)
            .disabled(model.connecting)
        }
        .background(AirkeepTheme.background)
        .foregroundStyle(AirkeepTheme.ivory)
        .preferredColorScheme(.dark)
        .tint(AirkeepTheme.amber)
        .interactiveDismissDisabled(model.connecting)
        .onChange(of: draft) {
            if onboarding, !choosing { draft.save() }
            error = nil
        }
        #if os(macOS)
        .frame(minWidth: onboarding ? 390 : 520, minHeight: onboarding ? 460 : 510)
        #endif
    }

    private func choice(_ title: String, detail: String, symbol: String, hosted: Bool) -> some View {
        Button {
            draft.hosted = hosted
            if onboarding { draft.save() }
            choosing = false
        } label: {
            HStack(spacing: 14) {
                Image(systemName: symbol).foregroundStyle(AirkeepTheme.amber).frame(width: 26).accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 5) {
                    Text(title).font(.headline).foregroundStyle(AirkeepTheme.ivory)
                    Text(detail).font(.subheadline).foregroundStyle(AirkeepTheme.secondary)
                }
                Spacer(minLength: 6)
                Image(systemName: "chevron.right").foregroundStyle(AirkeepTheme.secondary).accessibilityHidden(true)
            }
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(AirkeepTheme.ivory.opacity(0.07), in: RoundedRectangle(cornerRadius: 14))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    private func connect() async {
        error = nil
        do {
            try await model.connect(draft)
            if !onboarding { dismiss() }
        } catch {
            self.error = RelaySignIn.recoveryMessage(for: error)
        }
    }
}
