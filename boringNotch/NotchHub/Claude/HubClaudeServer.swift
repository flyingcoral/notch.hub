//
//  HubClaudeServer.swift
//  boringNotch
//
//  NotchHub: tiny HTTP server on 127.0.0.1 that receives Claude Code's http hooks
//  (Stop, Notification, PermissionRequest). Only this Mac can reach it.
//  A PermissionRequest reply can be held open until you tap Allow or Deny in the notch.
//

import Foundation
import Network

/// One pending HTTP reply. Sends once; later calls are ignored.
final class HubClaudeReply {
    private let connection: NWConnection
    private let lock = NSLock()
    private var sent = false

    init(connection: NWConnection) { self.connection = connection }

    var isSent: Bool { lock.lock(); defer { lock.unlock() }; return sent }

    /// "{}" means "no decision": Claude Code carries on as if the hook weren't there.
    func send(_ body: String = "{}", status: String = "200 OK") {
        lock.lock()
        if sent { lock.unlock(); return }
        sent = true
        lock.unlock()
        let bytes = Data(body.utf8)
        let head = "HTTP/1.1 \(status)\r\nContent-Type: application/json\r\nContent-Length: \(bytes.count)\r\nConnection: close\r\n\r\n"
        let conn = connection
        conn.send(content: Data(head.utf8) + bytes, completion: .contentProcessed { _ in conn.cancel() })
    }
}

final class HubClaudeServer {
    static let defaultPort = 47821
    static let path = "/notchhub/claude"
    private static let maxRequestBytes = 2_000_000

    private var listener: NWListener?
    private let queue = DispatchQueue(label: "notchhub.claude.server")

    /// Called on the main queue with the hook's JSON and the reply to answer it with.
    /// Headers are lower-cased.
    var onEvent: (([String: Any], [String: String], HubClaudeReply) -> Void)?
    /// Called on the main queue: nil when listening, else what went wrong.
    var onStatus: ((String?) -> Void)?

    func start(port: Int) {
        stop()
        guard let nwPort = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { return }
        do {
            let params = NWParameters.tcp
            params.requiredLocalEndpoint = .hostPort(host: "127.0.0.1", port: nwPort)
            params.allowLocalEndpointReuse = true
            let listener = try NWListener(using: params)
            listener.newConnectionHandler = { [weak self] connection in self?.accept(connection) }
            listener.stateUpdateHandler = { [weak self] state in
                let message: String?
                switch state {
                case .ready: message = nil
                case .failed(let error): message = "Couldn't listen on port \(port): \(error.localizedDescription)"
                default: return
                }
                DispatchQueue.main.async { self?.onStatus?(message) }
            }
            listener.start(queue: queue)
            self.listener = listener
        } catch {
            DispatchQueue.main.async { self.onStatus?("Couldn't listen on port \(port): \(error.localizedDescription)") }
        }
    }

    func stop() {
        listener?.cancel()
        listener = nil
    }

    private func accept(_ connection: NWConnection) {
        connection.start(queue: queue)
        receive(connection, buffer: Data())
    }

    private func receive(_ connection: NWConnection, buffer: Data) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 65_536) { [weak self] data, _, isComplete, error in
            guard let self else { connection.cancel(); return }
            var buffer = buffer
            if let data { buffer.append(data) }
            if let request = Self.parse(buffer) {
                self.handle(request, connection: connection)
            } else if isComplete || error != nil || buffer.count > Self.maxRequestBytes {
                connection.cancel()
            } else {
                self.receive(connection, buffer: buffer)
            }
        }
    }

    private func handle(_ request: (path: String, headers: [String: String], body: Data), connection: NWConnection) {
        let reply = HubClaudeReply(connection: connection)
        guard request.path.hasPrefix(Self.path),
              let json = (try? JSONSerialization.jsonObject(with: request.body)) as? [String: Any] else {
            reply.send("{}", status: request.path.hasPrefix(Self.path) ? "400 Bad Request" : "404 Not Found")
            return
        }
        DispatchQueue.main.async {
            if let onEvent = self.onEvent { onEvent(json, request.headers, reply) } else { reply.send() }
        }
    }

    /// Returns path and body once the whole request has arrived.
    private static func parse(_ data: Data) -> (path: String, headers: [String: String], body: Data)? {
        guard let headerEnd = data.range(of: Data("\r\n\r\n".utf8)) else { return nil }
        guard let head = String(data: data[data.startIndex..<headerEnd.lowerBound], encoding: .utf8) else { return ("", [:], Data()) }
        let lines = head.components(separatedBy: "\r\n")
        let parts = lines.first?.split(separator: " ") ?? []
        let path = parts.count > 1 ? String(parts[1]) : ""
        var headers: [String: String] = [:]
        for line in lines.dropFirst() {
            let pair = line.split(separator: ":", maxSplits: 1)
            if pair.count == 2 {
                headers[pair[0].trimmingCharacters(in: .whitespaces).lowercased()] = pair[1].trimmingCharacters(in: .whitespaces)
            }
        }
        let length = Int(headers["content-length"] ?? "") ?? 0
        let body = data[headerEnd.upperBound...]
        guard body.count >= length else { return nil }
        return (path, headers, Data(body.prefix(length)))
    }
}
