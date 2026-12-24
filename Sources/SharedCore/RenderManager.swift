import Foundation

public struct RenderProgress: Codable, Sendable {
    public var isRendering: Bool
    public var renderedFrames: Int
    public var totalFrames: Int
    public var phase: String
    public var outputPath: String?
    public var errorMessage: String?
    public var logPath: String?
    /// Multi-format queue position (1-based) and label, e.g. "16:9".
    public var queueIndex: Int?
    public var queueTotal: Int?
    public var formatLabel: String?
    /// Outputs finished so far in this queue run.
    public var completedOutputs: [String] = []

    public var fractionCompleted: Double {
        guard totalFrames > 0 else { return 0 }
        return min(1.0, Double(renderedFrames) / Double(totalFrames))
    }

    public init(
        isRendering: Bool = false,
        renderedFrames: Int = 0,
        totalFrames: Int = 0,
        phase: String = "Idle",
        outputPath: String? = nil,
        errorMessage: String? = nil,
        logPath: String? = nil,
        queueIndex: Int? = nil,
        queueTotal: Int? = nil,
        formatLabel: String? = nil,
        completedOutputs: [String] = []
    ) {
        self.isRendering = isRendering
        self.renderedFrames = renderedFrames
        self.totalFrames = totalFrames
        self.phase = phase
        self.outputPath = outputPath
        self.errorMessage = errorMessage
        self.logPath = logPath
        self.queueIndex = queueIndex
        self.queueTotal = queueTotal
        self.formatLabel = formatLabel
        self.completedOutputs = completedOutputs
    }
}

/// Resolves node/npm for a GUI app. A Finder-launched app does NOT inherit
/// the Terminal PATH, so nvm/volta/fnm installs are invisible to
/// `/usr/bin/env npx` — the old render died instantly and (termination
/// handler race) the UI stayed on "Bundling & Starting... 0 frames" forever.
public enum NodeResolver {
    public static func candidateBinDirs(home: String = NSHomeDirectory()) -> [String] {
        var dirs = ["/opt/homebrew/bin", "/usr/local/bin", "/usr/bin",
                    "\(home)/.volta/bin", "\(home)/.local/bin"]
        // nvm: ~/.nvm/versions/node/<version>/bin (newest last, checked first below)
        let nvm = "\(home)/.nvm/versions/node"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: nvm) {
            dirs += versions.sorted().reversed().map { "\(nvm)/\($0)/bin" }
        }
        // fnm
        let fnm = "\(home)/.local/share/fnm/node-versions"
        if let versions = try? FileManager.default.contentsOfDirectory(atPath: fnm) {
            dirs += versions.sorted().reversed().map { "\(fnm)/\($0)/installation/bin" }
        }
        return dirs
    }

    public static func resolve(_ tool: String, home: String = NSHomeDirectory()) -> String? {
        let fm = FileManager.default
        for dir in candidateBinDirs(home: home) {
            let path = "\(dir)/\(tool)"
            if fm.isExecutableFile(atPath: path) { return path }
        }
        // Last resort: ask the login shell (loads .zprofile/.zshrc PATH).
        let proc = Process()
        proc.executableURL = URL(fileURLWithPath: "/bin/zsh")
        proc.arguments = ["-lc", "command -v \(tool)"]
        let pipe = Pipe()
        proc.standardOutput = pipe
        proc.standardError = FileHandle.nullDevice
        proc.standardInput = FileHandle.nullDevice
        guard (try? proc.run()) != nil else { return nil }
        proc.waitUntilExit()
        let out = String(data: pipe.fileHandleForReading.readDataToEndOfFile(), encoding: .utf8)?
            .trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        return (!out.isEmpty && fm.isExecutableFile(atPath: out)) ? out : nil
    }

    public static func augmentedPATH(home: String = NSHomeDirectory()) -> String {
        let base = ProcessInfo.processInfo.environment["PATH"] ?? "/usr/bin:/bin"
        return (candidateBinDirs(home: home) + [base]).joined(separator: ":")
    }
}

public final class RenderManager {
    public static let defaultChromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"
    /// Kill the render if it produces no output for this long (hung prompt,
    /// dead Chrome, stalled download) instead of spinning at 0 frames.
    public var noOutputTimeoutSeconds: TimeInterval = 180

    public init() {}

