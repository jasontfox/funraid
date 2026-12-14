import Foundation
import MessageUI
import Observation
import SwiftUI
import UIKit

struct DiagnosticReviewSession: Identifiable, Equatable, Sendable {
    let id = UUID()
    let report: DiagnosticReport
    let generation: UUID
}

@MainActor
struct DiagnosticHandoff {
    let canSendMail: () -> Bool
    let copy: (String) -> Void
    let openURL: (URL, @escaping @MainActor (Bool) -> Void) -> Void
}

enum DiagnosticComposerOutcome: Sendable {
    case cancelled, saved, sent, failed
}

@MainActor
@Observable
final class DiagnosticReviewModel {
    let session: DiagnosticReviewSession
    private let currentGeneration: @MainActor () -> UUID
    private let handoff: DiagnosticHandoff
    private(set) var status: String? {
        didSet {
            if status != nil { statusRevision += 1 }
        }
    }
    private(set) var statusRevision = 0
    private(set) var composerReport: DiagnosticReport?
    private(set) var canCompose: Bool

    var isCurrent: Bool { session.generation == currentGeneration() }

    init(
        session: DiagnosticReviewSession,
        currentGeneration: @escaping @MainActor () -> UUID,
        handoff: DiagnosticHandoff
    ) {
        self.session = session
        self.currentGeneration = currentGeneration
        self.handoff = handoff
        canCompose = handoff.canSendMail()
    }

    func copyReport() {
        guard isCurrent else { return }
        handoff.copy(session.report.body)
        status = "Report copied."
    }

    func copyAddress() {
        guard isCurrent else { return }
        handoff.copy(session.report.recipient)
        status = "Address copied."
    }

    func refreshMailAvailability() {
        canCompose = handoff.canSendMail()
    }

    func compose() {
        guard isCurrent, composerReport == nil else { return }
        refreshMailAvailability()
        guard canCompose, isCurrent else { return }
        status = nil
        composerReport = session.report
    }

    func openEmailApp() {
        let report = session.report
        var components = URLComponents()
        components.scheme = "mailto"
        components.path = report.recipient
        components.queryItems = [URLQueryItem(name: "subject", value: report.subject)]
        guard let url = components.url, isCurrent else { return }
        status = nil
        handoff.openURL(url) { [weak self] accepted in
            guard let self, isCurrent, !accepted else { return }
            status = "Couldn’t open an email app. Copy the report and address to send it from your email app."
        }
    }

    func finishComposer(_ outcome: DiagnosticComposerOutcome) {
        let wasPresented = composerReport != nil
        composerReport = nil
        guard wasPresented, isCurrent else { return }
        switch outcome {
        case .cancelled: status = nil
        case .saved: status = "Draft saved."
        case .sent: status = "Message queued for sending."
        case .failed: status = "Couldn’t prepare the email. You can copy the report and address."
        }
    }
}

@MainActor
struct DiagnosticsRoot: View {
    let state: FunraidState
    @State private var session: DiagnosticReviewSession?

    init(state: FunraidState) {
        self.state = state
    }

    var body: some View {
        NavigationStack {
            Group {
                if state.isLoadingProfile {
                    ProgressView("Loading connection")
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                        .background(Color.mochaBase)
                } else if state.profile == nil {
                    ConnectionView(state: state)
                } else {
                    DashboardView(state: state)
                }
            }
            .navigationTitle("Funraid")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .principal) { FunraidTitle() }
                if !state.isLoadingProfile {
                    ToolbarItem(placement: .topBarLeading) {
                        Button("Diagnostics", action: showReview)
                            .accessibilityLabel("Diagnostics")
                    }
                }
            }
            .toolbarBackground(Color.mochaBase, for: .navigationBar)
        }
        .safeAreaInset(edge: .bottom, spacing: 0) {
            if state.hasDiagnosticFailures {
                Button(action: showReview) {
                    Text("Report error")
                        .padding(.horizontal, 16)
                        .padding(.vertical, 12)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .foregroundStyle(Color.mochaAccent)
                .background(Color.mochaSurface)
                .accessibilityLabel("Report error")
            }
        }
        .sheet(item: $session) { session in
            DiagnosticReviewPresentation(state: state, session: session)
        }
        .tint(Color.mochaAccent)
        .preferredColorScheme(.dark)
        .task { await state.start() }
    }

    private func showReview() {
        session = DiagnosticReviewSession(report: state.makeDiagnosticReport(), generation: state.generation)
    }
}

@MainActor
private struct DiagnosticReviewPresentation: View {
    let state: FunraidState
    let session: DiagnosticReviewSession
    @Environment(\.openURL) private var openURL

