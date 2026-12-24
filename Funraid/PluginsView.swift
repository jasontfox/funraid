import SwiftUI

struct PluginsView: View {
    let state: FunraidState
    @State private var editingConnection = false

    var body: some View {
        List {
            if let error = state.pluginsError {
                errorSection(error)
            }
            if let reading = state.pluginsReading {
                Section {
                    if reading.isPartial {
                        Label("Some plugin entries are unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.mochaWarning)
                    }
                    if reading.rows.isEmpty {
                        Text("No plugins reported")
                    }
                    ForEach(reading.rows) { row in
                        Text(row.name)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
                .listRowBackground(Color.mochaSurface)
            } else if state.pluginsError == nil {
                ProgressView("Loading plugins")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Plugins")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await state.refreshPlugins() }
        .refreshable { await state.refreshPlugins() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await state.refreshPlugins() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Plugins")
                }
                .disabled(state.isLoadingPlugins)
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

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? PluginsReadError == .permissionRequired
        let rejectedKey = error as? UnraidError == .rejectedKey
        return Section {
            Label(errorMessage(error), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.mochaWarning)
            if let reading = state.pluginsReading {
                Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.footnote)
                    .foregroundStyle(Color.mochaWarning)
            }
            if permissionRequired {
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Configuration read access (CONFIG:READ_ANY) and the read permissions you already use. Enter it under New API key and tap Save connection.")
                    .font(.footnote)
            }
            if permissionRequired || rejectedKey {
                Button("Connection Settings") { editingConnection = true }
                    .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
            } else {
                Button("Retry") { Task { await state.refreshPlugins() } }
                    .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                    .disabled(state.isLoadingPlugins)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let pluginsError = error as? PluginsReadError { return pluginsError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return PluginsReadError.unavailable.localizedDescription
        }
    }
}
