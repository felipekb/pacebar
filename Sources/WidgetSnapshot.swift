import Darwin
import Foundation

/// The only account data that crosses from the menu bar app to its extension.
struct WidgetBalance: Codable, Equatable, Sendable {
    let allowance: Allowance
    let observed: Date
    var lastKnown: Bool

    init(_ reading: Reading, lastKnown: Bool = false) {
        allowance = reading.primary
        observed = reading.observed
        self.lastKnown = lastKnown
    }

    var forecast: Forecast? {
        lastKnown ? nil : Forecast(allowance, at: observed)
    }

    var staleAt: Date { observed.addingTimeInterval(30 * 60) }
    var expiresAt: Date {
        min(allowance.reset ?? .distantFuture, observed.addingTimeInterval(24 * 3600))
    }

    func visible(at date: Date) -> Self? {
        guard date < expiresAt, observed <= date.addingTimeInterval(60),
            allowance.limit > 0, allowance.used >= 0
        else { return nil }
        var balance = self
        if date >= staleAt { balance.lastKnown = true }
        return balance
    }
}

struct WidgetSnapshot: Codable, Equatable, Sendable {
    static let kind = "PaceBarUsage"
    var codex: WidgetBalance?
    var claude: WidgetBalance?
    // Optional so snapshots from earlier versions remain readable.
    var setup: [Provider]?

    func needsSetup(_ provider: Provider) -> Bool {
        self[provider] == nil && setup?.contains(provider) == true
    }

    subscript(_ provider: Provider) -> WidgetBalance? {
        provider == .codex ? codex : claude
    }

    var balances: [WidgetBalance] { [codex, claude].compactMap { $0 } }
    var oldest: Date? { balances.map(\.observed).min() }

    func visible(at date: Date) -> Self {
        Self(codex: codex?.visible(at: date), claude: claude?.visible(at: date), setup: setup)
    }

    // Schedule the transitions up front: the menu bar app may have quit or gone to sleep.
    func entryDates(from now: Date) -> [Date] {
        var dates: Set<Date> = [now]
        for balance in visible(at: now).balances {
            if !balance.lastKnown, balance.staleAt < balance.expiresAt { dates.insert(balance.staleAt) }
            dates.insert(balance.expiresAt)
        }
        return dates.sorted()
    }
}

struct WidgetCache: Sendable {
    let file: URL

    // In a sandbox, even NSHomeDirectoryForUser points into the extension's own container.
    // Its entitlement allows reading exactly this one file in the account's Caches folder.
    static func local() throws -> Self {
        var entry = passwd()
        var result: UnsafeMutablePointer<passwd>?
        var buffer = [CChar](repeating: 0, count: 16_384)
        let home = try buffer.withUnsafeMutableBufferPointer { bytes -> String in
            guard getpwuid_r(getuid(), &entry, bytes.baseAddress!, bytes.count, &result) == 0,
                result != nil, let directory = entry.pw_dir
            else { throw CocoaError(.fileReadUnknown) }
            return String(cString: directory)
        }
        let path = "Library/Caches/local.pacebar.PaceBar/widget-v1.json"
        return Self(file: URL(fileURLWithPath: home, isDirectory: true).appendingPathComponent(path))
    }

    func read() throws -> WidgetSnapshot {
        try JSONDecoder().decode(WidgetSnapshot.self, from: Data(contentsOf: file))
    }

    func write(_ snapshot: WidgetSnapshot) throws {
        let directory = file.deletingLastPathComponent()
        let files = FileManager.default
        try files.createDirectory(
            at: directory, withIntermediateDirectories: true, attributes: [.posixPermissions: 0o700])
        let data = try JSONEncoder().encode(snapshot)
        let temporary = directory.appendingPathComponent(UUID().uuidString)
        guard files.createFile(atPath: temporary.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw CocoaError(.fileWriteUnknown)
        }
        // Atomically replace the previous snapshot, with owner-only access from the first read.
        if rename(temporary.path, file.path) != 0 {
            try? files.removeItem(at: temporary)
            throw CocoaError(.fileWriteUnknown)
        }
    }
}

enum WidgetDestination: Equatable, Sendable {
    case overview
    case detail(Provider)

    var url: URL {
        let root = URL(string: "pacebar://usage")!
        switch self {
        case .overview: return root
        case .detail(let provider): return root.appendingPathComponent(provider.rawValue)
        }
    }

    init?(url: URL) {
        if url == Self.overview.url {
            self = .overview
        } else if let provider = Provider.allCases.first(where: { Self.detail($0).url == url }) {
            self = .detail(provider)
        } else {
            return nil
        }
    }
}
