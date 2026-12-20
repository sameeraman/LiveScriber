import Foundation
import Combine

/// Release discovery only. The user always downloads and replaces the app themselves.
@MainActor
final class UpdateChecker: ObservableObject {
    struct Release: Decodable {
        struct Asset: Decodable { let name: String }
        let tag_name: String
        let draft: Bool
        let prerelease: Bool
        let assets: [Asset]

        var version: String? {
            guard !draft, !prerelease, assets.contains(where: { $0.name == "LiveScriber.zip" }),
                  tag_name.hasPrefix("v") else { return nil }
            let value = String(tag_name.dropFirst())
            return UpdateChecker.components(value) == nil ? nil : value
        }
    }

    enum Status: Equatable { case idle, checking, current, available, failed }
    @Published private(set) var status = Status.idle
    @Published private(set) var availableVersion: String?
    @Published var automatic: Bool {
        didSet {
            defaults.set(automatic, forKey: "automaticUpdateChecks")
            schedule()
        }
    }
    let installed: String
    private let defaults: UserDefaults
    private let fetch: () async throws -> Release
    private var timer: Task<Void, Never>?
    private static let interval: TimeInterval = 24 * 60 * 60

    init(installed: String = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? "",
         defaults: UserDefaults = .standard, fetch: (() async throws -> Release)? = nil) {
        self.installed = installed
        self.defaults = defaults
        self.fetch = fetch ?? { try await Self.latest() }
        automatic = defaults.object(forKey: "automaticUpdateChecks") as? Bool ?? true
        if let version = defaults.string(forKey: "latestStableVersion"), Self.newer(version, than: installed) {
            availableVersion = version
            status = .available
        }
    }

    deinit { timer?.cancel() }

    static func components(_ text: String) -> [Int]? {
        let parts = text.split(separator: ".", omittingEmptySubsequences: false)
        guard (2...3).contains(parts.count), parts.allSatisfy({ part in
            !part.isEmpty && part.allSatisfy { $0.isASCII && $0.isNumber } && Int(part) != nil
        }) else { return nil }
        return parts.compactMap { Int($0) } + (parts.count == 2 ? [0] : [])
    }

    static func newer(_ candidate: String, than installed: String) -> Bool {
        guard let next = components(candidate), let current = components(installed) else { return false }
        return current.lexicographicallyPrecedes(next)
    }

    private static func latest() async throws -> Release {
        let url = URL(string: "https://api.github.com/repos/sameeraman/LiveScriber/releases/latest")!
        var request = URLRequest(url: url, cachePolicy: .reloadIgnoringLocalCacheData, timeoutInterval: 15)
        request.setValue("LiveScriber", forHTTPHeaderField: "User-Agent")
        let (data, response) = try await URLSession.shared.data(for: request)
        guard (response as? HTTPURLResponse)?.statusCode == 200 else { throw URLError(.badServerResponse) }
        return try JSONDecoder().decode(Release.self, from: data)
    }

    func schedule() {
        timer?.cancel()
        guard automatic else { return }
        timer = Task { [weak self] in
            while !Task.isCancelled {
                guard let delay = self?.nextDelay else { return }
                if delay > 0 {
                    do { try await Task.sleep(for: .seconds(delay)) } catch { return }
                } else {
                    await self?.check()
                }
            }
        }
    }

    private var nextDelay: TimeInterval {
        if status == .checking { return 30 }
        guard let last = defaults.object(forKey: "lastUpdateAttempt") as? Date else { return 0 }
        return min(Self.interval, max(0, Self.interval + last.timeIntervalSinceNow))
    }

    func check() async {
        guard status != .checking else { return }
        status = .checking
        defaults.set(Date(), forKey: "lastUpdateAttempt")
        do {
            let release = try await fetch()
            guard let version = release.version, Self.components(installed) != nil else {
                throw URLError(.cannotParseResponse)
            }
            defaults.set(version, forKey: "latestStableVersion")
            availableVersion = Self.newer(version, than: installed) ? version : nil
            status = availableVersion == nil ? .current : .available
        } catch {
            status = .failed
        }
    }
}
