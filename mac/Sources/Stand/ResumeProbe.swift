import Foundation
@_spi(Probe) import StandCore

/// stand#13: resuming the voice connection after a goAway or a drop, against a scripted
/// server in place of Gemini. No network, no key. Each case prints PASS or FAIL.
enum ResumeProbe {
    /// What the scripted server does with the setup of each connection after the first.
    enum Answer {
        case accept
        /// Refuse with this reason while any earlier connection is still open; accept once they are all cancelled.
        case refuseWhileOldOpen(String)
        case refuse(String)
        /// Accept, but only after this many seconds.
        case acceptAfter(Double)
    }

    static let alreadyConnected = "BidiGenerateContent session is already connected to an existing client"

    final class Socket: LiveSocket {
        let number: Int
        private weak var server: Server?
        private let lock = NSLock()
        private var waiting: ((Result<URLSessionWebSocketTask.Message, Error>) -> Void)?
        private var inbox: [Result<URLSessionWebSocketTask.Message, Error>] = []
        private var failed = false
        private(set) var sent: [String] = []
        private(set) var cancelled = false
        var closeReason: Data?

        init(number: Int, server: Server) { self.number = number; self.server = server }
        func resume() {}
        func send(_ text: String) {
            lock.withLock { sent.append(text) }
            server?.received(text, on: self)
        }
        func receive(_ completion: @escaping (Result<URLSessionWebSocketTask.Message, Error>) -> Void) {
            let next = lock.withLock { () -> Result<URLSessionWebSocketTask.Message, Error>? in
                if !inbox.isEmpty { return inbox.removeFirst() }
                waiting = completion
                return nil
            }
            if let next { DispatchQueue.global().async { completion(next) } }
        }
        func cancel(with code: URLSessionWebSocketTask.CloseCode, reason: Data?) {
            let first = lock.withLock { () -> Bool in let was = cancelled; cancelled = true; return !was }
            if first { fail("cancelled") }
        }
        /// The server sends a message.
        func deliver(_ json: [String: Any]) {
            let text = String(data: try! JSONSerialization.data(withJSONObject: json), encoding: .utf8)!
            push(.success(.string(text)))
        }
        /// The connection closes with this reason.
        func fail(_ reason: String) {
            let go = lock.withLock { () -> Bool in
                if failed { return false }
                failed = true
                if closeReason == nil { closeReason = Data(reason.utf8) }
                return true
            }
            if go { push(.failure(URLError(.networkConnectionLost))) }
        }
        private func push(_ result: Result<URLSessionWebSocketTask.Message, Error>) {
            let completion = lock.withLock { () -> ((Result<URLSessionWebSocketTask.Message, Error>) -> Void)? in
                if let waiting { self.waiting = nil; return waiting }
                inbox.append(result)
                return nil
            }
            if let completion { DispatchQueue.global().async { completion(result) } }
        }
        var setups: [[String: Any]] {
            lock.withLock { sent }.compactMap { text in
                (try? JSONSerialization.jsonObject(with: Data(text.utf8)) as? [String: Any])?["setup"] as? [String: Any]
            }
        }
        func sentContains(_ part: String) -> Bool { lock.withLock { sent }.contains { $0.contains(part) } }
    }

    final class Server: LiveTransport {
        private let lock = NSLock()
        private var answers: [Answer]
        private(set) var sockets: [Socket] = []
        private var refusedOnce = Set<Int>()
        init(_ answers: [Answer]) { self.answers = answers }

        func socket(for url: URL) -> LiveSocket {
            lock.withLock {
                let socket = Socket(number: sockets.count + 1, server: self)
                sockets.append(socket)
                return socket
            }
        }
        var all: [Socket] { lock.withLock { sockets } }

        func received(_ text: String, on socket: Socket) {
            guard text.contains("\"setup\"") else { return }
            let (answer, earlierOpen) = lock.withLock { () -> (Answer, Bool) in
                let answer: Answer = socket.number == 1 ? .accept : (answers.isEmpty ? .accept : answers.removeFirst())
                let earlierOpen = sockets.contains { $0.number < socket.number && !$0.cancelled && $0.closeReason == nil }
                return (answer, earlierOpen)
            }
            DispatchQueue.global().async {
                switch answer {
                case .accept: socket.deliver(["setupComplete": [String: Any]()])
                case .refuse(let reason): socket.fail(reason)
                case .acceptAfter(let seconds):
                    DispatchQueue.global().asyncAfter(deadline: .now() + seconds) { socket.deliver(["setupComplete": [String: Any]()]) }
                case .refuseWhileOldOpen(let reason):
                    if earlierOpen { socket.fail(reason) } else { socket.deliver(["setupComplete": [String: Any]()]) }
                }
            }
        }
    }

