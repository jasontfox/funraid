import SwiftUI

struct NotificationsView: View {
    let state: FunraidState
    @State private var editingConnection = false

    private var load: FeatureLoad<NotificationsReading> { state.notifications }

    var body: some View {
        List {
            if let error = load.error {
                errorSection(error)
            }
            if let error = state.notificationActionError {
                actionErrorSection(error)
            }
            if let action = state.pendingNotificationAction {
                ProgressView(action.move == .archive ? "Archiving notification…" : "Marking notification unread…")
                    .listRowBackground(Color.mochaSurface)
            }
            if let reading = load.reading {
                notificationSection("Unread", page: reading.unread, move: .archive)
                notificationSection("Archive", page: reading.archive, move: .markUnread)
            } else if load.error == nil {
                ProgressView("Loading notifications")
                    .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Notifications")
        .navigationBarTitleDisplayMode(.inline)
        .task(id: state.generation) { await load.refresh(for: state.profile) }
        .refreshable { await load.refresh(for: state.profile) }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await load.refresh(for: state.profile) }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Notifications")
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

    private func notificationSection(_ title: String, page: NotificationPage?, move: NotificationMove) -> some View {
        Section {
            if let page {
                if page.isPartial {
                    Label("Some notification details are unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                }
                if page.rows.isEmpty {
                    Text("No notifications")
                }
                ForEach(page.rows) { row in
                    let canMove = state.canMoveNotification(move, id: row.id)
                    notificationRow(row)
                        .accessibilityElement(children: .combine)
                        .accessibilityActions {
                            if canMove { moveButton(move, id: row.id) }
                        }
                        .swipeActions(edge: move == .archive ? .leading : .trailing, allowsFullSwipe: move == .archive) {
                            if canMove { moveButton(move, id: row.id) }
                        }
                }
            } else {
                Text("Notifications unavailable")
                    .foregroundStyle(Color.mochaWarning)
            }
        } header: {
            if let total = page?.total {
                Text("\(title) (\(total))")
            } else {
                Text(title)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func moveButton(_ move: NotificationMove, id: String) -> some View {
        Button {
            state.moveNotification(move, id: id)
        } label: {
            Label(
                move == .archive ? "Archive" : "Mark Unread",
                systemImage: move == .archive ? "archivebox" : "envelope.badge"
            )
        }
        .tint(Color.mochaAccent)
    }

    private func notificationRow(_ row: ServerNotification) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(verbatim: row.heading).font(.headline)
            Text(row.severity.rawValue)
                .font(.subheadline)
                .foregroundStyle(row.severity == .warning || row.severity == .alert ? Color.mochaWarning : Color.mochaText)
            Group {
                if let date = row.date {
                    Text(date.formatted(.dateTime.year().month().day().hour().minute()))
                } else {
                    Text("Time unavailable")
                }
            }
            .font(.footnote)
            if let body = row.body {
                Text(verbatim: body)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? NotificationsReadError == .permissionRequired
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
                Text("In Unraid, open Settings → Management Access → API Keys. Create a key with Notifications read access (NOTIFICATIONS:READ_ANY) and your existing read permissions. Enter it under New API key and tap Save connection.")
                    .font(.footnote)
            }
            if permissionRequired || rejectedKey {
                Button("Connection Settings") { editingConnection = true }
                    .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
            } else {
                Button("Refresh") { Task { await load.refresh(for: state.profile) } }
                    .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                    .disabled(load.isLoading)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func actionErrorSection(_ error: NotificationActionError) -> some View {
        Section {
            Label(error.localizedDescription, systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.mochaWarning)
            if error == .permissionRequired {
                Text("In Unraid, create a key with Notifications update access (NOTIFICATIONS:UPDATE_ANY) and your existing permissions. Enter it under New API key and tap Save connection.")
                    .font(.footnote)
            }
            if error == .permissionRequired || error == .rejectedKey {
                Button("Connection Settings") { editingConnection = true }
                    .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let notificationError = error as? NotificationsReadError { return notificationError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return NotificationsReadError.unavailable.localizedDescription
        }
    }
}
