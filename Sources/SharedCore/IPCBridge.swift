import Foundation
import Network

public struct IPCCommand: Codable, Sendable {
    public let action: String
    public let payload: [String: JSONValue]?
    public init(action: String, payload: [String: JSONValue]? = nil) {
        self.action = action
        self.payload = payload
    }
}

public struct IPCResponse: Codable, Sendable {
    public let ok: Bool
    public let message: String
    public let data: [String: JSONValue]?
    public init(ok: Bool, message: String, data: [String: JSONValue]? = nil) {
        self.ok = ok
        self.message = message
        self.data = data
    }
}

/// Per-install IPC token stored in Application Support (0600). The app creates
/// it on first start; the MCP client reads the same file and sends it as the
/// `X-Remotion-Token` header, so other local processes / web pages cannot
/// drive the editor through 127.0.0.1.
public enum IPCToken {
    public static var tokenFileURL: URL {
        AppPaths.applicationSupportURL.appendingPathComponent("ipc-token")
    }

    public static func loadOrCreate() -> String {
        if let existing = load(), !existing.isEmpty { return existing }
        let token = (0..<32).map { _ in String(format: "%02x", UInt8.random(in: 0...255)) }.joined()
        let fm = FileManager.default
        try? fm.createDirectory(at: AppPaths.applicationSupportURL, withIntermediateDirectories: true)
        try? token.write(to: tokenFileURL, atomically: true, encoding: .utf8)
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: tokenFileURL.path)
        return token
    }

    public static func load() -> String? {
        (try? String(contentsOf: tokenFileURL, encoding: .utf8))?
            .trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// Lightweight local HTTP/JSON bridge on 127.0.0.1:43821 so `remotion-editor-mcp`
/// can live-control the running Mac app. Token-authenticated, chunked reads.
public final class IPCServer {
    public static let defaultPort: UInt16 = 43821
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.remotioneditor.ipc")
    private let handler: @Sendable (IPCCommand) async -> IPCResponse
    private let token: String
    private static let maxRequestBytes = 8 * 1024 * 1024

    public init(handler: @escaping @Sendable (IPCCommand) async -> IPCResponse) {
        self.handler = handler
        self.token = IPCToken.loadOrCreate()
    }

    public func start(port: UInt16 = defaultPort) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        guard let nwPort = NWEndpoint.Port(rawValue: port) else {
            throw NSError(domain: "IPCServer", code: 1,
                          userInfo: [NSLocalizedDescriptionKey: "Invalid IPC port \(port)"])
        }
        let listener = try NWListener(using: params, on: nwPort)
        listener.newConnectionHandler = { [weak self] conn in
            self?.handleConnection(conn)
        }
        listener.start(queue: queue)
        self.listener = listener
    }

    public func stop() {
        listener?.cancel()
        listener = nil
    }

    private func handleConnection(_ conn: NWConnection) {
        conn.start(queue: queue)
        receiveLoop(conn, buffer: Data())
    }

    /// Reads until headers + Content-Length body are complete (no 64KB cap).
    private func receiveLoop(_ conn: NWConnection, buffer: Data) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { conn.cancel(); return }
            var buf = buffer
            if let data { buf.append(data) }
            if buf.count > Self.maxRequestBytes {
                self.respond(conn, status: "413 Payload Too Large",
                             body: IPCResponse(ok: false, message: "IPC payload too large"))
                return
            }
            if let request = Self.parseRequest(buf) {
                self.process(conn, request: request)
                return
            }
            if isComplete || error != nil {
                conn.cancel()
                return
            }
            self.receiveLoop(conn, buffer: buf)
        }
    }

    private struct ParsedRequest {
        let headers: [String: String]
        let body: Data
    }

    private static func parseRequest(_ buf: Data) -> ParsedRequest? {
        let sep = Data("\r\n\r\n".utf8)
        guard let range = buf.range(of: sep) else { return nil }
        let headerData = buf[..<range.lowerBound]
        guard let headerText = String(data: headerData, encoding: .utf8) else { return nil }
        var headers: [String: String] = [:]
        for line in headerText.split(separator: "\r\n").dropFirst() {
            if let colon = line.firstIndex(of: ":") {
                let key = line[..<colon].trimmingCharacters(in: .whitespaces).lowercased()
                let value = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
                headers[key] = value
            }
        }
        let bodyStart = range.upperBound
        let contentLength = Int(headers["content-length"] ?? "0") ?? 0
        guard buf.count - bodyStart >= contentLength else { return nil }
        let body = buf[bodyStart..<(bodyStart + contentLength)]
        return ParsedRequest(headers: headers, body: Data(body))
    }

    private func process(_ conn: NWConnection, request: ParsedRequest) {
        guard request.headers["x-remotion-token"] == token else {
            respond(conn, status: "401 Unauthorized",
                    body: IPCResponse(ok: false, message: "Invalid or missing IPC token"))
            return
        }
        Task {
            let response: IPCResponse
            if let cmd = try? JSONDecoder().decode(IPCCommand.self, from: request.body) {
                response = await self.handler(cmd)
            } else {
                response = IPCResponse(ok: false, message: "Invalid IPC JSON payload")
            }
            self.respond(conn, status: "200 OK", body: response)
        }
    }

    private func respond(_ conn: NWConnection, status: String, body: IPCResponse) {
        let respData = (try? JSONEncoder().encode(body)) ?? Data("{\"ok\":false}".utf8)
        let httpResp = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(respData.count)\r\nConnection: close\r\n\r\n"
        var fullData = Data(httpResp.utf8)
        fullData.append(respData)
        conn.send(content: fullData, completion: .contentProcessed { _ in
            conn.cancel()
        })
    }
}

public final class IPCClient {
    public init() {}

    public func send(_ command: IPCCommand, port: UInt16 = IPCServer.defaultPort) async -> IPCResponse? {
        guard let url = URL(string: "http://127.0.0.1:\(port)/command") else { return nil }
        var req = URLRequest(url: url)
        req.httpMethod = "POST"
        req.timeoutInterval = 2.0
        req.setValue("application/json", forHTTPHeaderField: "Content-Type")
        if let token = IPCToken.load() {
            req.setValue(token, forHTTPHeaderField: "X-Remotion-Token")
        }
        req.httpBody = try? JSONEncoder().encode(command)
        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return try JSONDecoder().decode(IPCResponse.self, from: data)
        } catch {
            return nil
        }
    }
}
