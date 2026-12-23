import Foundation

struct ShellResult: Sendable {
    var status: Int32
    var output: String

    var ok: Bool { status == 0 }

    var tailLines: [String] {
        output.split(separator: "\n", omittingEmptySubsequences: true)
            .suffix(24)
            .map(String.init)
    }

    var lastLine: String { tailLines.last ?? "" }
}

/// Runs command-line tools the way the installer needs them: never through
/// Terminal, always with an explicit environment, and (for the long builds)
/// streaming one line at a time to the UI.
enum Shell {
    static func environment(_ extra: [String: String] = [:]) -> [String: String] {
        var env = ProcessInfo.processInfo.environment
        let base = "/usr/bin:/bin:/usr/sbin:/sbin:/usr/local/bin:/opt/homebrew/bin"
        let existing = env["PATH"] ?? ""
        env["PATH"] = existing.isEmpty ? base : base + ":" + existing
        for (k, v) in extra { env[k] = v }
        return env
    }

    static func run(_ exe: String, _ args: [String], env extra: [String: String] = [:],
                    cwd: URL? = nil, timeout: TimeInterval = 120) async -> ShellResult {
        await withCheckedContinuation { (cont: CheckedContinuation<ShellResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                p.environment = environment(extra)
                if let cwd { p.currentDirectoryURL = cwd }
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do {
                    try p.run()
                } catch {
                    cont.resume(returning: ShellResult(status: -1, output: "Could not run \(exe): \(error.localizedDescription)"))
                    return
                }
                if timeout > 0 {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if p.isRunning { p.terminate() }
                    }
                }
                let data = pipe.fileHandleForReading.readDataToEndOfFile()
                p.waitUntilExit()
                cont.resume(returning: ShellResult(status: p.terminationStatus,
                                                   output: String(decoding: data, as: UTF8.self)))
            }
        }
    }

    static func stream(_ exe: String, _ args: [String], env extra: [String: String] = [:],
                       cwd: URL? = nil, timeout: TimeInterval = 0,
                       onLine: @escaping @Sendable (String) -> Void) async -> ShellResult {
        await withCheckedContinuation { (cont: CheckedContinuation<ShellResult, Never>) in
            DispatchQueue.global(qos: .userInitiated).async {
                let p = Process()
                p.executableURL = URL(fileURLWithPath: exe)
                p.arguments = args
                p.environment = environment(extra)
                if let cwd { p.currentDirectoryURL = cwd }
                let pipe = Pipe()
                p.standardOutput = pipe
                p.standardError = pipe
                do {
                    try p.run()
                } catch {
                    cont.resume(returning: ShellResult(status: -1, output: "Could not run \(exe): \(error.localizedDescription)"))
                    return
                }
                if timeout > 0 {
                    DispatchQueue.global().asyncAfter(deadline: .now() + timeout) {
                        if p.isRunning { p.terminate() }
                    }
                }
                let fh = pipe.fileHandleForReading
                var pending: [UInt8] = []
                var output = ""
                func flushLine() {
                    if pending.last == 0x0D { pending.removeLast() }
                    let line = String(decoding: pending, as: UTF8.self)
                    pending.removeAll(keepingCapacity: true)
                    output += line + "\n"
                    onLine(line)
                }
                while true {
                    let d = fh.availableData
                    if d.isEmpty { break }
                    for b in d {
                        if b == 0x0A {
                            flushLine()
                        } else {
                            pending.append(b)
                        }
                    }
                }
                if !pending.isEmpty { flushLine() }
                p.waitUntilExit()
                cont.resume(returning: ShellResult(status: p.terminationStatus, output: output))
            }
        }
    }
}
