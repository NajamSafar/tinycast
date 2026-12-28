import Foundation
import Network
import Synchronization

/// `NetworkListener` needs macOS 26, so this carries the loopback part of it on `NWListener`.
final class LoopbackListener: Sendable {
    enum State: Sendable {
        case ready(port: UInt16)
        case unavailable
    }

    private enum Event: Sendable {
        case ready(UInt16)
        case waiting
        case failed(NWError)
        case connection(LoopbackConnection)
    }

    private static let maxConnections = 16

    private let listener: NWListener
    private let queue = DispatchQueue(label: "com.tinycast.loopback")
    private let active = Mutex(0)

    /// Port 0 lets the system choose one, which `State.ready` then reports.
    init(port: UInt16) throws {
        let parameters = NWParameters.tcp
        parameters.requiredLocalEndpoint = .hostPort(
            host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: port) ?? .any)
        listener = try NWListener(using: parameters)
        listener.newConnectionLimit = Self.maxConnections
    }

    /// Serves until cancelled, and returns only once the port is free again.
    @MainActor
    func run(
        onState: @escaping @MainActor @Sendable (State) -> Void,
        handler: @escaping @MainActor @Sendable (LoopbackConnection) async -> Void
    ) async throws {
        let (events, sink) = AsyncStream.makeStream(of: Event.self)
        let (closed, closing) = AsyncStream.makeStream(of: Void.self)
        listener.stateUpdateHandler = { [weak listener] state in
            switch state {
            case .ready:
                if let port = listener?.port?.rawValue { sink.yield(.ready(port)) }
            case .waiting:
                sink.yield(.waiting)
            case .failed(let error):
                sink.yield(.failed(error))
                closing.finish()
            case .cancelled:
                closing.finish()
            default: break
            }
        }
        listener.newConnectionHandler = { [weak self] connection in
            self?.active.withLock { $0 += 1 }
            sink.yield(.connection(LoopbackConnection(connection)))
        }
        listener.start(queue: queue)

        let outcome: Result<Void, any Error>
        do {
            try await serve(events, onState: onState, handler: handler)
            outcome = .success(())
        } catch {
            outcome = .failure(error)
        }
        listener.cancel()
        // Unstructured, so the caller's own cancellation cannot cut the wait for the port short.
        await Task { for await _ in closed {} }.value
        try outcome.get()
    }

    @MainActor
    private func serve(
        _ events: AsyncStream<Event>,
        onState: @escaping @MainActor @Sendable (State) -> Void,
        handler: @escaping @MainActor @Sendable (LoopbackConnection) async -> Void
    ) async throws {
        try await withThrowingTaskGroup(of: Void.self) { group in
            defer { group.cancelAll() }
            for await event in events {
                switch event {
                case .ready(let port):
                    onState(.ready(port: port))
                case .waiting:
                    onState(.unavailable)
                case .failed(let error):
                    onState(.unavailable)
                    throw error
                case .connection(let connection):
                    group.addTask { [self] in
                        connection.start(on: queue)
                        await handler(connection)
                        connection.cancel()
                        release()
                    }
                }
            }
        }
        try Task.checkCancellation()
    }

    /// Set outright rather than incremented, since the system counts its own limit down.
    private func release() {
        queue.async { [self] in
            let open = active.withLock { count in
                count -= 1
                return count
            }
            listener.newConnectionLimit = max(0, Self.maxConnections - open)
        }
    }
}

/// One accepted connection. Cancelling a pending call closes it, which is what ends the call.
struct LoopbackConnection: Sendable {
    private let connection: NWConnection

    fileprivate init(_ connection: NWConnection) {
        self.connection = connection
    }

    fileprivate func start(on queue: DispatchQueue) { connection.start(queue: queue) }

    fileprivate func cancel() { connection.cancel() }

    func receive(atMost limit: Int) async throws -> (content: Data, endOfStream: Bool) {
        try Task.checkCancellation()
        return try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                connection.receive(minimumIncompleteLength: 1, maximumLength: limit) {
                    content, _, isComplete, error in
                    if let error {
                        continuation.resume(throwing: error)
                    } else {
                        continuation.resume(returning: (content ?? Data(), isComplete))
                    }
                }
            }
        } onCancel: {
            connection.cancel()
        }
    }

    /// Sends the whole reply, then closes this side of the stream.
    func finish(sending content: Data) async throws {
        try Task.checkCancellation()
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation {
                (continuation: CheckedContinuation<Void, any Error>) in
                connection.send(
                    content: content, contentContext: .finalMessage, isComplete: true,
                    completion: .contentProcessed { error in
                        if let error {
                            continuation.resume(throwing: error)
                        } else {
                            continuation.resume()
                        }
                    })
            }
        } onCancel: {
            connection.cancel()
        }
    }
}
