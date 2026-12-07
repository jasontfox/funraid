import SwiftUI

struct NetworkServicesView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false

    var body: some View {
        List {
            groupSection("Interfaces", empty: "No network interfaces reported",
                         group: .interfaces, load: state.networkInterfaces)
            groupSection("Reported services", empty: "No services reported",
                         group: .services, load: state.reportedServices)
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Network and Services")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await state.refreshNetworkAndServices() }
        .refreshable { await state.refreshNetworkAndServices() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await state.refreshNetworkAndServices() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Network and Services")
                }
                .disabled(state.networkInterfaces.isLoading || state.reportedServices.isLoading)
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

    private func groupSection(
        _ title: LocalizedStringKey, empty: LocalizedStringKey,
        group: NetworkServiceGroup, load: FeatureLoad<NetworkServicesReading>
    ) -> some View {
        Section(title) {
            if let error = load.error {
                errorRows(error, group: group, load: load)
            }

            if let reading = load.reading {
                if reading.isPartial {
                    Label("Some details are unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                }
                if reading.rows.isEmpty {
                    Text(empty)
                }
                ForEach(reading.rows) { row in
                    statusRow(row)
                }
            } else if load.error == nil {
                ProgressView(group == .interfaces ? "Loading interfaces" : "Loading services")
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    @ViewBuilder
    private func statusRow(_ row: NetworkServiceRow) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(row.name)
                Text(row.status.rawValue)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent {
                Text(row.status.rawValue)
                    .fixedSize(horizontal: false, vertical: true)
            } label: {
                Text(row.name)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    @ViewBuilder
    private func errorRows(
        _ error: any Error, group: NetworkServiceGroup, load: FeatureLoad<NetworkServicesReading>
    ) -> some View {
        let permissionRequired = error as? NetworkServicesReadError == .permissionRequired(group)
        let rejectedKey = error as? UnraidError == .rejectedKey
        Label(errorMessage(error, group: group), systemImage: "exclamationmark.triangle")
            .foregroundStyle(Color.mochaWarning)
        if let reading = load.reading {
            Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                .font(.footnote)
                .foregroundStyle(Color.mochaWarning)
        }
        if permissionRequired {
            Text("In Unraid, open Settings → Management Access → API Keys. Create a key with \(group.permissionName) read access (\(group.permission)) and your existing read permissions. Enter it under New API key and tap Save connection.")
                .font(.footnote)
        }
        if permissionRequired || rejectedKey {
            Button("Connection Settings") { editingConnection = true }
        } else {
            Button("Retry") { Task { await load.refresh(for: state.profile) } }
                .disabled(load.isLoading)
        }
    }

    private func errorMessage(_ error: any Error, group: NetworkServiceGroup) -> String {
        if let readError = error as? NetworkServicesReadError { return readError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return NetworkServicesReadError.unavailable(group).localizedDescription
        }
    }
}
