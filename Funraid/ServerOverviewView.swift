import SwiftUI

struct ServerOverviewView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false

    var body: some View {
        List {
            Section("Server") {
                valueRow("Name", value: state.reading?.name)
                valueRow("Unraid version", value: state.reading?.version)
            }
            .listRowBackground(Color.mochaSurface)

            if let error = state.overviewError {
                errorSection(error)
            } else if state.overviewReading?.needsPermission == true {
                errorSection(ServerOverviewError.permissionRequired)
            }

            if let reading = state.overviewReading {
                Section("System") {
                    valueRow("Uptime", value: reading.uptimeSeconds.map(Self.uptime))
                    valueRow("CPU usage", value: reading.cpuPercent.map(Self.percentage))
                    valueRow("Memory usage", value: reading.memoryPercent.map(Self.percentage))
                    if reading.hasUnavailableValues, !reading.needsPermission, state.overviewError == nil {
                        Label("Some readings are unavailable", systemImage: "exclamationmark.triangle")
                            .font(.footnote)
                            .foregroundStyle(Color.mochaWarning)
                    }
                    if state.overviewError == nil {
                        Text("Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute().second()))")
                            .font(.footnote)
                    }
                }
                .listRowBackground(Color.mochaSurface)
            } else if state.overviewError == nil {
                Section("System") {
                    ProgressView("Loading server overview")
                }
                .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Server Overview")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await state.refreshServerOverview() }
        .task(id: state.generation) { await state.refreshServerOverview() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await state.refreshServerOverview() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Server Overview")
                }
                .disabled(state.isLoadingOverview)
            }
        }
        .sheet(isPresented: $editingConnection) {
            NavigationStack {
                ConnectionView(state: state, editing: true) {
                    editingConnection = false
                }
                .navigationTitle("Connection")
                .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    @ViewBuilder
    private func valueRow(_ label: LocalizedStringKey, value: String?) -> some View {
        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                Text(label)
                valueText(value)
            }
            .accessibilityElement(children: .combine)
        } else {
            LabeledContent(label) {
                valueText(value)
            }
        }
    }

    private func valueText(_ value: String?) -> some View {
        Group {
            if let value { Text(value) } else { Text("Unavailable") }
        }
        .foregroundStyle(Color.mochaText.opacity(0.85))
        .fixedSize(horizontal: false, vertical: true)
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? ServerOverviewError == .permissionRequired
        let rejectedKey = error as? UnraidError == .rejectedKey
        return Section {
            Label(errorMessage(error), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.mochaWarning)
            if let reading = state.overviewReading, state.overviewError != nil {
                Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute().second()))")
                    .font(.footnote)
                    .foregroundStyle(Color.mochaWarning)
            }
            if permissionRequired {
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with server information read access (INFO:READ_ANY) and your existing read permissions, including Array and Vars and Docker if you use it. Enter it under New API key and tap Save connection.")
                    .font(.footnote)
            }
            if permissionRequired || rejectedKey {
                Button("Connection Settings") { editingConnection = true }
            } else {
                Button("Retry") { Task { await state.refreshServerOverview() } }
                    .disabled(state.isLoadingOverview)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let overviewError = error as? ServerOverviewError { return overviewError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return ServerOverviewError.unavailable.localizedDescription
        }
    }

    private static func uptime(_ seconds: TimeInterval) -> String {
        guard seconds >= 60 else { return String(localized: "Less than 1 min") }
        let formatter = DateComponentsFormatter()
        formatter.allowedUnits = [.day, .hour, .minute]
        formatter.unitsStyle = .short
        return formatter.string(from: (seconds / 60).rounded(.down) * 60) ?? String(localized: "Unavailable")
    }

    private static func percentage(_ percent: Double) -> String {
        (percent / 100).formatted(.percent.precision(.fractionLength(0...1)))
    }
}
