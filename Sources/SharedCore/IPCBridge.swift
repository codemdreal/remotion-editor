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

/// Lightweight local HTTP/JSON bridge on 127.0.0.1:43821 so `remotion-editor-mcp`
/// can live-control the running Mac app.
public final class IPCServer {
    public static let defaultPort: UInt16 = 43821
    private var listener: NWListener?
    private let queue = DispatchQueue(label: "com.remotioneditor.ipc")
    private let handler: @Sendable (IPCCommand) async -> IPCResponse

    public init(handler: @escaping @Sendable (IPCCommand) async -> IPCResponse) {
        self.handler = handler
    }

    public func start(port: UInt16 = defaultPort) throws {
        let params = NWParameters.tcp
        params.allowLocalEndpointReuse = true
        let nwPort = NWEndpoint.Port(rawValue: port)!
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
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, _, _ in
            guard let self, let data, let raw = String(data: data, encoding: .utf8) else {
                conn.cancel()
                return
            }

            // Extract HTTP body after \r\n\r\n
            let bodyString: String
            if let range = raw.range(of: "\r\n\r\n") {
                bodyString = String(raw[range.upperBound...])
            } else {
                bodyString = raw
            }

            Task {
                let response: IPCResponse
                if let bodyData = bodyString.data(using: .utf8),
                   let cmd = try? JSONDecoder().decode(IPCCommand.self, from: bodyData) {
                    response = await self.handler(cmd)
                } else {
                    response = IPCResponse(ok: false, message: "Invalid IPC JSON payload")
                }

                let respData = (try? JSONEncoder().encode(response)) ?? Data("{\"ok\":false}".utf8)
                let httpResp = "HTTP/1.1 200 OK\r\nContent-Type: application/json\r\nContent-Length: \(respData.count)\r\nConnection: close\r\n\r\n"
                var fullData = Data(httpResp.utf8)
                fullData.append(respData)

                conn.send(content: fullData, completion: .contentProcessed { _ in
                    conn.cancel()
                })
            }
        }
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
        req.httpBody = try? JSONEncoder().encode(command)

        do {
            let (data, _) = try await URLSession.shared.data(for: req)
            return try JSONDecoder().decode(IPCResponse.self, from: data)
        } catch {
            return nil
        }
    }
}
