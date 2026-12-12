import SwiftUI

struct ServerSettingsView: View {
    let state: FunraidState
    @State private var editingConnection = false

    var body: some View {
        List {
            ForEach(ServerSettingsGroup.allCases, id: \.self) { group in
                if let load = state.serverSettings[group] {
                    settingsSection(group, load: load)
                }
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Server Settings")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await state.refreshServerSettings() }
        .refreshable { await state.refreshServerSettings() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await state.refreshServerSettings() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Server Settings")
                }
                .disabled(state.serverSettings.values.contains(where: \.isLoading))
            }
        }
        .sheet(isPresented: $editingConnection) {
            NavigationStack {
                ConnectionView(state: state, editing: true) { editingConnection = false }
                    .navigationTitle("Connection")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private func settingsSection(_ group: ServerSettingsGroup, load: FeatureLoad<ServerSettingsReading>) -> some View {
        Section(group.title) {
            if let error = load.error {
                errorRows(error, group: group, load: load)
            }
            if let reading = load.reading {
                if reading.isPartial {
                    Label("Some details are unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                }
                contentRows(reading.content)
                if reading.requiresPermission, load.error == nil {
                    Label(ServerSettingsReadError.permissionRequired(group).localizedDescription,
                          systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                    permissionInstructions(group)
                    Button("Connection Settings") { editingConnection = true }
                }
            } else if load.error == nil {
                ProgressView("Loading")
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    @ViewBuilder
    private func contentRows(_ content: ServerSettingsReading.Content) -> some View {
        switch content {
        case .identity(let identity):
            LabeledValueRow("Name", value: identity.name ?? "Unavailable")
            LabeledValueRow("Description", value: identity.description.map { $0.isEmpty ? "None" : $0 } ?? "Unavailable")
            LabeledValueRow("Model", value: identity.model ?? "Unavailable")
        case .license(let details):
            if let details {
                LabeledValueRow("Plan", value: details.plan ?? "Unavailable")
                LabeledValueRow("Registration state", value: details.state ?? "Unavailable")
                LabeledValueRow("License expiration", value: details.expiration.map(ServerLicense.formattedDate) ?? "Unavailable")
                LabeledValueRow("Update coverage ends", value: details.updateExpiration.map(ServerLicense.formattedDate) ?? "Unavailable")
            } else {
                Text("No registration details reported")
            }
        case .time(let zone, let sync):
            LabeledValueRow("Time zone", value: zone ?? "Unavailable")
            LabeledValueRow("Time synchronization", value: sync.map { $0 ? "Enabled" : "Disabled" } ?? "Unavailable")
            Text("Unraid may supply defaults for time settings.")
                .font(.footnote)
        case .roles(let roles):
            if roles.isEmpty {
                Text("No API roles reported")
            }
            ForEach(roles, id: \.self) { role in
                Text(role)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Text("API keys can have additional permissions besides their roles.")
                .font(.footnote)
        }
    }

    @ViewBuilder
    private func errorRows(
        _ error: any Error, group: ServerSettingsGroup, load: FeatureLoad<ServerSettingsReading>
    ) -> some View {
        let permissionRequired = error as? ServerSettingsReadError == .permissionRequired(group)
        let rejectedKey = error as? UnraidError == .rejectedKey
        Label(errorMessage(error), systemImage: "exclamationmark.triangle")
            .foregroundStyle(Color.mochaWarning)
        if let reading = load.reading {
            Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                .font(.footnote)
                .foregroundStyle(Color.mochaWarning)
        }
        if permissionRequired {
            permissionInstructions(group)
        }
        if permissionRequired || rejectedKey {
            Button("Connection Settings") { editingConnection = true }
        } else {
            Button("Retry") { Task { await load.refresh(for: state.profile) } }
                .disabled(load.isLoading)
        }
    }

    private func permissionInstructions(_ group: ServerSettingsGroup) -> some View {
        Text("In Unraid, open Settings → Management Access → API Keys. Create a key with \(group.permission) and your existing grants. Enter it under New API key and tap Save connection.")
            .font(.footnote)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let readError = error as? ServerSettingsReadError { return readError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return "This section is unavailable"
        }
    }
}
