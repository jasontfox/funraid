import Foundation
import ImageIO
import SwiftUI
import Synchronization

struct DockerView: View {
    let state: FunraidState
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @State private var editingConnection = false
    @State private var loadedGeneration: UUID?

    var body: some View {
        List {
            if let error = state.dockerError {
                errorSection(error)
            }
            if state.selectedDockerID == nil, let activity = state.dockerActivity, activity.action != .update {
                Section {
                    DockerActivityContent(activity: activity) { editingConnection = true }
                }
                .listRowBackground(Color.mochaSurface)
            }

            if state.dockerReading?.containers.isEmpty == false || state.dockerUpdateCheckStatus != nil {
                updateCheckSection
            }

            if let reading = state.dockerReading {
                Section {
                    if reading.isPartial {
                        Label("Some container details are unavailable", systemImage: "exclamationmark.triangle")
                            .foregroundStyle(Color.mochaWarning)
                    }
                    if reading.containers.isEmpty {
                        Text("No Docker containers found")
                    }
                    ForEach(reading.containers) { container in
                        Button {
                            state.selectDockerContainer(container.id)
                        } label: {
                            HStack {
                                containerRow(container)
                                Image(systemName: "chevron.right")
                                    .font(.caption.weight(.semibold))
                                    .foregroundStyle(.secondary)
                                    .accessibilityHidden(true)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .listRowInsets(EdgeInsets(top: 7, leading: 12, bottom: 7, trailing: 12))
                    }
                }
                .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Docker")
        .navigationBarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: Binding(
            get: { state.selectedDockerID != nil },
            set: { if !$0 { state.selectDockerContainer(nil) } }
        )) {
            DockerDetailView(state: state) { editingConnection = true }
        }
        .refreshable { await state.refreshDocker() }
        .task(id: state.generation) {
            guard loadedGeneration != state.generation || state.dockerReading == nil else { return }
            loadedGeneration = state.generation
            guard state.dockerUpdateCheckStatus != .checking else { return }
            await state.refreshDocker()
        }
        .overlay {
            if state.dockerReading == nil, state.dockerError == nil {
                ProgressView("Loading Docker containers")
                    .padding()
                    .background(Color.mochaSurface, in: RoundedRectangle(cornerRadius: 14))
            }
        }
        .toolbar {
            ToolbarItem(placement: .topBarTrailing) {
                Button {
                    Task { await state.refreshDocker() }
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .accessibilityLabel("Refresh Docker")
                }
                .disabled(state.isLoadingDocker || isRunningBatch)
            }
        }
        .onChange(of: state.generation) { editingConnection = false }
        .sheet(isPresented: Binding(
            get: { editingConnection || state.dockerBatch != nil || state.dockerActivity?.action == .update },
            set: { presented in
                if !presented {
                    editingConnection = false
                    if state.dockerBatch != nil {
                        state.dismissDockerBatch()
                    } else {
                        state.dismissDockerActivity()
                    }
                }
            }
        )) {
            NavigationStack {
                if editingConnection {
                    ConnectionView(state: state, editing: true) {
                        editingConnection = false
                    }
                    .navigationTitle("Connection")
                    .navigationBarTitleDisplayMode(.inline)
                } else if let batch = state.dockerBatch {
                    DockerBatchSheet(batch: batch, confirm: { state.beginDockerBatch() },
                                     done: state.dismissDockerBatch) {
                        editingConnection = true
                        state.dismissDockerBatch()
                    }
                } else if let activity = state.dockerActivity, activity.action == .update {
                    DockerUpdateSheet(activity: activity, done: state.dismissDockerActivity) {
                        editingConnection = true
                        state.dismissDockerActivity()
                    }
                }
            }
        }
    }

    private var isRunningBatch: Bool {
        state.dockerBatch?.phase.isRunning == true
    }

    private var updateCheckSection: some View {
        let checking = state.dockerUpdateCheckStatus == .checking
        return Section {
            if checking || state.showsDockerUpdateCheckSuccess || state.dockerReading?.containers.isEmpty == false {
                VStack(alignment: .leading, spacing: 12) {
                    if let preview = state.dockerBatchPreview {
                        Text(batchSummary(preview))
                            .font(.headline)
                            .fixedSize(horizontal: false, vertical: true)
                        Button(preview.targets.isEmpty ? "Update All" : "Update All (\(preview.targets.count))") {
                            state.reviewDockerBatch()
                        }
                        .buttonStyle(ActionButtonStyle(symbol: "arrow.up.to.line", primary: true))
                        .disabled(!state.canReviewDockerBatch)
                        if preview.snapshot.isPartial {
                            Text("Update All can only include containers shown here.")
                                .font(.footnote)
                                .foregroundStyle(Color.mochaWarning)
                        }
                    }
                    DockerUpdateCheckButton(state: state, showsScope: false)
                }
                .padding(.vertical, 6)
            }

            DockerUpdateCheckFeedback(state: state) { editingConnection = true }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func batchSummary(_ preview: DockerBatch) -> String {
        let available = preview.totalCount == 1 ? "1 update available" : "\(preview.totalCount) updates available"
        let counts = Dictionary(grouping: preview.exclusions, by: \.reason).mapValues(\.count)
        let reasons = ["Verify in WebGUI", "Paused", "Orphaned", "Incomplete details"]
        let reasonCounts: [String] = reasons.compactMap { reason in
            guard let count = counts[reason] else { return nil }
            let label = reason == "Verify in WebGUI" ? "to verify in WebGUI" : reason.lowercased()
            return "\(count) \(label)"
        }
        return ([available] + reasonCounts).joined(separator: " · ")
    }

    private func errorSection(_ error: any Error) -> some View {
        let permissionRequired = error as? DockerReadError == .permissionRequired
        let rejectedKey = error as? UnraidError == .rejectedKey
        return Section {
            Label(errorMessage(error), systemImage: "exclamationmark.triangle")
                .foregroundStyle(Color.mochaWarning)
            if let reading = state.dockerReading {
                Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                    .font(.footnote)
                    .foregroundStyle(Color.mochaWarning)
            }
            if permissionRequired {
                Text(dockerGrantInstructions(write: false))
                    .font(.footnote)
            }
            if permissionRequired || rejectedKey {
                Button("Connection Settings") { editingConnection = true }
                    .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
            } else {
                Button("Retry") {
                    Task { await state.refreshDocker() }
                }
                .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                .disabled(state.isLoadingDocker || isRunningBatch)
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func errorMessage(_ error: any Error) -> String {
        if let dockerError = error as? DockerReadError { return dockerError.localizedDescription }
        switch error as? UnraidError {
        case .rejectedKey: return "Unraid rejected the saved API key"
        case .timedOut, .unreachable, .untrustedCertificate, .redirected: return error.localizedDescription
        default: return DockerReadError.unavailable.localizedDescription
        }
    }

    private func containerRow(_ container: DockerContainer) -> some View {
        HStack(alignment: .top, spacing: 9) {
            DockerIconView(url: container.iconURL, generation: state.generation, state: state)
                .id(container.iconURL)

            VStack(alignment: .leading, spacing: 4) {
                Text(container.name)
                    .font(.headline)
                containerStatus(container)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .fixedSize(horizontal: false, vertical: true)
        }
    }

    @ViewBuilder
    private func containerStatus(_ container: DockerContainer) -> some View {
        let running = Text(container.state.rawValue)
            .foregroundStyle(container.state.statusColor)
            .accessibilityLabel("Container state")
            .accessibilityValue(container.state.rawValue)
        let update = Text(container.update.rawValue)
            .foregroundStyle(container.update == .available ? Color.mochaWarning : Color.mochaText)
            .accessibilityLabel("Update status")
            .accessibilityValue(container.update.rawValue)

        if dynamicTypeSize.isAccessibilitySize {
            VStack(alignment: .leading, spacing: 4) {
                running
                update
                Text("Autostart \(container.autostart.rawValue)")
            }
        } else {
            DockerStatusColumns {
                running.padding(.trailing, 5)
                statusCell {
                    update.padding(.trailing, 5)
                }
                statusCell {
                    Text("Auto \(container.autostart.rawValue)")
                        .accessibilityLabel("Autostart")
                        .accessibilityValue(container.autostart.rawValue)
                }
            }
            .font(.caption)
        }
    }

    private func statusCell<Content: View>(@ViewBuilder content: () -> Content) -> some View {
        content()
            .padding(.leading, 5)
            .frame(maxWidth: .infinity, alignment: .leading)
            .overlay(alignment: .leading) {
                Rectangle()
                    .fill(Color.mochaText.opacity(0.16))
                    .frame(width: 1)
                    .accessibilityHidden(true)
            }
    }
}

private struct DockerUpdateCheckButton: View {
    let state: FunraidState
    let showsScope: Bool

    var body: some View {
        let checking = state.dockerUpdateCheckStatus == .checking
        let succeeded = state.showsDockerUpdateCheckSuccess
        let progressLabel = "Checking for updates…"
        let scope = "Checks all containers on this server."

        VStack(alignment: .leading, spacing: 4) {
            Button(checking ? progressLabel : "Check for Updates") {
                state.beginDockerUpdateCheck()
            }
            .buttonStyle(ActionButtonStyle(symbol: succeeded ? "checkmark" : "magnifyingglass",
                                           busy: checking, succeeded: succeeded))
            .disabled(succeeded || !state.canCheckDockerUpdates)
            .accessibilityValue(succeeded ? "Update check complete" : "")
            .accessibilityHint(showsScope ? scope : "")
            .announceActionProgress(progressLabel, busy: checking)
            if showsScope {
                Text(scope)
                    .font(.footnote)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityHidden(true)
            }
        }
    }
}

private struct DockerUpdateCheckFeedback: View {
    let state: FunraidState
    let openConnection: () -> Void

    var body: some View {
        switch state.dockerUpdateCheckStatus {
        case .reloadFailed:
            Text("Update check finished, but Docker status couldn’t be reloaded")
        case .rejectedKey:
            Text("Unraid rejected the saved API key")
            Button("Connection Settings", action: openConnection)
                .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
        case .failed(.writePermissionRequired):
            Text("Docker write permission is required to check for updates.")
            Text(dockerGrantInstructions(write: true))
                .font(.footnote)
            Button("Connection Settings", action: openConnection)
                .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
        case .failed(.unavailable):
            Text("Check for updates in the Docker page of the Unraid WebGUI")
        case .failed(.serverFailure):
            Text("Unraid couldn’t complete the update check")
        case .failed(.unconfirmed):
            Text("The update check may still be running on Unraid. Wait before trying again.")
        case .checking, .finished, nil:
            EmptyView()
        }
    }
}

private struct DockerDetailView: View {
    private enum Prompt {
        case action(DockerActionConfirmation)
        case updateCheck(DockerContainer)

        var title: String {
            switch self {
            case let .action(confirmation): "\(confirmation.action.rawValue) \(confirmation.container.name)?"
            case .updateCheck: "Did you check the previous update in the WebGUI?"
            }
        }
    }

    let state: FunraidState
    let openConnection: () -> Void
    @Environment(\.openURL) private var openURL
    @State private var prompt: Prompt?
    @State private var showingConfirmation = false
    @State private var rejectedURL: URL?

    var body: some View {
        List {
            if let activity = state.dockerActivity, activity.action != .update,
               activity.container.id == state.selectedDockerID {
                Section {
                    DockerActivityContent(activity: activity, openConnection: openConnection)
                }
                .listRowBackground(Color.mochaSurface)
            }

            if state.dockerError != nil, let reading = state.dockerReading {
                Section {
                    Text("Stale · Last updated \(reading.fetchedAt.formatted(.dateTime.month().day().hour().minute()))")
                        .foregroundStyle(Color.mochaWarning)
                    Button("Refresh Docker") { Task { await state.refreshDocker() } }
                        .buttonStyle(ActionButtonStyle(symbol: "arrow.clockwise"))
                        .disabled(state.isLoadingDocker)
                }
                .listRowBackground(Color.mochaSurface)
            }

            if let container = state.selectedDockerContainer {
                Section {
                    LabeledValueRow("Name", value: container.name)
                    LabeledValueRow("Container state") {
                        Text(container.state.rawValue).foregroundStyle(container.state.statusColor)
                    }
                    LabeledValueRow("Update status") {
                        Text(container.update.rawValue)
                            .foregroundStyle(container.update == .available ? Color.mochaWarning : Color.mochaText)
                    }
                    LabeledValueRow("Autostart", value: container.autostart.rawValue)
                }
                .listRowBackground(Color.mochaSurface)

                Section("Actions") {
                    updateActions(for: container)
                    DockerUpdateCheckButton(state: state, showsScope: true)
                    DockerUpdateCheckFeedback(state: state, openConnection: openConnection)
                    switch container.state {
                    case .stopped: actionButton(.start, for: container)
                    case .running: EmptyView()
                    case .paused: Text("Start and Stop are unavailable while paused.").foregroundStyle(.secondary)
                    case .unknown: Text("Start and Stop require a known container state.").foregroundStyle(.secondary)
                    }
                    if let url = container.webUIURL {
                        Button("Open Web UI") {
                            rejectedURL = nil
                            openURL(url) { accepted in
                                if !accepted { rejectedURL = url }
                            }
                        }
                        .buttonStyle(ActionButtonStyle(symbol: "safari"))
                        if rejectedURL == url {
                            Text("The system couldn’t open this Web UI link.")
                                .foregroundStyle(Color.mochaWarning)
                        }
                    } else {
                        Text("Web UI unavailable")
                            .foregroundStyle(.secondary)
                    }
                    if container.state == .running {
                        actionButton(.stop, for: container)
                    }
                }
                .listRowBackground(Color.mochaSurface)
            } else {
                Section {
                    Label("Container unavailable", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                    Button("Back to Docker") { state.selectDockerContainer(nil) }
                }
                .listRowBackground(Color.mochaSurface)
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Container")
        .navigationBarTitleDisplayMode(.inline)
        .refreshable { await state.refreshDocker() }
        .confirmationDialog(
            prompt?.title ?? "Confirm Docker action",
            isPresented: $showingConfirmation, titleVisibility: .visible, presenting: prompt
        ) { prompt in
            switch prompt {
            case let .action(confirmation):
                Button(confirmation.action.rawValue, role: confirmation.action == .stop ? .destructive : nil) {
                    state.beginDockerAction(confirmation)
                }
            case let .updateCheck(container):
                Button("I checked the WebGUI") { state.acknowledgeDockerUpdateCheck(container) }
            }
            Button("Cancel", role: .cancel) {}
        } message: { prompt in
            if case let .updateCheck(container) = prompt {
                Text("Check that the previous update for \(container.name) has finished before trying again.")
            }
        }
    }

    @ViewBuilder
    private func updateActions(for container: DockerContainer) -> some View {
        if DockerAction.update.isEligible(container) {
            actionButton(.update, for: container)
            if state.dockerUpdateNeedsCheck(container) {
                Text("Check the previous update in Unraid’s WebGUI before updating again.")
                    .foregroundStyle(.secondary)
                Button("Confirm WebGUI Check") {
                    prompt = .updateCheck(container)
                    showingConfirmation = true
                }
                .buttonStyle(ActionButtonStyle(symbol: "checkmark"))
                .disabled(state.dockerError != nil || state.isLoadingDocker ||
                          state.dockerUpdateCheckStatus == .checking || state.dockerActivity?.phase.isPending == true)
            }
        } else if container.update != .current {
            Text(updateUnavailable(for: container))
                .foregroundStyle(.secondary)
        }
    }

    private func actionButton(_ action: DockerAction, for container: DockerContainer) -> some View {
        let candidate = state.dockerConfirmation(for: action, container: container)
        let label = action == .start ? action.rawValue : "\(action.rawValue) \(container.name)"
        let symbol = switch action {
        case .start: "play.fill"
        case .stop: "stop.fill"
        case .update: "arrow.up.to.line"
        }
        return Button(label, role: action == .stop ? .destructive : nil) {
            guard let candidate else { return }
            if action == .start {
                state.beginDockerAction(candidate)
            } else {
                prompt = .action(candidate)
                showingConfirmation = true
            }
        }
        .buttonStyle(ActionButtonStyle(symbol: symbol, primary: action == .update))
        .disabled(candidate == nil)
    }

    private func updateUnavailable(for container: DockerContainer) -> String {
        if container.isOrphaned == true { return "Update is unavailable for orphaned containers." }
        if container.state == .paused { return "Update is unavailable while paused." }
        if container.update == .unknown { return "Update status is unavailable." }
        return "Update requires a known container state, primary name, image, and orphan status."
    }
}

private struct DockerBatchSheet: View {
    let batch: DockerBatch
    let confirm: () -> Void
    let done: () -> Void
    let openConnection: () -> Void

    var body: some View {
        List {
            switch batch.phase {
            case .review:
                review
                exclusions
                Section {
                    Button(batch.targets.count == 1 ? "Update 1 Container" : "Update \(batch.targets.count) Containers",
                           action: confirm)
                        .buttonStyle(ActionButtonStyle(symbol: "arrow.up.to.line", primary: true))
                }
                .listRowBackground(Color.mochaSurface)
            case .staleReview:
                Section {
                    Label("Docker changed. Close and review again.", systemImage: "exclamationmark.triangle")
                        .foregroundStyle(Color.mochaWarning)
                }
                .listRowBackground(Color.mochaSurface)
            case let .running(index):
                Section {
                    ProgressView(progressLabel(index))
                        .accessibilityLabel(progressLabel(index))
                }
                .listRowBackground(Color.mochaSurface)
            case .finished:
                results
                exclusions
            }
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Update All")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(batch.phase.isRunning)
        .toolbar {
            if batch.phase == .review {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel", action: done) }
            } else if !batch.phase.isRunning {
                ToolbarItem(placement: .confirmationAction) {
                    Button(batch.phase == .staleReview ? "Close" : "Done", action: done)
                }
            }
        }
        .onChange(of: batch.phase) {
            switch batch.phase {
            case let .running(index):
                AccessibilityNotification.Announcement(progressLabel(index)).post()
            case .finished:
                AccessibilityNotification.Announcement("Docker update results are ready.").post()
            case .staleReview:
                AccessibilityNotification.Announcement("Docker changed. Close and review again.").post()
            case .review:
                break
            }
        }
    }

    private var review: some View {
        Group {
            Section {
                Label("Updating containers can interrupt their services.", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(Color.mochaWarning)
                Text("If the app closes during an update, verify the results in Unraid’s WebGUI before trying again.")
                if batch.snapshot.isPartial {
                    Text("Some container details are unavailable. This review can only include containers shown here.")
                }
            }
            .listRowBackground(Color.mochaSurface)
            Section("Containers to Update") {
                ForEach(batch.targets) { container in
                    row(container, status: container.state.rawValue, color: container.state.statusColor)
                }
            }
            .listRowBackground(Color.mochaSurface)
        }
    }

    @ViewBuilder
    private var exclusions: some View {
        if !batch.exclusions.isEmpty {
            Section("Excluded") {
                ForEach(batch.exclusions, id: \.container.id) { exclusion in
                    row(exclusion.container, status: exclusion.reason, color: .mochaWarning)
                }
            }
            .listRowBackground(Color.mochaSurface)
        }
    }

    private var results: some View {
        Section("Results") {
            ForEach(batch.targets.indices, id: \.self) { index in
                let result = batch.outcomes.indices.contains(index) ? batch.outcomes[index] : nil
                let summary = resultSummary(result)
                row(batch.targets[index], status: summary.status, color: summary.color, detail: summary.detail)
            }
            if let result = batch.outcomes.last {
                if result == .writePermissionRequired {
                    Text(dockerGrantInstructions(write: true))
                        .font(.footnote)
                }
                if result == .readPermissionRequired || result == .unconfirmed(.refreshDenied) {
                    Text(dockerGrantInstructions(write: false))
                        .font(.footnote)
                }
                if [.rejectedKey, .writePermissionRequired, .readPermissionRequired,
                    .unconfirmed(.refreshRejectedKey), .unconfirmed(.refreshDenied)].contains(result) {
                    Button("Connection Settings", action: openConnection)
                        .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
                }
            }
        }
        .listRowBackground(Color.mochaSurface)
    }

    private func row(_ container: DockerContainer, status: String, color: Color, detail: String? = nil) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(batch.displayName(for: container))
                .font(.headline)
            Text(status)
                .foregroundStyle(color)
            if let detail {
                Text(detail)
                    .font(.footnote)
            }
        }
        .fixedSize(horizontal: false, vertical: true)
        .accessibilityElement(children: .combine)
    }

    private func progressLabel(_ index: Int) -> String {
        "Updating \(batch.displayName(for: batch.targets[index])) · \(index + 1) of \(batch.targets.count)"
    }

    private func resultSummary(_ result: DockerActionActivity.Result?) -> (status: String, color: Color, detail: String?) {
        switch result {
        case nil:
            return ("Not attempted", .secondary, "The batch stopped before reaching this container.")
        case .confirmed:
            return ("Updated", .mochaGreen, nil)
        case .changedBeforeDispatch:
            return ("Skipped", .mochaWarning, "The container changed or was missing from the refreshed inventory.")
        case .preflightFailed:
            return ("Failed", .mochaWarning, "Container refresh failed. Refresh Docker before trying again.")
        case .rejectedKey:
            return ("Failed", .mochaWarning, "Unraid rejected the saved API key. Check Connection Settings.")
        case .readPermissionRequired:
            return ("Failed", .mochaWarning, "Docker read permission is required to check the container.")
        case .writePermissionRequired:
            return ("Failed", .mochaWarning, "Docker write permission is required to update the container.")
        case let .unconfirmed(observation):
            let instruction = "Verify the update in Unraid’s WebGUI, then use Confirm WebGUI Check in container details."
            let reason = switch observation {
            case .refreshFailed: "Container refresh failed."
            case .refreshRejectedKey: "Unraid rejected the API key during refresh."
            case .refreshDenied: "Docker read permission is required to refresh."
            case .targetMissing: "The refreshed inventory did not contain a matching container."
            case .found: "The refreshed inventory did not verify the installed image."
            }
            return ("Unconfirmed", .mochaWarning, "\(reason) \(instruction)")
        }
    }
}

private struct DockerUpdateSheet: View {
    let activity: DockerActionActivity
    let done: () -> Void
    let openConnection: () -> Void

    var body: some View {
        List {
            Section {
                Text(activity.container.name)
                    .font(.headline)
                    .accessibilityAddTraits(.isHeader)
                DockerActivityContent(activity: activity, openConnection: openConnection)
            }
            .listRowBackground(Color.mochaSurface)
        }
        .foregroundStyle(Color.mochaText)
        .scrollContentBackground(.hidden)
        .background(Color.mochaBase)
        .navigationTitle("Update Container")
        .navigationBarTitleDisplayMode(.inline)
        .interactiveDismissDisabled(activity.phase.isPending)
        .toolbar {
            if !activity.phase.isPending {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done", action: done)
                }
            }
        }
    }
}

private struct DockerActivityContent: View {
    let activity: DockerActionActivity
    let openConnection: () -> Void

    var body: some View {
        Group {
            if let progressLabel {
                ProgressView {
                    Text(activity.action == .update ? progressLabel : "\(progressLabel) · \(activity.container.name)")
                }
                .accessibilityLabel(accessibilityProgressLabel(progressLabel))
            } else if case let .result(result) = activity.phase {
                resultContent(result)
            }
        }
        .onChange(of: activity.phase) {
            if let progressLabel {
                AccessibilityNotification.Announcement(accessibilityProgressLabel(progressLabel)).post()
            } else if case let .result(result) = activity.phase {
                AccessibilityNotification.Announcement(resultMessage(result)).post()
            }
        }
    }

    @ViewBuilder
    private func resultContent(_ result: DockerActionActivity.Result) -> some View {
        Label(resultMessage(result), systemImage: resultIcon(result))
            .foregroundStyle(isConfirmed(result) ? Color.mochaGreen : Color.mochaWarning)
        if result == .writePermissionRequired {
            Text(dockerGrantInstructions(write: true))
                .font(.footnote)
        }
        if result == .readPermissionRequired || result == .unconfirmed(.refreshDenied) {
            Text(dockerGrantInstructions(write: false))
                .font(.footnote)
        }
        if [.rejectedKey, .writePermissionRequired, .readPermissionRequired,
            .unconfirmed(.refreshRejectedKey), .unconfirmed(.refreshDenied)].contains(result) {
            Button("Connection Settings", action: openConnection)
                .buttonStyle(ActionButtonStyle(symbol: "gearshape"))
        }
    }

    private var progressLabel: String? {
        switch activity.phase {
        case .checkingContainer: "Checking container"
        case .writing: writingLabel
        case .checkingResult: "Checking result"
        case .result: nil
        }
    }

    private func accessibilityProgressLabel(_ phase: String) -> String {
        "\(activity.action.rawValue) \(activity.container.name). \(phase)"
    }

    private var writingLabel: String {
        switch activity.action {
        case .start: "Starting"
        case .stop: "Stopping"
        case .update: "Updating"
        }
    }

    private func isConfirmed(_ result: DockerActionActivity.Result) -> Bool {
        if case .confirmed = result { return true }
        return false
    }

    private func resultIcon(_ result: DockerActionActivity.Result) -> String {
        isConfirmed(result) ? "checkmark.circle" : "exclamationmark.triangle"
    }

    private func resultMessage(_ result: DockerActionActivity.Result) -> String {
        let action = activity.action.rawValue
        let name = activity.container.name
        switch result {
        case .changedBeforeDispatch:
            return "\(action) request canceled. The container or inventory changed. Review the current details."
        case .preflightFailed:
            return "\(action) request canceled. Container refresh failed."
        case .rejectedKey:
            return "Unraid rejected the saved API key."
        case .readPermissionRequired:
            return "Docker read permission is required to check \(name) before requesting \(action.lowercased())."
        case .writePermissionRequired:
            return "Docker write permission is required to request \(action.lowercased()) for \(name)."
        case let .confirmed(state):
            if activity.action == .update {
                if state != activity.container.state {
                    return "Image updated for \(name). Container state changed from \(activity.container.state.rawValue) to \(state.rawValue)."
                }
                return "Image updated for \(name). Container state is \(state.rawValue)."
            }
            return "\(name) is \(state.rawValue.lowercased())."
        case let .unconfirmed(observation):
            let prefix = "\(action) for \(name) couldn’t be confirmed."
            switch observation {
            case .refreshFailed: return "\(prefix) Container refresh failed."
            case .refreshRejectedKey: return "\(prefix) Unraid rejected the saved API key during refresh."
            case .refreshDenied: return "\(prefix) Docker read permission is required to refresh."
            case .targetMissing: return "\(prefix) The refreshed inventory has no matching container."
            case let .found(state, update, replacement):
                let subject = replacement ? "A container with the same name" : "The refreshed container"
                return "\(prefix) \(subject) shows \(state.rawValue) with update status \(update.rawValue)."
            }
        }
    }
}

private func dockerGrantInstructions(write: Bool) -> String {
    let grant = write ? "Docker write access (DOCKER:UPDATE_ANY)" : "Docker read access (DOCKER:READ_ANY)"
    return "In Unraid, open Settings → Management Access → API Keys. Create a key with \(grant) and your existing permissions, including Docker, Array, and Vars read access. Enter it under New API key and tap Save connection."
}

private extension DockerContainer.State {
    var statusColor: Color {
        switch self {
        case .running: .mochaGreen
        case .stopped: .mochaRed
        case .paused: .mochaWarning
        case .unknown: .mochaText
        }
    }
}

private struct DockerStatusColumns: Layout {
    // Keep the columns aligned across rows and reserve more room for the update label.
    private let shares: [CGFloat] = [0.27, 0.46, 0.27]

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width: CGFloat
        if let proposedWidth = proposal.width, proposedWidth.isFinite {
            width = proposedWidth
        } else {
            width = zip(subviews, shares).map { view, share in
                view.sizeThatFits(.unspecified).width / share
            }.max() ?? 0
        }
        let height = zip(subviews, shares).map { view, share in
            view.sizeThatFits(ProposedViewSize(width: width * share, height: nil)).height
        }.max() ?? 0
        return CGSize(width: width, height: height)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX
        for (view, share) in zip(subviews, shares) {
            let width = bounds.width * share
            view.place(at: CGPoint(x: x, y: bounds.minY), anchor: .topLeading,
                       proposal: ProposedViewSize(width: width, height: nil))
            x += width
        }
    }
}

private struct DockerIconView: View {
    let url: URL?
    let generation: UUID
    let state: FunraidState
    @State private var image: CGImage?

    var body: some View {
        Group {
            if let image, state.generation == generation {
                Image(decorative: image, scale: 1)
                    .resizable()
                    .scaledToFit()
            } else {
                Image(systemName: "shippingbox")
                    .foregroundStyle(Color.mochaAccent)
            }
        }
        .frame(width: 34, height: 34)
        .accessibilityHidden(true)
        .task(id: generation) {
            image = nil
            guard state.generation == generation, let url, let origin = state.profile?.origin else { return }
            let loaded = await state.dockerIcons.image(from: url, serverOrigin: origin)
            if state.generation == generation, !Task.isCancelled { image = loaded }
        }
    }
}

@MainActor
final class DockerIconLoader {
    let cache = NSCache<NSURL, CGImage>()
    private let session: URLSession
    private var generation = UUID()
    private var downloads: [URL: Task<CGImage?, Never>] = [:]
    private var activeDownloads = 0
    private var waiting: [CheckedContinuation<Void, Never>] = []

    init(configuration: URLSessionConfiguration = .ephemeral) {
        configuration.httpShouldSetCookies = false
        configuration.httpCookieStorage = nil
        configuration.urlCredentialStorage = nil
        configuration.urlCache = nil
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        configuration.timeoutIntervalForRequest = 15
        configuration.timeoutIntervalForResource = 15
        session = URLSession(configuration: configuration)
        cache.countLimit = 64
        cache.totalCostLimit = 4 * 1024 * 1024
    }

    func image(from url: URL, serverOrigin: URL) async -> CGImage? {
        guard !Task.isCancelled, DockerContainer.permitsIconURL(url, serverOrigin: serverOrigin) else { return nil }
        if let cached = cache.object(forKey: url as NSURL) { return cached }
        if let download = downloads[url] { return await download.value }

        let requestedGeneration = generation
        let download = Task<CGImage?, Never> {
            defer {
                if generation == requestedGeneration { downloads[url] = nil }
            }
            guard await acquireSlot(for: requestedGeneration) else { return nil }
            defer { releaseSlot(for: requestedGeneration) }

            let image = await Self.download(url, from: serverOrigin, using: session)
            guard let image, generation == requestedGeneration, !Task.isCancelled else { return nil }
            cache.setObject(image, forKey: url as NSURL, cost: image.bytesPerRow * image.height)
            return image
        }
        downloads[url] = download
        return await download.value
    }

    func reset() {
        generation = UUID()
        cache.removeAllObjects()
        for download in downloads.values { download.cancel() }
        downloads.removeAll()
        activeDownloads = 0
        for waiter in waiting { waiter.resume() }
        waiting.removeAll()
    }

    private func acquireSlot(for requestedGeneration: UUID) async -> Bool {
        guard generation == requestedGeneration, !Task.isCancelled else { return false }
        if activeDownloads < 4 {
            activeDownloads += 1
            return true
        }
        await withCheckedContinuation { waiting.append($0) }
        return generation == requestedGeneration && !Task.isCancelled
    }

    private func releaseSlot(for requestedGeneration: UUID) {
        guard generation == requestedGeneration else { return }
        if waiting.isEmpty {
            activeDownloads -= 1
        } else {
            waiting.removeFirst().resume()
        }
    }

    private nonisolated static func download(_ url: URL, from origin: URL, using session: URLSession) async -> CGImage? {
        let byteLimit = 2 * 1024 * 1024
        let delegate = DockerIconRedirects(serverOrigin: origin)
        do {
            let (bytes, response) = try await session.bytes(for: URLRequest(url: url), delegate: delegate)
            defer { bytes.task.cancel() }
            guard let response = response as? HTTPURLResponse,
                  (200..<300).contains(response.statusCode),
                  response.expectedContentLength <= byteLimit else { return nil }

            var data = Data()
            if response.expectedContentLength > 0 {
                data.reserveCapacity(Int(response.expectedContentLength))
            }
            for try await byte in bytes {
                guard data.count < byteLimit else { return nil }
                data.append(byte)
            }
            try Task.checkCancellation()
            guard let source = CGImageSourceCreateWithData(data as CFData, nil) else { return nil }
            let options = [
                kCGImageSourceCreateThumbnailFromImageAlways: true,
                kCGImageSourceCreateThumbnailWithTransform: true,
                kCGImageSourceThumbnailMaxPixelSize: 128
            ] as CFDictionary
            return CGImageSourceCreateThumbnailAtIndex(source, 0, options)
        } catch {
            return nil
        }
    }
}

final class DockerIconRedirects: NSObject, URLSessionTaskDelegate {
    private let serverOrigin: URL
    private let redirects = Mutex(0)

    init(serverOrigin: URL) {
        self.serverOrigin = serverOrigin
    }

    func redirectRequest(_ proposed: URLRequest) -> URLRequest? {
        guard let url = proposed.url, DockerContainer.permitsIconURL(url, serverOrigin: serverOrigin) else { return nil }
        return redirects.withLock { count in
            guard count < 3 else { return nil }
            count += 1
            return URLRequest(url: url)
        }
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, willPerformHTTPRedirection response: HTTPURLResponse,
        newRequest request: URLRequest, completionHandler: @escaping @Sendable (URLRequest?) -> Void
    ) {
        completionHandler(redirectRequest(request))
    }

    func urlSession(
        _ session: URLSession, task: URLSessionTask, didReceive challenge: URLAuthenticationChallenge,
        completionHandler: @escaping @Sendable (URLSession.AuthChallengeDisposition, URLCredential?) -> Void
    ) {
        let disposition: URLSession.AuthChallengeDisposition =
            challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust
            ? .performDefaultHandling : .cancelAuthenticationChallenge
        completionHandler(disposition, nil)
    }
}