    private final class State: @unchecked Sendable {
        let lock = NSLock()
        var tail = ""
        var lastOutputAt = Date()
        var timedOut = false
        func append(_ s: String) {
            lock.lock(); defer { lock.unlock() }
            tail += s
            if tail.count > 12000 { tail = String(tail.suffix(12000)) }
            lastOutputAt = Date()
        }
    }

    public func render(
        projectDirectory: URL,
        compositionId: String,
        outputURL: URL,
        codec: String = "h264",
        browserExecutable: String? = defaultChromePath,
        propsData: Data? = nil,
        width: Int? = nil,
        height: Int? = nil,
        totalFrames: Int,
        onProgress: @escaping @Sendable (RenderProgress) -> Void
    ) async throws -> URL {
        let fm = FileManager.default
        let outputDir = outputURL.deletingLastPathComponent()
        try fm.createDirectory(at: outputDir, withIntermediateDirectories: true)
        let logURL = outputDir.appendingPathComponent("render.log")
        fm.createFile(atPath: logURL.path, contents: nil)
        let logHandle = try? FileHandle(forWritingTo: logURL)
        let logLock = NSLock()
        func log(_ s: String) {
            logLock.lock(); defer { logLock.unlock() }
            logHandle?.write(Data(s.utf8))
        }
        defer { try? logHandle?.close() }

        func fail(_ message: String) -> NSError {
            log("\n[render] FAILED: \(message)\n")
            onProgress(RenderProgress(isRendering: false, renderedFrames: 0,
                totalFrames: totalFrames, phase: "Failed",
                errorMessage: "\(message)\nLog: \(logURL.path)", logPath: logURL.path))
            return NSError(domain: "RenderManager", code: 1,
                           userInfo: [NSLocalizedDescriptionKey: "\(message)\nLog: \(logURL.path)"])
        }

        onProgress(RenderProgress(isRendering: true, renderedFrames: 0,
            totalFrames: totalFrames, phase: "Checking Node & dependencies...",
            logPath: logURL.path))

        guard let node = NodeResolver.resolve("node") else {
            throw fail("Node.js not found. Install it (brew install node, or nvm) and try again. Checked Homebrew, /usr/local, nvm, volta, fnm and your login shell PATH.")
        }
        log("[render] node: \(node)\n[render] project: \(projectDirectory.path)\n")

        // Run the LOCAL Remotion CLI directly with node. Never `npx remotion`:
        // when node_modules is missing npx asks an interactive install
        // question / downloads from the network and hangs at 0 frames.
        let cliJS = projectDirectory.appendingPathComponent("node_modules/@remotion/cli/remotion-cli.js")
        if !fm.fileExists(atPath: cliJS.path) {
            guard let npm = NodeResolver.resolve("npm") else {
                throw fail("Project dependencies are not installed and npm was not found. Run: cd \"\(projectDirectory.path)\" && npm install")
            }
            onProgress(RenderProgress(isRendering: true, renderedFrames: 0,
                totalFrames: totalFrames,
                phase: "Installing project dependencies (npm install, first time)...",
                logPath: logURL.path))
            log("[render] node_modules missing, running npm install with \(npm)\n")
            let code = try await runProcess(
                executable: npm, arguments: ["install", "--no-audit", "--no-fund"],
                directory: projectDirectory, log: log, state: State(),
                onLine: { _ in })
            guard code == 0, fm.fileExists(atPath: cliJS.path) else {
                throw fail("npm install failed (exit \(code)). See the log, fix the error, then export again.")
            }
        }

        var args = [cliJS.path, "render", compositionId, outputURL.path, "--codec", codec]
        // Per-format composition props (width/height overridden) so
        // calculateMetadata and responsive layout adapt to the format.
        if let propsData {
            let propsURL = outputDir.appendingPathComponent(".render-props.json")
            try? propsData.write(to: propsURL)
            args.append(contentsOf: ["--props", propsURL.path])
            log("[render] props: \(propsURL.path)\n")
        }
        if let width { args.append(contentsOf: ["--width", String(width)]) }
        if let height { args.append(contentsOf: ["--height", String(height)]) }
        if let chrome = browserExecutable, fm.fileExists(atPath: chrome) {
            args.append(contentsOf: ["--browser-executable", chrome])
        } else {
            log("[render] Google Chrome not found at \(browserExecutable ?? "-"), Remotion will use its own headless browser\n")
        }
        log("[render] command: \(node) \(args.joined(separator: " "))\n")

        onProgress(RenderProgress(isRendering: true, renderedFrames: 0,
            totalFrames: totalFrames, phase: "Bundling & Starting...",
            logPath: logURL.path))

        let state = State()
        let code = try await runProcess(
            executable: node, arguments: args, directory: projectDirectory,
            log: log, state: state
        ) { text in
            if let range = text.range(of: #"(?:Rendering frames|Rendered)\s+(\d+)/(\d+)"#, options: .regularExpression) {
                let nums = String(text[range]).split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                if nums.count >= 2 {
                    onProgress(RenderProgress(isRendering: true, renderedFrames: nums[0],
                        totalFrames: nums[1], phase: "Rendering frames \(nums[0])/\(nums[1])",
                        logPath: logURL.path))
                }
            } else if text.contains("Bundling") {
                onProgress(RenderProgress(isRendering: true, renderedFrames: 0,
                    totalFrames: totalFrames, phase: "Bundling...",
                    logPath: logURL.path))
            } else if text.contains("Encoding video") || text.contains("Encoded") {
                onProgress(RenderProgress(isRendering: true, renderedFrames: totalFrames,
                    totalFrames: totalFrames, phase: "Encoding MP4...",
                    logPath: logURL.path))
            }
        }

        if state.timedOut {
            throw fail("Render produced no output for \(Int(noOutputTimeoutSeconds))s and was stopped (hung browser/download?). Last output:\n\(String(state.tail.suffix(1500)))")
        }
        guard code == 0 else {
            let tail = state.tail.trimmingCharacters(in: .whitespacesAndNewlines)
            throw fail("Remotion render exited with code \(code):\n\(String(tail.suffix(2000)))")
        }
        onProgress(RenderProgress(isRendering: false, renderedFrames: totalFrames,
            totalFrames: totalFrames, phase: "Complete",
            outputPath: outputURL.path, logPath: logURL.path))
        return outputURL
    }

