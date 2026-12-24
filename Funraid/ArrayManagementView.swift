import SwiftUI

struct ArrayManagementView: View {
    let state: FunraidState
    @Environment(\.scenePhase) private var scenePhase
    @State private var confirmation: ArrayActionConfirmation?
    @State private var writeParityCorrections = false
    @State private var editingConnection = false
    @State private var expired = false

    var body: some View {
        List {
            status
            if let activity = state.arrayActivity {
                Section("Array activity") {
                    if activity.phase.isPending {
                        ProgressView(activity.message)
                            .accessibilityLabel(activity.message)
                    } else {
                        Text(activity.message)
                    }
                    if activity.phase.needsConnection {
                        connectionSettings
                    }
                    if activity.phase.needsRefresh {
                        Button("Refresh Array Status") { Task { await state.refresh() } }
                            .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                            .disabled(state.isRefreshing)
                    }
                }
                .listRowBackground(Color.mochaSurface)
            }
            actions("Array", [.startArray, .stopArray])
            actions("Parity Check", [.startParity, .pauseParity, .resumeParity, .cancelParity])
            Section {
                NavigationLink {
                    ParityHistoryView(state: state)
                } label: {
                    Label("Parity History", systemImage: "clock.arrow.circlepath")
                }
                if let url = state.profile?.origin.appending(path: "Main") {
                    Link("WebGUI Array Operation", destination: url)
                        .buttonStyle(ActionButtonStyle(symbol: "safari"))
                }
            }
            .listRowBackground(Color.mochaSurface)
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Array Management")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await state.refresh() }
        .task { await state.refresh() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await state.refresh() } }
        }
        .task(id: state.arrayObservedAt) {
            expired = false
            guard let delay = state.arrayExpiryDelay else { return }
            do {
                try await Task.sleep(for: .seconds(delay))
                expired = true
            } catch is CancellationError {
                return
            } catch {
                return
            }
        }
        .onChange(of: state.generation) { confirmation = nil }
        .onChange(of: state.arrayActivity) { _, activity in
            if let activity { AccessibilityNotification.Announcement(activity.message).post() }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button("Refresh", systemImage: "arrow.clockwise") { Task { await state.refresh() } }
                    .labelStyle(.iconOnly)
                    .disabled(state.isRefreshing)
            }
        }
        .sheet(item: $confirmation) { approval in
            confirmationSheet(approval)
                .onDisappear { state.dismissArrayConfirmation(approval) }
        }
        .sheet(isPresented: $editingConnection) {
            NavigationStack {
                ConnectionView(state: state, editing: true) { editingConnection = false }
                    .navigationTitle("Connection")
                    .navigationBarTitleDisplayMode(.inline)
            }
        }
    }

    private var status: some View {
        Section("Status") {
            let array = state.reading?.array
            let evidence = array?.management
            LabeledValueRow("Saved server", value: state.reading?.name ?? state.profile?.origin.host ?? "Unavailable")
            LabeledValueRow("Array status", value: array?.status.rawValue ?? "Unavailable")
            LabeledValueRow("Operating mode", value: evidence?.mode.rawValue ?? "Unavailable")
            LabeledValueRow("Disk work", value: evidence?.work.title ?? "Unavailable")
            if let progress = evidence?.parityProgress {
                ProgressView(value: progress) {
                    Text("Parity progress")
                } currentValueLabel: {
                    Text(progress, format: .percent.precision(.fractionLength(0)))
                }
                .accessibilityLabel("Parity check progress")
                .accessibilityValue(progress.formatted(.percent.precision(.fractionLength(0))))
            }
            if let array {
                ForEach(array.namedDiskIssues, id: \.self) { issue in
                    LabeledValueRow(Text(issue.slot?.title ?? "Disk"), value: issue.condition.rawValue)
                }
                if array.hasUnavailableSlotDetails {
                    Text("Affected slot details unavailable")
                        .foregroundStyle(Color.mochaWarning)
                }
            }
            if array != nil, expired || evidence != nil && !state.arrayEvidenceIsFresh || state.refreshError != nil {
                Label("Last observed status · Stale", systemImage: "clock")
                    .foregroundStyle(Color.mochaWarning)
            }
            if let error = state.refreshError {
                Label(error, systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.mochaWarning)
                connectionSettings
            } else if let grants = evidence?.grants, !grants.isEmpty {
                Text(ArrayUnavailableReason.readGrant(grants).message)
                    .foregroundStyle(Color.mochaWarning)
                connectionSettings
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func actions(_ title: String, _ actions: [ArrayManagementAction]) -> some View {
        Section {
            ForEach(actions, id: \.self) { action in
                actionRow(action)
            }
        } header: {
            Text(title)
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func actionRow(_ action: ArrayManagementAction) -> some View {
        let reason = blockedReason(action)
        return VStack(alignment: .leading, spacing: 4) {
            Button(role: action.buttonRole) {
                writeParityCorrections = false
                confirmation = state.arrayConfirmation(for: action)
            } label: {
                Text(action.rawValue)
            }
            .buttonStyle(ActionButtonStyle(symbol: action.symbol))
            .disabled(reason != nil)
            .accessibilityHint(Text(reason?.message ?? "Opens the action confirmation."))
            if let reason {
                Text(reason.message)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .accessibilityHidden(true)
            }
        }
    }

    private func blockedReason(_ action: ArrayManagementAction) -> ArrayUnavailableReason? {
        if case let .failure(reason) = state.arrayEligibility(action) { return reason }
        return expired ? .stale : nil
    }

    private var connectionSettings: some View {
        Button("Connection Settings") { editingConnection = true }
            .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
    }

    private func confirmationSheet(_ approval: ArrayActionConfirmation) -> some View {
        NavigationStack {
            List {
                Section {
                    LabeledValueRow("Saved server", value: approval.serverName)
                    Text(approval.action.consequence)
                    if approval.action == .startParity {
                        Toggle("Write corrections to parity", isOn: $writeParityCorrections)
                            .accessibilityIdentifier("array-write-parity-corrections")
                            .accessibilityHint("Writes changes to parity when the check finds mismatches.")
                        Text(writeParityCorrections
                             ? "The check writes changes to parity when it finds mismatches."
                             : "The check reports parity mismatches.")
                            .foregroundStyle(writeParityCorrections ? Color.mochaWarning : .secondary)
                    }
                }
                .listRowBackground(Color.mochaSurface)
                Section {
                    Button(approval.action.rawValue, role: approval.action.buttonRole) {
                        state.beginArrayAction(approval, correct: writeParityCorrections)
                        confirmation = nil
                    }
                    .disabled(blockedReason(approval.action) != nil)
                    .accessibilityIdentifier("array-confirm-\(approval.action)")
                    Button("Dismiss", role: .cancel) {
                        state.dismissArrayConfirmation(approval)
                        confirmation = nil
                    }
                        .accessibilityLabel("Dismiss confirmation")
                }
                .listRowBackground(Color.mochaSurface)
            }
            .foregroundStyle(Color.mochaText)
            .scrollContentBackground(.hidden)
            .background(Color.mochaBase)
            .navigationTitle(approval.action.rawValue)
            .navigationBarTitleDisplayMode(.inline)
        }
    }
}

private extension ArrayManagementAction {
    var buttonRole: ButtonRole? { self == .stopArray || self == .cancelParity ? .destructive : nil }

    var symbol: String {
        switch self {
        case .startArray, .startParity, .resumeParity: "play.fill"
        case .stopArray: "stop.fill"
        case .pauseParity: "pause.fill"
        case .cancelParity: "xmark"
        }
    }

    var consequence: String {
        switch self {
        case .startArray:
            "Array storage comes online. Services may resume according to the server’s settings."
        case .stopArray:
            "Array storage and shares go offline. Docker containers and virtual machines may be interrupted."
        case .startParity:
            "The check reads disks and may affect performance."
        case .pauseParity:
            "The current parity check pauses and keeps its position."
        case .resumeParity:
            "The non-correcting parity check continues from its saved position."
        case .cancelParity:
            "The current parity check stops and discards its progress."
        }
    }
}

private extension ArrayActionActivity {
    var message: String {
        switch phase {
        case .preflight: "Checking that \(action.rawValue) is still available."
        case .submitting: "Submitting \(action.rawValue)."
        case .checking: "Checking the result of \(action.rawValue) on the server."
        case .evidenceChanged: "The server evidence changed. Review the current state before confirming again."
        case .rejectedKey: "Unraid rejected the API key. Review Connection Settings."
        case let .readPermission(grants): ArrayUnavailableReason.readGrant(grants).message
        case .writePermission: "The server requires ARRAY:UPDATE_ANY. This grant also authorizes other Array writes."
        case let .verified(result, ambiguousDelivery):
            resultMessage(result, ambiguousDelivery: ambiguousDelivery)
        case let .unconfirmed(reason, lastObserved):
            unconfirmedMessage(reason, lastObserved: lastObserved)
        }
    }

    private func resultMessage(_ result: ArrayVerifiedResult, ambiguousDelivery: Bool) -> String {
        let observed = switch result {
        case .parityFinished: "The identified parity check completed."
        case .parityCancelled: "The identified parity check was cancelled."
        case .transitioned:
            switch action {
            case .startArray: "The array is running normally."
            case .stopArray: "The array is stopped."
            case .startParity: "A new parity check is running."
            case .pauseParity: "The identified parity check is paused."
            case .resumeParity: "The identified non-correcting parity check resumed."
            case .cancelParity: "The identified parity check was cancelled."
            }
        }
        return ambiguousDelivery ? "\(observed) Delivery could not be confirmed." : observed
    }

    private func unconfirmedMessage(_ reason: ArrayUnconfirmedReason, lastObserved: String?) -> String {
        let explanation = reason == .budgetExhausted ? "Verification ended before the result was established."
            : "The server’s result could not be read."
        guard let lastObserved else { return "\(action.rawValue) is unconfirmed. \(explanation)" }
        return "\(action.rawValue) is unconfirmed. \(explanation) Last observed: \(lastObserved)."
    }
}

private extension ArrayActionActivity.Phase {
    var needsConnection: Bool {
        switch self {
        case .rejectedKey, .readPermission, .writePermission: true
        default: false
        }
    }

    var needsRefresh: Bool {
        switch self {
        case .unconfirmed, .evidenceChanged: true
        default: false
        }
    }
}
