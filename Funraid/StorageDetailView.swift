import SwiftUI

struct StorageDetailView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false

    private var load: FeatureLoad<StorageDetailReading> { state.storageDetail }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let reading = load.reading {
                Section("Array capacity") {
                    if reading.isPartial {
                        Label("Some storage details are unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.mochaWarning)
                    }
                    capacityRows(reading.capacity)
                }
                .listRowBackground(Color.mochaSurface)
                devices("Data drives", rows: reading.dataDrives, empty: "No data drives reported")
                devices("Pool devices", rows: reading.poolDevices, empty: "No pool devices reported")
            } else if load.error == nil {
                ProgressView("Loading storage details")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Storage Detail")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Storage Detail")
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

    private func devices(_ title: LocalizedStringKey, rows: [StorageDevice]?, empty: LocalizedStringKey) -> some View {
        Section(title) {
            if let rows {
                if rows.isEmpty { Text(empty) }
                ForEach(rows) { device in
                    DisclosureGroup {
                        valueRow("Status", value: device.status)
                        valueRow("I/O errors", value: device.ioErrors?.formatted())
                        capacityRows(device.capacity)
                    } label: {
                        Text(device.name)
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            } else {
                Text("Unavailable")
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    @ViewBuilder
    private func capacityRows(_ capacity: StorageCapacity?) -> some View {
        valueRow("Total", value: capacity.map { bytes($0.totalBytes) })
        valueRow("Used", value: capacity?.usedBytes.map(bytes))
        valueRow("Available", value: capacity?.freeBytes.map(bytes))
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
            LabeledContent(label) { valueText(value) }
        }
    }

    @ViewBuilder
    private func valueText(_ value: String?) -> some View {
        if let value { Text(value) } else { Text("Unavailable") }
    }

    private func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .decimal, spellsOutZero: false))
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? StorageDetailError == .permissionRequired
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
            } else {
                Button("Retry") { Task { await load.refresh(for: state.profile) } }
                    .disabled(load.isLoading)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let storageError = error as? StorageDetailError { return storageError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return StorageDetailError.unavailable.localizedDescription
        }
    }
}