    var body: some View {
        DiagnosticReviewView(model: DiagnosticReviewModel(
            session: session,
            currentGeneration: { state.generation },
            handoff: DiagnosticHandoff(
                canSendMail: { MFMailComposeViewController.canSendMail() },
                copy: { UIPasteboard.general.string = $0 },
                openURL: { url, completion in
                    openURL(url) { accepted in
                        Task { @MainActor in completion(accepted) }
                    }
                }
            )
        ))
    }
}

@MainActor
private struct DiagnosticReviewView: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.scenePhase) private var scenePhase
    @State private var model: DiagnosticReviewModel
    @State private var waitsForComposerDismissal = false

    init(model: DiagnosticReviewModel) {
        _model = State(initialValue: model)
    }

    var body: some View {
        NavigationStack {
            ScrollView {
                VStack(alignment: .leading, spacing: 16) {
                    Text("To: \(model.session.report.recipient)")
                        .textSelection(.enabled)
                    Text(model.session.report.body)
                        .font(.system(.body, design: .monospaced))
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding()
                        .background(Color.mochaSurface, in: RoundedRectangle(cornerRadius: 12))

                    VStack(alignment: .leading, spacing: 12) {
                        Button("Copy report", action: model.copyReport)
                            .accessibilityLabel("Copy report")
                        Button("Copy address", action: model.copyAddress)
                            .accessibilityLabel("Copy address")
                        if model.canCompose {
                            Button("Compose email") {
                                model.compose()
                                waitsForComposerDismissal = model.composerReport != nil
                            }
                            .accessibilityLabel("Compose email")
                        } else {
                            Button("Open email app", action: model.openEmailApp)
                                .accessibilityLabel("Open email app")
                        }
                    }
                    .buttonStyle(.bordered)

                    if let status = model.status {
                        Text(status)
                    }
                }
                .foregroundStyle(Color.mochaText)
                .padding()
            }
            .background(Color.mochaBase)
            .navigationTitle("Diagnostics")
            .navigationBarTitleDisplayMode(.inline)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .accessibilityLabel("Cancel")
                }
            }
            .toolbarBackground(Color.mochaBase, for: .navigationBar)
        }
        .onChange(of: model.statusRevision) { _, _ in
            guard let status = model.status, model.isCurrent else { return }
            AccessibilityNotification.Announcement(status).post()
        }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { model.refreshMailAvailability() }
        }
        .onChange(of: model.isCurrent, initial: true) { _, _ in
            dismissIfInvalid()
        }
        .sheet(isPresented: Binding(
            get: { model.composerReport != nil },
            set: { if !$0 { model.finishComposer(.cancelled) } }
        ), onDismiss: {
            waitsForComposerDismissal = false
            dismissIfInvalid()
        }) {
            if let report = model.composerReport {
                DiagnosticMailComposer(report: report, model: model)
                    .ignoresSafeArea()
                    .interactiveDismissDisabled()
            }
        }
    }

    private func dismissIfInvalid() {
        if !model.isCurrent && !waitsForComposerDismissal {
            dismiss()
        }
    }
}

@MainActor
private struct DiagnosticMailComposer: UIViewControllerRepresentable {
    let report: DiagnosticReport
    let model: DiagnosticReviewModel

    func makeCoordinator() -> Coordinator { Coordinator(finish: model.finishComposer) }

    func makeUIViewController(context: Context) -> UIViewController {
        guard MFMailComposeViewController.canSendMail(), model.isCurrent else {
            Task { @MainActor in
                model.refreshMailAvailability()
                model.finishComposer(.cancelled)
            }
            return UIViewController()
        }
        let controller = MFMailComposeViewController()
        controller.mailComposeDelegate = context.coordinator
        controller.setToRecipients([report.recipient])
        controller.setSubject(report.subject)
        controller.setMessageBody(report.body, isHTML: false)
        return controller
    }

    func updateUIViewController(_ uiViewController: UIViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, @MainActor MFMailComposeViewControllerDelegate {
        let finish: @MainActor (DiagnosticComposerOutcome) -> Void

        init(finish: @escaping @MainActor (DiagnosticComposerOutcome) -> Void) {
            self.finish = finish
        }

        func mailComposeController(
            _ controller: MFMailComposeViewController,
            didFinishWith result: MFMailComposeResult,
            error: (any Error)?
        ) {
            switch result {
            case .cancelled: finish(.cancelled)
            case .saved: finish(.saved)
            case .sent: finish(.sent)
            case .failed: finish(.failed)
            @unknown default: finish(.failed)
            }
        }
    }
}
