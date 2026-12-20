import SwiftUI

struct UpdateMenu: View {
    @ObservedObject var checker: UpdateChecker

    var body: some View {
        if let version = checker.availableVersion {
            ReleaseLink(version: version)
        }
        Button(checker.status == .checking ? "Checking for Updates…" : "Check for Updates…") {
            Task { await checker.check() }
        }
        .disabled(checker.status == .checking)
        if checker.status == .current { Text("LiveScriber \(checker.installed) is up to date") }
        if checker.status == .failed { Text("Couldn’t check for updates. Try again later.") }
        Toggle("Check Automatically Every Day", isOn: $checker.automatic)
    }
}

struct UpdateBanner: View {
    @ObservedObject var checker: UpdateChecker
    @AppStorage("dismissedRelease") private var dismissed = ""

    var body: some View {
        if let version = checker.availableVersion, version != dismissed {
            HStack {
                ReleaseLink(version: version)
                Spacer()
                Button("Dismiss") { dismissed = version }
            }
            .padding(10)
            .background(.bar)
        }
    }
}

private struct ReleaseLink: View {
    let version: String

    var body: some View {
        Link(destination: URL(string: "https://github.com/sameeraman/LiveScriber/releases/tag/v\(version)")!) {
            Label("LiveScriber \(version) available — View Release", systemImage: "arrow.down.circle")
        }
    }
}
