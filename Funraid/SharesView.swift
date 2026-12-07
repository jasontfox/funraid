import SwiftUI

struct SharesView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false

    var body: some View {
        List {
            if let error = state.sharesError {
                errorSection(error)
            }

            if let reading = state.sharesReading {
                Section {
                    if state.sharesError == nil {
                        if reading.needsPermission {
                            Label("Some share details require Shares read access", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.mochaWarning)
                            permissionHelp
                        } else if reading.isPartial {
                            Label("Some share details are unavailable", systemImage: "exclamationmark.triangle")
                                .foregroundStyle(Color.mochaWarning)
                        }
                    }
                    if reading.rows.isEmpty {
                        Text("No shares found")
                    } else {
                        Text("Shares on the same storage can report the same available space.")
                            .font(.footnote)
                    }
                    ForEach(reading.rows) { row in
                        shareRow(row)
                    }
                }
                .listRowBackground(Color.mochaSurface)
            } else if state.sharesError == nil {
                Section {
                    ProgressView("Loading shares")
                }
                .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Shares")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await state.refreshShares() }
        .task(id: state.generation) { await state.refreshShares() }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await state.refreshShares() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Shares")
                }
                .disabled(state.isLoadingShares)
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

    private func shareRow(_ row: ShareRow) -> some View {
        let bytes = row.freeBytes?.formatted(.byteCount(style: .decimal, spellsOutZero: false))
        return VStack(alignment: .leading, spacing: 5) {
            Text(row.name).font(.headline)
            if dynamicTypeSize.isAccessibilitySize {
                VStack(alignment: .leading, spacing: 4) {
                    Text("Available space")
                    capacity(bytes)
                }
                .accessibilityElement(children: .combine)
            } else {
                LabeledContent("Available space") {
                    capacity(bytes)
                }
                .font(.subheadline)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    @ViewBuilder
    private func capacity(_ reading: String?) -> some View {
        if let reading { Text(reading) } else { Text("Unavailable") }
    }

    private var permissionHelp: some View {
        Group {
            Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Shares read access (SHARE:READ_ANY) and the read permissions you already use. Enter it under New API key and tap Save connection.")
                .font(.footnote)
            Button("Connection Settings") { editingConnection = true }
        }
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? SharesReadError == .permissionRequired
        let rejectedKey = error as? UnraidError == .rejectedKey
        return Section {
            Label(errorMessage(error), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.mochaWarning)
            if let reading = state.sharesReading {
                Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.footnote)
                    .foregroundStyle(Color.mochaWarning)
            }
            if permissionRequired {
                permissionHelp
            } else if rejectedKey {
                Button("Connection Settings") { editingConnection = true }
            } else {
                Button("Retry") { Task { await state.refreshShares() } }
                    .disabled(state.isLoadingShares)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let sharesError = error as? SharesReadError { return sharesError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return SharesReadError.unavailable.localizedDescription
        }
    }
}
