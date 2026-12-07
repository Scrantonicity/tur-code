import Foundation
import os
import TurCore

/// Whatever answers an `AssistantRequest`. The answer is the JSON that fits the request's schema; nothing is checked here.
protocol AssistantEngine: Sendable {
    func run(_ request: AssistantRequest) async throws -> Data
}

enum EngineError: Error, Equatable {
    case notInstalled, notSignedIn, timedOut, failed(String), overDailyLimit
    case switchedOff                  // the assistant is off in the settings
    case noFolder                     // the empty folder the program runs in could not be made

    /// The run got as far as the model. Such a run is counted against the day's cap whether it answered or not,
    /// so trying again and again cannot pass the cap.
    var reachedModel: Bool {
        switch self {
        case .timedOut, .failed: true
        case .notInstalled, .notSignedIn, .overDailyLimit, .switchedOff, .noFolder: false
        }
    }

    /// The outcome in one word, for the trace. Never what the program said: that can hold the user's text.
    var word: String {
        switch self {
        case .notInstalled: "notInstalled"
        case .notSignedIn: "notSignedIn"
        case .timedOut: "timedOut"
        case .failed: "failed"
        case .overDailyLimit: "overDailyLimit"
        case .switchedOff: "switchedOff"
        case .noFolder: "noFolder"
        }
    }
}

/// The Claude Code program on the user's Mac, run without a window on the login the user already has (R16).
/// The model gets no tool, no connector, no settings and no session; the request goes in on standard input.
struct ClaudeCLI: AssistantEngine {
    let path: URL
    let model: String                 // "haiku" or "sonnet"
    var limit: TimeInterval = 60

    init(path: URL, model: String, limit: TimeInterval = 60) {
        self.path = path
        self.model = model
        self.limit = limit
    }

    /// The programs that are out, each with the folder it runs in.
    private static let out = OSAllocatedUnfairLock(initialState: [Int32: URL]())

    /// tur is quitting: every program still out is ended, and its folder removed.
    static func stopAll() {
        for (pid, folder) in out.withLock({ $0 }) {
            kill(pid, SIGKILL)
            try? FileManager.default.removeItem(at: folder)
        }
    }

    /// At launch: the folders of runs that were still out when tur was killed (the watchdog, a rebuild).
    static func sweep() {
        let temp = FileManager.default.temporaryDirectory
        for name in (try? FileManager.default.contentsOfDirectory(atPath: temp.path)) ?? [] where name.hasPrefix("tur-ask-") {
            try? FileManager.default.removeItem(at: temp.appendingPathComponent(name))
        }
    }

    static func find() -> URL? {
        [NSHomeDirectory() + "/.local/bin/claude", "/opt/homebrew/bin/claude", "/usr/local/bin/claude"]
            .first(where: FileManager.default.isExecutableFile(atPath:)).map(URL.init(fileURLWithPath:))
    }

    /// The program is waited for on a thread of its own, so neither the main actor nor Swift's own threads stand still.
    func run(_ request: AssistantRequest) async throws -> Data {
        try await withCheckedThrowingContinuation { done in
            DispatchQueue.global(qos: .userInitiated).async { done.resume(with: Result { try call(request) }) }
        }
    }

    private func call(_ request: AssistantRequest) throws -> Data {
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("tur-ask-\(UUID().uuidString)")
        do { try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true) } catch { throw EngineError.noFolder }
        defer { try? FileManager.default.removeItem(at: folder) }

        let process = Process(), input = Pipe(), output = Pipe()
        process.executableURL = path
        process.arguments = ["-p", "--setting-sources", "", "--model", model, "--output-format", "json", "--json-schema", request.schema,
                             "--tools", "", "--strict-mcp-config", "--no-session-persistence", "--system-prompt", request.system]
        process.environment = ["HOME": NSHomeDirectory(), "USER": NSUserName(), "PATH": RunBudget.path(forProgramAt: path.path)]
        process.currentDirectoryURL = folder
        process.standardInput = input
        process.standardOutput = output
        process.standardError = FileHandle.nullDevice
        signal(SIGPIPE, SIG_IGN)                  // a program that leaves before reading must fail the write, not end tur
        do { try process.run() } catch { throw EngineError.notInstalled }

        // ponytail: only the program itself is ended. A child of its own that kept the output open would hold the
        // read below past the limit; it starts none without tools. If it ever does, end its whole process group.
        let pid = process.processIdentifier
        Self.out.withLock { $0[pid] = folder }
        defer { Self.out.withLock { $0[pid] = nil } }
        let ended = OSAllocatedUnfairLock(initialState: false)      // tur ended the program at the limit
        let stop = DispatchWorkItem {
            ended.withLock { $0 = true }
            kill(pid, SIGKILL)
        }
        DispatchQueue.global().asyncAfter(deadline: .now() + limit, execute: stop)
        try? input.fileHandleForWriting.write(contentsOf: Data(request.prompt.utf8))
        try? input.fileHandleForWriting.close()
        let out = (try? output.fileHandleForReading.readToEnd()) ?? Data()
        process.waitUntilExit()
        stop.cancel()
        // A run timed out when tur ended it and it went by that signal. One that answered just as the limit passed
        // is an answer, and one that was slow to be read is not a timeout.
        if ended.withLock({ $0 }), process.terminationReason == .uncaughtSignal { throw EngineError.timedOut }
        // It never started (a script whose interpreter was not found): nothing was asked of a model, so it is not counted.
        if process.terminationReason == .exit, RunBudget.couldNotStart(status: process.terminationStatus, output: out) { throw EngineError.notInstalled }
        return try Self.answer(in: out)
    }

    /// The program's reply is one JSON object; the answer is its `structured_output`.
    static func answer(in out: Data) throws -> Data {
        let reply = (try? JSONSerialization.jsonObject(with: out)) as? [String: Any]
        let said = reply?["result"] as? String ?? String(decoding: out.prefix(400), as: UTF8.self)
        if reply == nil || reply?["is_error"] as? Bool == true {
            throw said.contains("Not logged in") ? EngineError.notSignedIn : EngineError.failed(said)
        }
        guard let answer = reply?["structured_output"], JSONSerialization.isValidJSONObject(answer),
              let data = try? JSONSerialization.data(withJSONObject: answer) else { throw EngineError.failed("no structured_output") }
        return data
    }
}

/// Stands in for Claude in the developer tools: fixed data, or a failure.
struct FakeEngine: AssistantEngine {
    var result: Result<Data, EngineError>

    func run(_ request: AssistantRequest) async throws -> Data { try result.get() }
}
