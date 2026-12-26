import SwiftUI

struct SystemLogView: View {
    let state: FunraidState
    @State private var editingConnection = false

    private var load: FeatureLoad<SystemLogReading> { state.systemLog }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let reading = load.reading {
                Section {
                    logRows(reading.content)
                }
                .listRowBackground(Color.mochaSurface)
            } else if load.error == nil {
                ProgressView("Loading the system log")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("System Log")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh System Log")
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
    private func logRows(_ content: SystemLogReading.Content) -> some View {
        switch content {
        case .unreported:
            Text("Unraid did not report the system log")
        case .lines(let lines, let shortened):
            if shortened {
                Label("Log excerpt shortened", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.mochaWarning)
            }
            if lines.isEmpty {
                Text("No lines returned from the system log")
            }
            ForEach(lines.indices, id: \.self) { index in
                let line = lines[index]
                Text(verbatim: line.isEmpty ? " " : line)
                    .font(.system(.body, design: .monospaced))
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(line.allSatisfy(\.isWhitespace) ? Text("Blank line") : Text(verbatim: line))
                    .privacySensitive()
            }
        }
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? SystemLogReadError == .permissionRequired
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
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Logs read access (LOGS:READ_ANY) and your existing read permissions. Enter it under New API key and tap Save connection.")
                    .font(.footnote)
            }
            if permissionRequired || rejectedKey {
                Button("Connection Settings") { editingConnection = true }
                    .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
            } else {
                Button("Retry") { Task { await load.refresh(for: state.profile) } }
                    .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                    .disabled(load.isLoading)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let logError = error as? SystemLogReadError { return logError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return SystemLogReadError.unavailable.localizedDescription
        }
    }
}