    final class Events {
        private let lock = NSLock()
        private var list: [LiveEvent] = []
        func add(_ event: LiveEvent) { lock.withLock { list.append(event) } }
        var reconnected: [String] { lock.withLock { list }.compactMap { if case .reconnected(let why) = $0 { return why }; return nil } }
        var closed: [String] { lock.withLock { list }.compactMap { if case .closed(let why) = $0 { return why }; return nil } }
        var refused: [(Int, String)] { lock.withLock { list }.compactMap { if case .resumeRefused(let n, let why) = $0 { return (n, why) }; return nil } }
    }

    /// A connected GeminiLive on the scripted server, with a resumable handle "h1".
    static func connected(_ answers: [Answer]) async throws -> (GeminiLive, Server, Events) {
        let server = Server(answers)
        let events = Events()
        let live = GeminiLive(onEvent: { events.add($0) }, transport: server)
        try await live.connect(apiKey: "probe", instructions: "probe", marksActivity: true)
        server.all[0].deliver(["sessionResumptionUpdate": ["resumable": true, "newHandle": "h1"]])
        try await Task.sleep(nanoseconds: 50_000_000)
        return (live, server, events)
    }

    static func settle(_ seconds: Double) async throws { try await Task.sleep(nanoseconds: UInt64(seconds * 1_000_000_000)) }

    static func handles(_ server: Server) -> [String?] {
        server.all.dropFirst().map { ($0.setups.first?["sessionResumption"] as? [String: Any])?["handle"] as? String }
    }

