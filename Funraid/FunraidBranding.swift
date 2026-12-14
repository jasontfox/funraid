import SwiftUI

struct FunraidTitleToolbarItem: ToolbarContent {
    var body: some ToolbarContent {
        ToolbarItem(placement: .topBarLeading) { FunraidTitle() }
            .sharedBackgroundVisibility(.hidden)
    }
}

private struct FunraidTitle: View {
    @ScaledMetric(relativeTo: .title) private var scaledWordmarkSize = 29.0

    var body: some View {
        HStack(spacing: 10) {
            Image(decorative: "FunraidMark")
                .resizable()
                .scaledToFit()
                .frame(width: 40, height: 40)
                .clipShape(.rect(cornerRadius: 10))

            let fun = Text(verbatim: "Fun").fontWeight(.heavy).foregroundColor(.mochaAccent)
            let raid = Text(verbatim: "raid").fontWeight(.semibold).foregroundColor(.mochaText)
            Text("\(fun)\(raid)")
                .font(.system(size: min(scaledWordmarkSize, 34)))
                .tracking(-0.8)
                .lineLimit(1)
                .minimumScaleFactor(0.75)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Funraid")
        .accessibilityAddTraits(.isHeader)
    }
}

struct FunraidFooter: View {
    let showDiagnostics: (() -> Void)?

    private static let repository = URL(string: "https://github.com/jasontfox/funraid")!
    private let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    private let build = Bundle.main.object(forInfoDictionaryKey: "CFBundleVersion") as? String

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                if let version {
                    versionLabel(version).fixedSize(horizontal: true, vertical: false)
                    Text("·").accessibilityHidden(true)
                }
                repositoryLink.fixedSize(horizontal: true, vertical: false)
                if let showDiagnostics {
                    Text("·").accessibilityHidden(true)
                    diagnosticsButton(action: showDiagnostics).fixedSize(horizontal: true, vertical: false)
                }
            }

            VStack(spacing: 0) {
                if let version {
                    versionLabel(version)
                }
                repositoryLink
                if let showDiagnostics {
                    diagnosticsButton(action: showDiagnostics)
                }
            }
        }
        .buttonStyle(.plain)
        .font(.footnote)
        .foregroundStyle(Color.mochaText.opacity(0.75))
        .frame(maxWidth: .infinity)
        .listRowBackground(Color.clear)
        .listRowSeparator(.hidden)
    }

    private func diagnosticsButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text("Diagnostics")
                .fontWeight(.semibold)
                .foregroundStyle(Color.mochaAccent)
                .padding(.horizontal, 6)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(.rect)
        }
    }

    private var repositoryLink: some View {
        Link(destination: Self.repository) {
            HStack(spacing: 4) {
                Text("GitHub")
                    .fontWeight(.semibold)
                Image(systemName: "arrow.up.right")
                    .font(.caption2.weight(.semibold))
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.mochaAccent)
            .padding(.horizontal, 6)
            .frame(minHeight: 44)
            .contentShape(.rect)
        }
        .accessibilityLabel("Funraid on GitHub")
    }

    private func versionLabel(_ version: String) -> some View {
        Group {
            if let build {
                Text("Version \(version) (\(build))")
            } else {
                Text("Version \(version)")
            }
        }
        .monospacedDigit()
        .multilineTextAlignment(.center)
    }
}
