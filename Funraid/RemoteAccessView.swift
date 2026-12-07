import SwiftUI

struct RemoteAccessView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false

    private var load: FeatureLoad<RemoteAccessReading> { state.remoteAccess }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let reading = load.reading {
                Section("Unraid Connect") {
                    contentRows(reading.content)
                }
                .listRowBackground(Color.mochaSurface)
            } else if load.error == nil {
                ProgressView("Loading remote access settings")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Remote Access")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Remote Access")
                }
                .disabled(load.isLoading)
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

    @ViewBuilder
    private func contentRows(_ content: RemoteAccessReading.Content) -> some View {
        switch content {
        case .unsupported:
            Text("This server does not expose Unraid Connect remote access settings.")
        case .settings(let mode, let forwarding):
            detail("Configured mode", value: mode.rawValue)
            if mode.showsForwarding {
                detail("Forwarding method", value: forwarding?.rawValue ?? "Unavailable")
            }
            Text("These settings describe WebGUI access. Reachability requires a separate check.")
                .font(.footnote)
        }
    }

    @ViewBuilder
    private func detail(_ title: LocalizedStringKey, value: String) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(title)
                Text(value)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(title) {
                Text(value).fixedSize(horizontal: false, vertical: true)
            }
        }
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? RemoteAccessReadError == .permissionRequired
        let rejectedKey = error as? UnraidError == .rejectedKey
        return Section {
            Label(errorMessage(error), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.mochaWarning)
            if let reading = load.reading {
                Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.footnote)
                    .foregroundStyle(Color.mochaWarning)
            }
            if permissionRequired {
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Connect read access (CONNECT:READ_ANY) and your existing read permissions. Enter it under New API key and tap Save connection.")
                    .font(.footnote)
            }
            if permissionRequired || rejectedKey {
                Button("Connection Settings") { editingConnection = true }
            } else {
                Button("Retry") { Task { await load.refresh(for: state.profile) } }
                    .disabled(load.isLoading)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let accessError = error as? RemoteAccessReadError { return accessError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return RemoteAccessReadError.unavailable.localizedDescription
        }
    }
}
