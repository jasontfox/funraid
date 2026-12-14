import Foundation
import XCTest
@testable import Funraid

@MainActor
final class DiagnosticsReviewTests: XCTestCase {
    func testSnapshotPreviewCopyAndComposeUseIdenticalText() throws {
        let fixture = HandoffFixture()
        var history = DiagnosticHistory()
        let instant = ContinuousClock.now
        history.record(.readDashboard, category: .timeout, at: instant)
        let session = fixture.session(for: history, at: instant)
        let model = fixture.model(for: session)

        history.record(.readDocker, category: .permissions, at: instant)
        XCTAssertNotEqual(fixture.session(for: history, at: instant).report.body, session.report.body)
        XCTAssertNotEqual(fixture.session(for: history, at: instant).id, session.id)
        XCTAssertEqual(model.session, session)
        XCTAssertTrue(fixture.copies.isEmpty)
        XCTAssertTrue(fixture.urls.isEmpty)
        XCTAssertNil(model.composerReport)
        XCTAssertNil(model.status)

        model.copyReport()
        XCTAssertEqual(fixture.copies, [model.session.report.body])
        XCTAssertEqual(model.status, "Report copied.")
        model.copyAddress()
        XCTAssertEqual(fixture.copies, [session.report.body, "funraid.dev@gmail.com"])
        XCTAssertEqual(model.status, "Address copied.")

        model.compose()
        let composer = try XCTUnwrap(model.composerReport)
        XCTAssertEqual(composer, model.session.report)
        XCTAssertEqual(composer.body, fixture.copies.first)
        XCTAssertTrue(fixture.urls.isEmpty)
    }

    func testGenerationInvalidatesEveryHandoff() {
        let fixture = HandoffFixture()
        let instant = ContinuousClock.now
        let history = DiagnosticHistory()
        let oldSession = fixture.session(for: history, at: instant)
        let review = fixture.model(for: oldSession)
        fixture.isMailAvailable = false
        review.openEmailApp()
        XCTAssertEqual(fixture.urls.count, 1)
        let mailCompletion = fixture.openCompletion

        fixture.isMailAvailable = true
        review.compose()
        XCTAssertEqual(review.composerReport, oldSession.report)

        fixture.generation = UUID()
        XCTAssertFalse(review.isCurrent)
        XCTAssertEqual(review.composerReport, oldSession.report)
        review.copyReport()
        review.copyAddress()
        review.openEmailApp()
        mailCompletion?(false)
        XCTAssertNil(review.status)
        review.finishComposer(.sent)
        XCTAssertNil(review.composerReport)
        XCTAssertNil(review.status)

        review.compose()
        XCTAssertNil(review.composerReport)
        XCTAssertTrue(fixture.copies.isEmpty)
        XCTAssertEqual(fixture.urls.count, 1)

        var newHistory = DiagnosticHistory()
        newHistory.record(.readShares, category: .permissions, at: instant)
        let newReview = fixture.model(for: fixture.session(for: newHistory, at: instant))
        XCTAssertTrue(newReview.isCurrent)
        XCTAssertNotEqual(review.session.report.body, newReview.session.report.body)
        newReview.copyReport()
        XCTAssertEqual(fixture.copies, [newReview.session.report.body])
        XCTAssertEqual(newReview.status, "Report copied.")
    }

    func testExternalFallbackAndComposerResults() throws {
        let fixture = HandoffFixture()
        let secrets = ["https://endpoint.example/private", "fixture-key", "192.0.2.42"]
        fixture.environment = .init(
            appVersion: secrets[0], appBuild: secrets[1],
            iOSVersion: .init(majorVersion: 26, minorVersion: 5, patchVersion: 0)
        )
        let instant = ContinuousClock.now
        var history = DiagnosticHistory()
        let category = try XCTUnwrap(DiagnosticCategory.classify(UnraidError.unsupportedVersion(secrets[2])))
        history.record(.readDashboard, category: category, at: instant)
        let model = fixture.model(for: fixture.session(for: history, at: instant))

        XCTAssertTrue(model.canCompose)
        fixture.isMailAvailable = false
        model.compose()
        XCTAssertFalse(model.canCompose)
        XCTAssertTrue(fixture.urls.isEmpty)
        XCTAssertNil(model.composerReport)

        model.openEmailApp()
        let url = try XCTUnwrap(fixture.urls.first)
        let components = try XCTUnwrap(URLComponents(url: url, resolvingAgainstBaseURL: false))
        XCTAssertEqual(components.scheme, "mailto")
        XCTAssertEqual(components.path, "funraid.dev@gmail.com")
        XCTAssertEqual(components.queryItems, [URLQueryItem(name: "subject", value: "Funraid diagnostics")])
        XCTAssertFalse(url.absoluteString.contains("body"))
        XCTAssertNil(model.status)

        fixture.openCompletion?(false)
        XCTAssertEqual(
            model.status,
            "Couldn’t open an email app. Copy the report and address to send it from your email app."
        )
        model.openEmailApp()
        fixture.openCompletion?(true)
        XCTAssertNil(model.status)
        model.copyReport()
        XCTAssertEqual(fixture.copies, [model.session.report.body])

        fixture.isMailAvailable = true
        let outcomes: [(DiagnosticComposerOutcome, String?)] = [
            (.cancelled, nil),
            (.saved, "Draft saved."),
            (.sent, "Message queued for sending."),
            (.failed, "Couldn’t prepare the email. You can copy the report and address.")
        ]
        for (outcome, status) in outcomes {
            model.compose()
            let composer = try XCTUnwrap(model.composerReport)
            XCTAssertEqual(composer, model.session.report)
            for secret in secrets {
                XCTAssertFalse(composer.body.contains(secret))
                XCTAssertFalse(composer.subject.contains(secret))
                XCTAssertFalse(url.absoluteString.contains(secret))
            }
            model.finishComposer(outcome)
            XCTAssertNil(model.composerReport)
            XCTAssertEqual(model.status, status)
        }
    }
}

@MainActor
private final class HandoffFixture {
    var generation = UUID()
    var isMailAvailable = true
    var environment = DiagnosticEnvironment(
        appVersion: "1.2.3", appBuild: "42",
        iOSVersion: .init(majorVersion: 26, minorVersion: 5, patchVersion: 0)
    )
    private(set) var copies: [String] = []
    private(set) var urls: [URL] = []
    private(set) var openCompletion: (@MainActor (Bool) -> Void)?

    func session(for history: DiagnosticHistory, at instant: ContinuousClock.Instant) -> DiagnosticReviewSession {
        DiagnosticReviewSession(report: history.makeReport(environment: environment, at: instant), generation: generation)
    }

    func model(for session: DiagnosticReviewSession) -> DiagnosticReviewModel {
        DiagnosticReviewModel(
            session: session,
            currentGeneration: { self.generation },
            handoff: DiagnosticHandoff(
                canSendMail: { self.isMailAvailable },
                copy: { self.copies.append($0) },
                openURL: { url, completion in
                    self.urls.append(url)
                    self.openCompletion = completion
                }
            )
        )
    }
}
