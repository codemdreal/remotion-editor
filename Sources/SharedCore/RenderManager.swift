import Foundation

public struct RenderProgress: Codable, Sendable {
    public var isRendering: Bool
    public var renderedFrames: Int
    public var totalFrames: Int
    public var phase: String
    public var outputPath: String?
    public var errorMessage: String?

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
        errorMessage: String? = nil
    ) {
        self.isRendering = isRendering
        self.renderedFrames = renderedFrames
        self.totalFrames = totalFrames
        self.phase = phase
        self.outputPath = outputPath
        self.errorMessage = errorMessage
    }
}

public final class RenderManager {
    public static let defaultChromePath = "/Applications/Google Chrome.app/Contents/MacOS/Google Chrome"

    public init() {}

    public func render(
        projectDirectory: URL,
        compositionId: String,
        outputURL: URL,
        codec: String = "h264",
        browserExecutable: String? = defaultChromePath,
        totalFrames: Int,
        onProgress: @escaping @Sendable (RenderProgress) -> Void
    ) async throws -> URL {
        let outputDir = outputURL.deletingLastPathComponent()
        if !FileManager.default.fileExists(atPath: outputDir.path) {
            try FileManager.default.createDirectory(at: outputDir, withIntermediateDirectories: true)
        }

        onProgress(RenderProgress(isRendering: true, renderedFrames: 0, totalFrames: totalFrames, phase: "Bundling & Starting..."))

        let process = Process()
        process.currentDirectoryURL = projectDirectory
        process.executableURL = URL(fileURLWithPath: "/usr/bin/env")

        var args = [
            "npx", "remotion", "render",
            compositionId,
            outputURL.path,
            "--codec", codec
        ]

        if let chrome = browserExecutable, FileManager.default.fileExists(atPath: chrome) {
            args.append(contentsOf: ["--browser-executable", chrome])
        }

        process.arguments = args

        // Ensure /opt/homebrew/bin and /usr/local/bin are in PATH
        var env = ProcessInfo.processInfo.environment
        let existingPath = env["PATH"] ?? "/usr/bin:/bin"
        env["PATH"] = "/opt/homebrew/bin:/usr/local/bin:\(existingPath)"
        process.environment = env

        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe

        // Keep the tail of Remotion output so failures surface the real error.
        final class OutputTail: @unchecked Sendable {
            private let lock = NSLock()
            private var text = ""
            func append(_ s: String) {
                lock.lock(); defer { lock.unlock() }
                text += s
                if text.count > 8000 { text = String(text.suffix(8000)) }
            }
            var value: String { lock.lock(); defer { lock.unlock() }; return text }
        }
        let outputTail = OutputTail()
        let handle = pipe.fileHandleForReading
        handle.readabilityHandler = { fileHandle in
            let data = fileHandle.availableData
            guard !data.isEmpty, let text = String(data: data, encoding: .utf8) else { return }
            outputTail.append(text)

            // Parse "Rendering frames  123/456"
            if let range = text.range(of: #"Rendering frames\s+(\d+)/(\d+)"#, options: .regularExpression) {
                let matched = String(text[range])
                let nums = matched.split(whereSeparator: { !$0.isNumber }).compactMap { Int($0) }
                if nums.count >= 2 {
                    onProgress(RenderProgress(
                        isRendering: true,
                        renderedFrames: nums[0],
                        totalFrames: nums[1],
                        phase: "Rendering frames \(nums[0])/\(nums[1])"
                    ))
                }
            } else if text.contains("Encoding video") {
                onProgress(RenderProgress(
                    isRendering: true,
                    renderedFrames: totalFrames,
                    totalFrames: totalFrames,
                    phase: "Encoding MP4..."
                ))
            }
        }

        try process.run()

        await withCheckedContinuation { continuation in
            process.terminationHandler = { _ in
                handle.readabilityHandler = nil
                continuation.resume()
            }
        }

        if process.terminationStatus == 0 {
            onProgress(RenderProgress(
                isRendering: false,
                renderedFrames: totalFrames,
                totalFrames: totalFrames,
                phase: "Complete",
                outputPath: outputURL.path
            ))
            return outputURL
        } else {
            let tail = outputTail.value.trimmingCharacters(in: .whitespacesAndNewlines)
            let errMsg = tail.isEmpty
                ? "Remotion render exited with code \(process.terminationStatus)"
                : "Remotion render exited with code \(process.terminationStatus):\n\(String(tail.suffix(2000)))"
            onProgress(RenderProgress(
                isRendering: false,
                renderedFrames: 0,
                totalFrames: totalFrames,
                phase: "Failed",
                errorMessage: errMsg
            ))
            throw NSError(domain: "RenderManager", code: Int(process.terminationStatus), userInfo: [NSLocalizedDescriptionKey: errMsg])
        }
    }
}
