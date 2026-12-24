import SwiftUI

struct DashboardView: View {
    let state: FunraidState
    let showDiagnostics: () -> Void
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @ScaledMetric(relativeTo: .title) private var islandHeadingSize = 25.0
    @State private var editingConnection = false

    var body: some View {
        List {
            if let error = state.refreshError {
                Section {
                    Label(error, systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                    if let reading = state.reading {
                        Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                            .foregroundStyle(Color.mochaWarning)
                    }
                    Button("Retry") { Task { await state.refresh() } }
                        .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                        .disabled(state.isRefreshing)
                }
                .listRowBackground(Color.mochaSurface)
            }

            Section {
                islandHeading("Server")
                Group {
                    LabeledValueRow("Name", value: state.reading?.name ?? "Unavailable")
                    LabeledValueRow("Unraid version", value: state.reading?.version ?? "Unavailable")
                    NavigationLink {
                        ServerOverviewView(state: state)
                    } label: {
                        Label("Server Overview", systemImage: "server.rack")
                    }
                    NavigationLink {
                        NotificationsView(state: state)
                    } label: {
                        Label("Notifications", systemImage: "bell")
                    }
                    NavigationLink {
                        NetworkServicesView(state: state)
                    } label: {
                        Label("Network and Services", systemImage: "network")
                    }
                    NavigationLink {
                        RemoteAccessView(state: state)
                    } label: {
                        Label("Remote Access", systemImage: "lock.shield")
                    }
                    NavigationLink {
                        PowerView(state: state)
                    } label: {
                        Label("Power", systemImage: "bolt")
                    }
                    NavigationLink {
                        SystemLogView(state: state)
                    } label: {
                        Label("System Log", systemImage: "doc.plaintext")
                    }
                }
                .listRowBackground(IslandBackground(position: .middle))
                NavigationLink {
                    ServerSettingsView(state: state)
                } label: {
                    Label("Server Settings", systemImage: "gearshape")
                }
                .listRowBackground(IslandBackground(position: .bottom))
            }
            .foregroundStyle(Color.mochaText)
            .listRowSeparatorTint(Color.mochaText.opacity(0.12))
            .listSectionMargins(.horizontal, 18)
            .listSectionMargins(.top, 18)
            .listSectionMargins(.bottom, 0)

            Section {
                islandHeading("Storage")
                Group {
                    let array = state.reading?.array
                    let status = array?.status ?? .unavailable
                    let showsDiskWarning = status == .degraded || status == .startedHealthUnconfirmed
                    LabeledValueRow("Array status") {
                        Text(status.rawValue)
                            .foregroundStyle(showsDiskWarning ? Color.mochaWarning : Color.mochaText)
                    }

                    if let array, showsDiskWarning {
                        ForEach(array.namedDiskIssues, id: \.self) { issue in
                            if let slot = issue.slot {
                                LabeledValueRow(Text(slot.title)) {
                                    Text(issue.condition.rawValue).foregroundStyle(Color.mochaRed)
                                }
                            }
                        }
                        if array.hasUnavailableSlotDetails {
                            if let missingCount = array.missingCount, missingCount > 0 {
                                LabeledValueRow("Missing disks", value: missingCount.formatted())
                            }
                            if let disabledCount = array.disabledCount, disabledCount > 0 {
                                LabeledValueRow("Reported disabled slots", value: disabledCount.formatted())
                            }
                            Text("Affected slot details unavailable")
                                .font(.footnote)
                                .foregroundStyle(Color.mochaWarning)
                        }
                    }

                    LabeledValueRow("Parity check", value: (state.reading?.parityCheck ?? .unavailable).rawValue)
                    attachedDrives(for: array)
                    NavigationLink {
                        ArrayManagementView(state: state)
                    } label: {
                        Label("Array Management", systemImage: "internaldrive")
                    }
                    NavigationLink {
                        StorageDetailView(state: state)
                    } label: {
                        Label("Storage Detail", systemImage: "internaldrive")
                    }
                    NavigationLink {
                        ParityHistoryView(state: state)
                    } label: {
                        Label("Parity History", systemImage: "clock.arrow.circlepath")
                    }
                }
                .listRowBackground(IslandBackground(position: .middle))
                NavigationLink {
                    BootDevicesView(state: state)
                } label: {
                    Label("Boot Devices", systemImage: "externaldrive")
                }
                .listRowBackground(IslandBackground(position: .bottom))
            }
            .foregroundStyle(Color.mochaText)
            .listRowSeparatorTint(Color.mochaText.opacity(0.12))
            .listSectionMargins(.horizontal, 18)
            .listSectionMargins(.top, 18)
            .listSectionMargins(.bottom, 0)

            Section {
                islandHeading("Apps")
                Group {
                    NavigationLink {
                        DockerView(state: state)
                    } label: {
                        Label("Docker", systemImage: "shippingbox")
                    }
                    NavigationLink {
                        SharesView(state: state)
                    } label: {
                        Label("Shares", systemImage: "folder")
                    }
                    NavigationLink {
                        PluginsView(state: state)
                    } label: {
                        Label("Plugins", systemImage: "puzzlepiece")
                    }
                }
                .listRowBackground(IslandBackground(position: .middle))
                NavigationLink {
                    VirtualMachinesView(state: state)
                } label: {
                    Label("Virtual Machines", systemImage: "desktopcomputer")
                }
                .listRowBackground(IslandBackground(position: .bottom))
            }
            .foregroundStyle(Color.mochaText)
            .listRowSeparatorTint(Color.mochaText.opacity(0.12))
            .listSectionMargins(.horizontal, 18)
            .listSectionMargins(.top, 18)
            .listSectionMargins(.bottom, 0)

            FunraidFooter(showDiagnostics: showDiagnostics)
        }
        .listStyle(.insetGrouped)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .refreshable { await state.refresh() }
        .overlay {
            if state.isRefreshing, state.reading == nil, state.refreshError == nil {
                ProgressView("Loading server")
                    .padding()
                    .background(Color.mochaSurface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .toolbar {
            FunraidTitleToolbarItem()
            ToolbarItemGroup(placement: .topBarTrailing) {
                Button {
                    Task { await state.refresh() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh")
                }
                .disabled(state.isRefreshing)
                Button {
                    editingConnection = true
                } label: {
                    Image(systemName: "gearshape")
                        .accessibilityLabel("Connection settings")
                }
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

    private func islandHeading(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.system(size: islandHeadingSize, weight: .heavy, design: .rounded))
            .foregroundStyle(Color.mochaAccent)
            .fixedSize(horizontal: false, vertical: true)
            .padding(.horizontal, 18)
            .padding(.vertical, 10)
            .frame(maxWidth: .infinity, minHeight: 48, alignment: .leading)
            .accessibilityAddTraits(.isHeader)
            .listRowInsets(EdgeInsets())
            .listRowSeparator(.hidden)
            .listRowBackground(IslandBackground(position: .top))
    }

    private struct IslandBackground: View {
        enum Position {
            case top
            case middle
            case bottom
        }

        let position: Position

        var body: some View {
            corners(radius: 26)
                .fill(Color.mochaSurface)
                .overlay {
                    corners(radius: 26)
                        .fill(Color.mochaText.opacity(0.14))
                }
                .overlay {
                    corners(radius: 25)
                        .fill(Color.mochaSurface)
                        .overlay {
                            if position == .top {
                                Color.mochaAccent.opacity(0.12)
                                    .clipShape(corners(radius: 25))
                            }
                        }
                        .overlay(alignment: .bottom) {
                            if position == .top {
                                Color.mochaAccent.opacity(0.28)
                                    .frame(height: 1)
                            }
                        }
                        .padding(.horizontal, 1)
                        .padding(.top, position == .top ? 1 : 0)
                        .padding(.bottom, position == .bottom ? 1 : 0)
                }
                .accessibilityHidden(true)
                .allowsHitTesting(false)
        }

        private func corners(radius: CGFloat) -> UnevenRoundedRectangle {
            UnevenRoundedRectangle(
                topLeadingRadius: position == .top ? radius : 0,
                bottomLeadingRadius: position == .bottom ? radius : 0,
                bottomTrailingRadius: position == .bottom ? radius : 0,
                topTrailingRadius: position == .top ? radius : 0,
                style: .continuous
            )
        }
    }

    private func attachedDrives(for array: ArrayReading?) -> some View {
        DisclosureGroup("Attached drives") {
            if let array, !array.attachedDrives.isEmpty {
                if dynamicTypeSize.isAccessibilitySize {
                    ForEach(array.attachedDrives.indices, id: \.self) { index in
                        let drive = array.attachedDrives[index]
                        LabeledValueRow(Text(drive.slot?.title ?? "Unknown slot")) {
                            DiskStatusText(drive.status)
                        }
                    }
                } else {
                    attachedDrivesTable(array.attachedDrives)
                }

                if !array.hasCompleteDriveList {
                    Text("Some drive details are unavailable")
                        .font(.footnote)
                }
            } else {
                Text(array?.hasCompleteDriveList == true ? "No attached drives reported" : "Attached drives unavailable")
                    .font(.footnote)
            }
        }
    }
    private func attachedDrivesTable(_ drives: [AttachedDrive]) -> some View {
        Grid(alignment: .leading, horizontalSpacing: 16, verticalSpacing: 10) {
            GridRow {
                Text("Drive")
                Text("Status")
            }
            .font(.caption)
            .foregroundStyle(Color.mochaText.opacity(0.8))
            .accessibilityHidden(true)

            ForEach(drives.indices, id: \.self) { index in
                let drive = drives[index]
                let name = drive.slot?.title ?? "Unknown slot"
                let status = DiskStatusPresentation(drive.status)
                GridRow {
                    Text(name).bold().accessibilityHidden(true)
                    Text(status.title)
                        .foregroundStyle(status.color)
                        .accessibilityLabel(name)
                        .accessibilityValue(status.title)
                }
            }
        }
        .padding(.vertical, 8)
    }
}