    /// Runs a child process, streaming output to the log. The termination
    /// handler is installed BEFORE launch and re-checked after, so a process
    /// that fails instantly can never leave the caller hanging (the old
    /// 0-frames-forever bug).
    private func runProcess(
        executable: String, arguments: [String], directory: URL,
        log: @escaping @Sendable (String) -> Void, state: State,
        onLine: @escaping @Sendable (String) -> Void
    ) async throws -> Int32 {
        let process = Process()
        process.currentDirectoryURL = directory
        process.executableURL = URL(fileURLWithPath: executable)
        process.arguments = arguments
        var env = ProcessInfo.processInfo.environment
        env["PATH"] = NodeResolver.augmentedPATH()
        env["CI"] = "true"                 // no interactive prompts, ever
        env["npm_config_yes"] = "true"
        process.environment = env
        process.standardInput = FileHandle.nullDevice
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { fh in
            let data = fh.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            state.append(text)
            log(text)
            onLine(text)
        }

        let status: Int32 = await withCheckedContinuation { continuation in
            let resumed = State() // reuse lock; tail unused
            func resumeOnce(_ code: Int32) {
                resumed.lock.lock()
                let already = resumed.timedOut
                resumed.timedOut = true
                resumed.lock.unlock()
                if !already { continuation.resume(returning: code) }
            }
            process.terminationHandler = { proc in
                handle.readabilityHandler = nil
                resumeOnce(proc.terminationStatus)
            }
            do {
                try process.run()
            } catch {
                handle.readabilityHandler = nil
                state.append("Failed to launch \(executable): \(error.localizedDescription)\n")
                resumeOnce(-1)
                return
            }
            if !process.isRunning { // exited before handler could fire
                resumeOnce(process.terminationStatus)
            }
            // Watchdog: no output for too long = hung, kill and report.
            let timeout = noOutputTimeoutSeconds
            DispatchQueue.global().async {
                while process.isRunning {
                    Thread.sleep(forTimeInterval: 5)
                    state.lock.lock()
                    let idle = Date().timeIntervalSince(state.lastOutputAt)
                    state.lock.unlock()
                    if idle > timeout, process.isRunning {
                        state.lock.lock(); state.timedOut = true; state.lock.unlock()
                        log("\n[render] watchdog: no output for \(Int(timeout))s, terminating\n")
                        process.terminate()
                        DispatchQueue.global().asyncAfter(deadline: .now() + 5) {
                            if process.isRunning { kill(process.processIdentifier, SIGKILL) }
                        }
                        break
                    }
                }
            }
        }
        handle.readabilityHandler = nil
        return status
    }
}
