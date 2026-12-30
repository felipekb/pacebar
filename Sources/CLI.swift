import Darwin
import Foundation

struct UsageClient: Sendable {
    let provider: Provider
    var timeout: TimeInterval = 18
    var home = FileManager.default.homeDirectoryForCurrentUser

    private var binDirectories: [String] {
        [home.appendingPathComponent(".local/bin").path, "/opt/homebrew/bin", "/usr/local/bin", "/usr/bin", "/bin"]
    }

    private var arguments: [String] {
        switch provider {
        case .codex: ["app-server", "--stdio"]
        case .claude:
            [
                "--print", "--input-format", "stream-json", "--output-format", "stream-json",
                "--verbose", "--no-session-persistence", "--safe-mode", "--strict-mcp-config",
                "--no-chrome", "--tools", "",
            ]
        }
    }

    private var initialize: String {
        switch provider {
        case .codex:
            #"{"jsonrpc":"2.0","id":1,"method":"initialize","params":{"clientInfo":{"name":"pacebar","version":"1.0"}}}"#
        case .claude: #"{"type":"control_request","request_id":"init","request":{"subtype":"initialize"}}"#
        }
    }

    private var request: String {
        switch provider {
        case .codex:
            #"{"jsonrpc":"2.0","method":"initialized"}"# + "\n"
                + #"{"jsonrpc":"2.0","id":2,"method":"account/rateLimits/read","params":{}}"#
        case .claude:
            #"{"type":"control_request","request_id":"limits","request":{"subtype":"get_usage","skip_behaviors":true}}"#
        }
    }

    func fetch() throws -> Reading {
        guard
            let path = binDirectories.map({ $0 + "/" + provider.rawValue })
                .first(where: { FileManager.default.isExecutableFile(atPath: $0) })
        else { throw UsageError.missing }

        let process = Process()
        process.executableURL = URL(fileURLWithPath: path)
        process.currentDirectoryURL = home
        process.arguments = arguments
        var environment = ProcessInfo.processInfo.environment
        environment["PATH"] = binDirectories.joined(separator: ":")
        environment["DISABLE_AUTOUPDATER"] = "1"
        environment["DISABLE_TELEMETRY"] = "1"
        environment["DISABLE_ERROR_REPORTING"] = "1"
        process.environment = environment
        let input = Pipe()
        let output = Pipe()
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        let finished = DispatchSemaphore(value: 0)
        process.terminationHandler = { _ in finished.signal() }
        let writer = input.fileHandleForWriting
        let reader = output.fileHandleForReading
        // A CLI may exit between the handshake and the usage request.
        _ = fcntl(writer.fileDescriptor, F_SETNOSIGPIPE, 1)
        do { try process.run() } catch { throw UsageError.unavailable }
        defer {
            try? writer.close()
            try? reader.close()
            if finished.wait(timeout: .now() + 0.5) == .timedOut && process.isRunning {
                process.terminate()
                if finished.wait(timeout: .now() + 0.5) == .timedOut && process.isRunning {
                    kill(process.processIdentifier, SIGKILL)
                }
            }
        }

        var stream = LineReader(
            descriptor: reader.fileDescriptor,
            deadline: ProcessInfo.processInfo.systemUptime + timeout)
        func send(_ message: String) throws {
            do { try writer.write(contentsOf: Data((message + "\n").utf8)) } catch { throw UsageError.unavailable }
        }
        try send(initialize)
        var initialized = false
        var claudeSignedOut = false
        while true {
            let line = try stream.next()
            guard let json = try? JSONSerialization.jsonObject(with: line) as? JSON else { continue }
            let isReady: Bool
            let payload: JSON?
            switch provider {
            case .codex:
                guard let id = json["id"] as? Int, id == 1 || id == 2 else { continue }
                if let error = json["error"] as? JSON {
                    throw UsageError.from(error["message"] as? String ?? "")
                }
                isReady = id == 1
                payload = json["result"] as? JSON
            case .claude:
                guard json["type"] as? String == "control_response", let response = json["response"] as? JSON,
                    let id = response["request_id"] as? String, id == "init" || id == "limits"
                else { continue }
                if response["subtype"] as? String == "error" {
                    throw UsageError.from(response["error"] as? String ?? "")
                }
                isReady = id == "init"
                payload = response["response"] as? JSON
                // A signed-out Claude CLI returns a successful get_usage with no limits.
                // An active subscription can also have tokenSource "none", and a valid
                // API or third-party account may not report plan limits at all.
                if isReady, let account = payload?["account"] as? JSON {
                    claudeSignedOut =
                        account["apiProvider"] as? String == "firstParty"
                        && account["tokenSource"] as? String == "none"
                        && (account["apiKeySource"] as? String ?? "none") == "none"
                        && account["subscriptionType"] as? String == nil
                } else if claudeSignedOut, payload?["rate_limits_available"] as? Bool == false,
                    payload?["subscription_type"] as? String == nil
                {
                    throw UsageError.signedOut
                }
            }
            if isReady {
                if !initialized {
                    try send(request)
                    initialized = true
                }
            } else if initialized, let payload {
                return try UsageDecoder.read(provider, payload: payload, at: Date())
            } else {
                throw UsageError.invalid
            }
        }
    }
}

private struct LineReader {
    let descriptor: Int32
    let deadline: TimeInterval
    var pending = Data()

    mutating func next() throws -> Data {
        while true {
            let seconds = deadline - ProcessInfo.processInfo.systemUptime
            guard seconds > 0 else { throw UsageError.timedOut }
            if let end = pending.firstIndex(of: 10) {
                let line = pending[..<end]
                pending.removeSubrange(...end)
                return line
            }
            guard pending.count < 4 * 1024 * 1024 else { throw UsageError.invalid }
            var event = pollfd(fd: descriptor, events: Int16(POLLIN), revents: 0)
            let ready = poll(&event, 1, Int32(ceil(seconds * 1000)))
            if ready == 0 { throw UsageError.timedOut }
            if ready < 0 && errno == EINTR { continue }
            guard ready > 0 else { throw UsageError.unavailable }
            var bytes = [UInt8](repeating: 0, count: 16384)
            let count = read(descriptor, &bytes, bytes.count)
            if count < 0 && errno == EINTR { continue }
            guard count > 0 else { throw UsageError.unavailable }
            pending.append(contentsOf: bytes.prefix(count))
        }
    }
}