    static func checks() async -> Bool {
        var allOK = true
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") resume \(name): \(detail)")
            if !ok { allOK = false }
        }
        func describe(_ server: Server, _ events: Events) -> String {
            "sockets \(server.all.count), handles \(handles(server)), cancelled \(server.all.map(\.cancelled)), reconnected \(events.reconnected.count), refused \(events.refused.map { "\($0.0):\($0.1)" }), closed \(events.closed)"
        }
        do {
            // R1: goAway; the service refuses the resume while the old socket is open, then accepts once it is cancelled.
            do {
                let (live, server, events) = try await connected([.refuseWhileOldOpen(alreadyConnected), .refuseWhileOldOpen(alreadyConnected), .refuseWhileOldOpen(alreadyConnected)])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(2.5)
                let s = server.all
                live.sendMicrophone(Data([1, 2, 3, 4]))
                try await settle(0.1)
                let ok = events.reconnected.count == 1 && events.closed.isEmpty && s.count == 3 && s[0].cancelled
                    && handles(server) == ["h1", "h1"] && s[2].sentContains("\"realtimeInput\"") && !s[1].sentContains("\"realtimeInput\"")
                    && events.refused.count == 1 && events.refused[0].0 == 1 && events.refused[0].1.contains(alreadyConnected)
                report("R1 goAway refused while old open, then accepted", ok, describe(server, events) + ", microphone on 3: \(s.count > 2 && s[2].sentContains("\"realtimeInput\"")), on 2: \(s.count > 1 && s[1].sentContains("\"realtimeInput\""))")
                live.close()
            }
            // R2: the connection drops; the first resume is refused, the second accepted.
            do {
                let (live, server, events) = try await connected([.refuse(alreadyConnected), .accept])
                server.all[0].fail("network gone")
                try await settle(2.0)
                let ok = events.reconnected.count == 1 && events.closed.isEmpty && server.all.count == 3 && handles(server) == ["h1", "h1"]
                report("R2 drop, first resume refused, second accepted", ok, describe(server, events))
                live.close()
            }
            // R3: three refusals: one .closed, three attempts, each refusal reported verbatim.
            do {
                let (live, server, events) = try await connected([.refuse("refusal one"), .refuse("refusal two"), .refuse("refusal three"), .accept])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(2.5)
                let ok = events.reconnected.isEmpty && events.closed.count == 1 && server.all.count == 4
                    && events.refused.map(\.0) == [1, 2, 3] && events.refused.map(\.1).enumerated().allSatisfy { $0.element.contains(["refusal one", "refusal two", "refusal three"][$0.offset]) }
                report("R3 three refusals close once after three attempts", ok, describe(server, events))
                live.close()
            }
            // R4: a refused key is not retried: today's behaviour.
            do {
                let (live, server, events) = try await connected([.refuse("API key not valid. Please pass a valid API key."), .accept])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(1.5)
                let ok = events.reconnected.isEmpty && events.closed.count == 1 && server.all.count == 2
                report("R4 key refusal closes at once", ok, describe(server, events))
                live.close()
            }
            // R5: the first try is accepted: today's order, old cancelled only after the new setup.
            do {
                let (live, server, events) = try await connected([.accept])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(0.5)
                let ok = events.reconnected.count == 1 && events.closed.isEmpty && events.refused.isEmpty && server.all.count == 2 && server.all[0].cancelled && !server.all[1].cancelled
                report("R5 first try accepted, as today", ok, describe(server, events))
                live.close()
            }
            // R5b: a second goAway later in the same meeting resumes again, with the newer handle.
            do {
                let (live, server, events) = try await connected([.accept, .accept])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(0.3)
                if server.all.count > 1 { server.all[1].deliver(["sessionResumptionUpdate": ["resumable": true, "newHandle": "h2"]]) }
                try await settle(0.1)
                if server.all.count > 1 { server.all[1].deliver(["goAway": ["timeLeft": "10s"]]) }
                try await settle(0.3)
                let ok = events.reconnected.count == 2 && events.closed.isEmpty && server.all.count == 3 && handles(server) == ["h1", "h2"]
                report("R5b second goAway resumes again", ok, describe(server, events))
                live.close()
            }
            // R6: mid-utterance: the accepted connection is told someone is speaking.
            do {
                let (live, server, events) = try await connected([.refuseWhileOldOpen(alreadyConnected), .refuseWhileOldOpen(alreadyConnected), .refuseWhileOldOpen(alreadyConnected)])
                live.activity(started: true)
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(2.5)
                let s = server.all
                let ok = events.reconnected.count == 1 && s.count == 3 && s[2].sentContains("activityStart")
                report("R6 mid-utterance resume tells the accepted connection", ok, describe(server, events))
                live.close()
            }
            // R7: close() while waiting between attempts: no further attempt, no reconnected, no closed from the resume.
            do {
                let (live, server, events) = try await connected([.refuse(alreadyConnected), .accept, .accept])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(0.2)
                live.close()
                try await settle(2.0)
                let ok = events.reconnected.isEmpty && events.closed.isEmpty && server.all.count == 2
                report("R7 close during the wait stops the retries", ok, describe(server, events))
            }
            // R8c: an answer sent while a resume is being set up goes on the old connection, which is then cancelled.
            do {
                let (live, server, events) = try await connected([.acceptAfter(0.5)])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(0.2)
                live.respond(lookUp: "c8-answer", answer: "fixture answer")
                try await settle(0.8)
                let s = server.all
                let ok = events.reconnected.count == 1 && s.count == 2 && s[0].sentContains("c8-answer") && s[0].cancelled && !s[1].sentContains("c8-answer")
                report("R8c answer during the resume goes on the old connection, then cancelled", ok, describe(server, events))
                live.close()
            }
            // R7b: close() while a later attempt is being set up: the accepted connection is cancelled, nothing reconnects.
            do {
                let (live, server, events) = try await connected([.refuse(alreadyConnected), .acceptAfter(0.6)])
                server.all[0].deliver(["goAway": ["timeLeft": "10s"]])
                try await settle(0.8)
                live.close()
                try await settle(1.0)
                let s = server.all
                let ok = events.reconnected.isEmpty && events.closed.isEmpty && s.count == 3 && s[2].cancelled
                report("R7b close while a later attempt is set up", ok, describe(server, events))
            }
        } catch {
            print("FAIL resume: \(error)")
            return false
        }
        return allOK
    }
}
