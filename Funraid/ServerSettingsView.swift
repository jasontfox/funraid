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
            ServerSettingsConnectionSheet(state: state, isPresented: $editingConnection)
        }
        .sheet(isPresented: Binding(
            get: { state.descriptionEdit != nil },
            set: { if !$0 { state.cancelDescriptionEdit() } }
        )) {
            ServerDescriptionEditor(state: state)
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
                if group == .identity {
                    Button("Edit Description") { state.beginDescriptionEdit() }
                        .disabled(!state.canEditDescription)
                }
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
            ServerIdentityRows(identity: identity)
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

private struct ServerDescriptionEditor: View {
    let state: FunraidState
    @State private var editingConnection = false

    var body: some View {
        NavigationStack {
            Form {
                if let edit = state.descriptionEdit {
                    Section("Description") {
                        TextField("Description", text: Binding(
                            get: { state.descriptionEdit?.draft ?? "" },
                            set: { state.changeDescriptionDraft($0) }
                        ))
                        .accessibilityLabel("Server description")
                        .autocorrectionDisabled()
                        .disabled(state.isSavingDescription)

                        Text(edit.validationError ?? "Up to 64 UTF-16 code units. Leave blank to clear the description.")
                            .font(.footnote)
                            .foregroundStyle(edit.validationError == nil ? Color.mochaText : Color.mochaWarning)
                    }
                    .listRowBackground(Color.mochaSurface)

                    if state.isSavingDescription {
                        ProgressView("Saving description")
                            .listRowBackground(Color.mochaSurface)
                    }
                    if let error = edit.error {
                        Section {
                            Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.mochaWarning)
                            connectionRecovery(error)
                        }
                        .listRowBackground(Color.mochaSurface)
                    }
                    if edit.requiresAcknowledgment {
                        latestReading
                    }
                }
            }
            .foregroundStyle(Color.mochaText)
            .scrollContentBackground(.hidden)
            .background(Color.mochaBase)
            .navigationTitle("Edit Description")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { state.cancelDescriptionEdit() }
                        .disabled(state.isSavingDescription)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { state.saveDescription() }
                        .disabled(state.isSavingDescription || state.descriptionEdit?.canSave != true)
                }
            }
        }
        .interactiveDismissDisabled(state.isSavingDescription)
        .sheet(isPresented: $editingConnection) {
            ServerSettingsConnectionSheet(state: state, isPresented: $editingConnection)
        }
    }

    private var latestReading: some View {
        let load = state.serverSettings[.identity]
        return Section("Latest Identity") {
            if let reading = load?.reading, case .identity(let identity) = reading.content {
                if load?.error != nil {
                    Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                        .font(.footnote)
                        .foregroundStyle(Color.mochaWarning)
                }
                ServerIdentityRows(identity: identity)
            }
            if load?.error as? UnraidError == .rejectedKey {
                connectionRecovery(.rejectedKey)
            } else if load?.error as? ServerSettingsReadError == .permissionRequired(.identity)
                || (load?.error == nil && load?.reading?.requiresPermission == true) {
                connectionRecovery(.permissionRequired(ServerSettingsGroup.identity.permission))
            }
            Button("Reload Identity") { Task { await state.reloadDescriptionIdentity() } }
                .disabled(load?.isLoading == true || state.isSavingDescription)
            Button("Use Latest Reading") { state.acknowledgeDescriptionBaseline() }
                .disabled(!state.canAcknowledgeDescriptionBaseline)
            Text("Use the latest reading to retry with your current draft.")
                .font(.footnote)
        }
        .listRowBackground(Color.mochaSurface)
    }

    @ViewBuilder
    private func connectionRecovery(_ error: ServerDescriptionError) -> some View {
        if case .permissionRequired(let grant) = error {
            Text("Create an Unraid API key with \(grant) and your existing grants, then save it in Connection Settings.")
                .font(.footnote)
            Button("Connection Settings") { editingConnection = true }
        } else if error == .rejectedKey {
            Button("Connection Settings") { editingConnection = true }
        }
    }
}

private struct ServerIdentityRows: View {
    let identity: ServerIdentity

    var body: some View {
        LabeledValueRow("Name", value: identity.name ?? "Unavailable")
        LabeledValueRow("Description", value: identity.description.map { $0.isEmpty ? "None" : $0 } ?? "Unavailable")
        LabeledValueRow("Model", value: identity.model ?? "Unavailable")
    }
}

private struct ServerSettingsConnectionSheet: View {
    let state: FunraidState
    @Binding var isPresented: Bool

    var body: some View {
        NavigationStack {
            ConnectionView(state: state, editing: true) { isPresented = false }
                .navigationTitle("Connection")
                .navigationBarTitleDisplayMode(.inline)
        }
    }
}
