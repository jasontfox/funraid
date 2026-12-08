import SwiftUI

struct DiskStatusPresentation: Equatable {
    let title: String
    let color: Color

    init(_ status: String?, unavailable: String = "Unavailable") {
        (title, color) = switch status {
        case "DISK_OK": ("Normal", .mochaGreen)
        case "DISK_NP": ("Not present", .mochaText)
        case "DISK_NP_MISSING": (DiskIssue.Condition.missing.rawValue, .mochaRed)
        case "DISK_DSBL": (DiskIssue.Condition.disabled.rawValue, .mochaRed)
        case "DISK_NP_DSBL": (DiskIssue.Condition.missingAndDisabled.rawValue, .mochaRed)
        case "DISK_DSBL_NEW": ("Disabled replacement", .mochaRed)
        case "DISK_WRONG": ("Wrong drive", .mochaRed)
        case "DISK_INVALID": ("Invalid", .mochaWarning)
        case "DISK_NEW": ("New drive", .mochaWarning)
        default: (UnraidClient.nonEmpty(status) ?? unavailable, .mochaText)
        }
    }
}

struct DiskStatusText: View {
    private let presentation: DiskStatusPresentation

    init(_ status: String?, unavailable: String = "Unavailable") {
        presentation = DiskStatusPresentation(status, unavailable: unavailable)
    }

    var body: some View {
        Text(presentation.title).foregroundStyle(presentation.color)
    }
}
