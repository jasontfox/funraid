import SwiftUI

struct ParityHistoryView: View {
    let state: FunraidState
    @State private var editingConnection = false

    private var load: FeatureLoad<ParityHistoryReading> { state.parityHistory }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let reading = load.reading {
                Section {
                    if reading.isPartial {
                        Label("Some check details are unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.mochaWarning)
                    }
                    if reading.rows.isEmpty {
                        if reading.hasReportedRecords {
                            Text("No dated check records reported")
                        } else {
                            Text("No check records reported")
                        }
                    }
                    ForEach(reading.rows) { row in
                        checkRow(row)
                    }
                } header: {
                    if reading.rows.count < reading.datedCount {
                        Text("Showing \(reading.rows.count) of \(reading.datedCount) dated checks")
                    }
                }
                .listRowBackground(Color.mochaSurface)
            } else if load.error == nil {
                ProgressView("Loading parity history")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Parity History")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Parity History")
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

    private func checkRow(_ row: ParityHistoryRow) -> some View {
        VStack(alignment: .leading, spacing: 5) {
            Text(row.date.formatted(.dateTime.year().month().day().hour().minute()))
                .font(.headline)
            Text(row.status.rawValue)
                .foregroundStyle(row.status == .failed ? Color.mochaWarning : Color.mochaText)
            LabeledValueRow("Duration") {
                if let seconds = row.durationSeconds {
                    Text(Duration.seconds(seconds).formatted(.units(allowed: [.hours, .minutes, .seconds])))
                } else {
                    Text("Unavailable")
                }
            }
            LabeledValueRow("Reported errors") {
                if let count = row.reportedErrors {
                    Text(count.formatted())
                        .foregroundStyle(count > 0 ? Color.mochaWarning : Color.mochaText)
                } else {
                    Text("Unavailable")
                }
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? ParityHistoryError == .permissionRequired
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
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Array read access (ARRAY:READ_ANY) and your existing read permissions. Enter it under New API key and tap Save connection.")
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
        if let historyError = error as? ParityHistoryError { return historyError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return ParityHistoryError.unavailable.localizedDescription
        }
    }
}
