import SwiftUI

struct PowerView: View {
    let state: FunraidState
    @State private var editingConnection = false

    private var load: FeatureLoad<PowerReading> { state.power }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let reading = load.reading {
                Section {
                    if reading.isPartial {
                        Label("Some UPS details are unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.mochaWarning)
                    }
                    if reading.devices.isEmpty {
                        Text("No UPS devices reported")
                    }
                    ForEach(reading.devices) { device in
                        deviceRow(device)
                    }
                }
                .listRowBackground(Color.mochaSurface)
            } else if load.error == nil {
                ProgressView("Loading UPS readings")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Power")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Power")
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

    private func deviceRow(_ device: PowerDevice) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(device.name).font(.headline)
            detail("UPS status", value: device.status.isEmpty ? "Unknown" : device.status.map(\.rawValue).joined(separator: " · "))
            detail("Battery charge", value: device.chargePercent.map {
                (Double($0) / 100).formatted(.percent.precision(.fractionLength(0)))
            } ?? "Unavailable", possibleDefault: device.chargeMayBeDefault)
            detail("Estimated runtime", value: device.runtimeSeconds.map {
                Duration.seconds($0).formatted(.units(allowed: [.hours, .minutes, .seconds]))
            } ?? "Unavailable", possibleDefault: device.runtimeMayBeDefault)
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func detail(_ title: LocalizedStringKey, value: String, possibleDefault: Bool = false) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title).font(.subheadline).bold().foregroundStyle(.secondary)
            Text(value)
            if possibleDefault {
                Text("May be a server default")
                    .font(.footnote)
                    .foregroundStyle(Color.mochaWarning)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? PowerReadError == .permissionRequired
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
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Configuration read access (CONFIG:READ_ANY) and your existing read permissions. Enter it under New API key and tap Save connection.")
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
        if let powerError = error as? PowerReadError { return powerError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return PowerReadError.unavailable.localizedDescription
        }
    }
}
