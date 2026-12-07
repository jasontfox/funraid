import SwiftUI

struct BootDevicesView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false

    private var load: FeatureLoad<BootDevicesReading> { state.bootDevices }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let reading = load.reading {
                if reading.isPartial {
                    Label("Some details are unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                        .listRowBackground(Color.mochaSurface)
                }
                if reading.rows.isEmpty {
                    Text("No boot devices reported")
                        .listRowBackground(Color.mochaSurface)
                }
                ForEach(Array(reading.rows.enumerated()), id: \.element.id) { offset, device in
                    deviceSection(device, displayNumber: reading.rows.count > 1 ? offset + 1 : nil)
                }
            } else if load.error == nil {
                ProgressView("Loading boot devices")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Boot Devices")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Boot Devices")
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

    private func deviceSection(_ device: BootDevice, displayNumber: Int?) -> some View {
        Section {
            detail("Reported status", value: device.status ?? "Unknown")
            detail("Filesystem", value: device.filesystem ?? "Unavailable")
            detail("Filesystem total", value: device.capacity.map { bytes($0.totalBytes) } ?? "Unavailable")
            detail("Filesystem available", value: device.capacity?.freeBytes.map(bytes) ?? "Unavailable")
        } header: {
            if let displayNumber {
                Text("\(device.kind.rawValue) \(displayNumber)")
            } else {
                Text(device.kind.rawValue)
            }
        }
        .listRowBackground(Color.mochaSurface)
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
            LabeledContent(title) { Text(value).fixedSize(horizontal: false, vertical: true) }
        }
    }

    private func bytes(_ count: Int64) -> String {
        count.formatted(.byteCount(style: .decimal, spellsOutZero: false))
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? BootDevicesReadError == .permissionRequired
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
        if let bootError = error as? BootDevicesReadError { return bootError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return BootDevicesReadError.unavailable.localizedDescription
        }
    }
}
