import Foundation
import StandCore

/// Maintained acceptance checks: real session control with deterministic voice/brain
/// connections, optionally followed by an actual Floor process on a scratch home.
/// No microphone, speakers, provider key or inference call is used by these checks.
enum SyntheticsProbe {
    static func check(_ value: @autoclosure () -> Bool, _ message: String) throws {
        if !value() { throw StandError("Synthetics check failed: " + message) }
    }

    static func wait(_ message: String, _ condition: () -> Bool) async throws {
        for _ in 0..<300 {
            if condition() { return }
            try await Task.sleep(nanoseconds: 10_000_000)
        }
        throw StandError("Synthetics check timed out: " + message)
    }

    static func run(arguments: [String], root: URL) async throws {
        if arguments.contains("--expect-session-refusal") {
            let brain = SyntheticsBrain(command: ["/usr/bin/false"], home: "fixture", keyFile: "fixture", brief: "fixture")
            let problem = await brain.start()
            try check(problem?.contains("outside an employee work session") == true, "never strip an employee run fence")
            print("PASS employee work-session refusal before any child process")
            return
        }
        try await sessionChecks(root: root)
        try await sheetChecks(root: root)
        func option(_ key: String) -> String? {
            arguments.firstIndex(of: key).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if let python = option("--fixture-python") { try await protocolChecks(python: python) }
        if let python = option("--floor-python"), let home = option("--floor-home"), let key = option("--floor-key") {
            if arguments.contains("--expect-refused") {
                let brain = SyntheticsBrain(command: [python, "-m", "synthetics"], home: home, keyFile: key,
                                             brief: "Introduce yourself")
                defer { brain.stop() }
                let problem = await brain.start()
                try check(problem?.contains("not enabled") == true, "disabled Floor must refuse without becoming Stand")
                print("PASS actual Floor opt-in refusal")
            } else { try await floorChecks(python: python, home: home, key: key, expectedMemory: option("--expected-memory")) }
        }
        print("PASS Synthetics voice authority and meeting connection checks")
    }

    private static func sessionChecks(root: URL) async throws {
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appendingPathComponent("stand-voice-check-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: scratch) }
        for name in ["identity", "prompts", "talks"] {
            try manager.createSymbolicLink(at: scratch.appendingPathComponent(name), withDestinationURL: root.appendingPathComponent(name))
        }
        let employee = ProbeEmployee(), voice = ProbeVoice(), played = Counter()
        let humanQuestions = Counter()
        var settings = StandSession.Settings()
        settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
        settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
        settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
        let session = StandSession(root: scratch, label: "synthetics-check", settings: settings,
                                   brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                   voiceKey: { "fixture-no-provider-call" })
        session.onSpeech = { data in played.add(data.count) }
        session.onUpdate = { update in
            if case .askingHuman = update { humanQuestions.add(1) }
        }
        try await session.open()
        defer { session.closeAndWait(reason: "fixture finished") }
        try check(voice.employeeResponses && !voice.askHuman, "voice must use employee response mode without a second human-answer path")
        try check(voice.instructions.contains("every substantive answer") && voice.instructions.contains("You are Aster"), "employee identity and response contract")
        try check(!voice.instructions.contains("# Your character") && !voice.instructions.contains("Stan is you"), "no inherited Stand personality")
        try check(session.speakerName == "Aster", "transcript attribution")
        voice.emit(.askHuman(id: "rogue-question", question: "A question invented by the voice")); _ = session.log
        try check(humanQuestions.value == 0, "the voice cannot create its own human questions")

        let pcm = Data(count: 4800)
        voice.emit(.said("independent content")); voice.emit(.audio(pcm))
        _ = session.log // drain the real session queue
        try check(played.value == 0 && session.lines.isEmpty, "unrequested voice output must never play or become a spoken line")
        voice.emit(.lookUp(id: "one", question: "Introduce yourself"))
        voice.emit(.turnComplete) // tool-call generation may finish before its result
        voice.emit(.audio(pcm))
        _ = session.log
        try check(played.value == 0, "no speech while the employee is thinking")
        try await wait("first employee answer") { voice.responseCount > 0 }
        voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete)
        _ = session.log
        try check(played.value == pcm.count, "correlated employee answer permits its voice turn")
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == pcm.count, "a completed turn cannot reuse its permit")

        for (number, boundary) in [LiveEvent.interrupted, .reconnected("fixture")].enumerated() {
            let before = voice.responseCount
            voice.emit(.lookUp(id: "cut-\(number)", question: "A response"))
            try await wait("response before boundary") { voice.responseCount > before }
            voice.emit(boundary); voice.emit(.audio(pcm)); _ = session.log
            try check(played.value == pcm.count, "interruption/reconnection revokes permission")
        }
        let beforeCorrection = voice.responseCount
        voice.emit(.lookUp(id: "corrected", question: "Old question")); _ = session.log
        session.tell("A correction before the response"); _ = session.log
        try await wait("overtaken response") { voice.responseCount > beforeCorrection }
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == pcm.count, "a panel correction invalidates an earlier response")
        let beforeFailure = voice.responseCount
        voice.emit(.lookUp(id: "fail", question: "fail"))
        try await wait("failed response") { voice.responseCount > beforeFailure }
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == pcm.count, "a failed employee cannot become a voice fallback")
        session.tell("A panel correction"); _ = session.log
        voice.emit(.heard("An unidentified person in the room")); _ = session.log
        try await wait("observations") { employee.observationCount >= 3 }

        // The same maintained session remains unrestricted when it has no employee brain.
        let ordinaryVoice = ProbeVoice(), ordinaryPlayed = Counter()
        let ordinary = StandSession(root: scratch, label: "ordinary-check", settings: settings,
                                     brainFactory: { nil }, voiceFactory: { callback in ordinaryVoice.callback = callback; return ordinaryVoice },
                                     voiceKey: { "fixture-no-provider-call" })
        try await ordinary.open()
        defer { ordinary.closeAndWait(reason: "fixture finished") }
        ordinary.onSpeech = { ordinaryPlayed.add($0.count) }
        ordinaryVoice.emit(.said("I am Stand.")); ordinaryVoice.emit(.audio(pcm)); _ = ordinary.log
        try check(ordinaryPlayed.value == pcm.count && !ordinaryVoice.employeeResponses, "ordinary Stand must keep its existing voice path")
        employee.onMeetingEnded?("fixture connection loss")
        _ = session.log
        try check(session.closed, "employee connection loss must close the voice session")
        print("PASS real StandSession: denied independent audio, correlated answer, one turn, cancellation boundaries, failure, observations and ordinary-mode guard")
    }

    /// Stand #5 trial: the opt-in employee-written sheet (syntheticsSheet, off by default).
    private static func sheetChecks(root: URL) async throws {
        // The gate without a sheet behaves as before: nothing plays without a correlated answer.
        var plain = EmployeeSpeechGate()
        try check(!plain.mayPlay(lookUpOutstanding: false) && !plain.fromSheet(lookUpOutstanding: false), "no sheet: nothing may play unasked")
        plain.request("a"); try check(!plain.mayPlay(lookUpOutstanding: true), "no sheet: nothing while asking")
        try check(!plain.authorize("b") && !plain.mayPlay(lookUpOutstanding: true), "no sheet: a wrong id permits nothing")
        try check(plain.authorize("a") && plain.mayPlay(lookUpOutstanding: true) && plain.mayPlay(lookUpOutstanding: false)
                  && !plain.fromSheet(lookUpOutstanding: false), "no sheet: the correlated answer permits one turn")
        plain.voiceTurnEnded(); try check(!plain.mayPlay(lookUpOutstanding: false), "no sheet: the permit ends with the turn")
        // With a sheet: idle turns may play from it, never while a look-up is outstanding.
        var gate = EmployeeSpeechGate(sheet: true)
        try check(gate.mayPlay(lookUpOutstanding: false) && gate.fromSheet(lookUpOutstanding: false), "sheet: an idle turn may play from the sheet")
        try check(!gate.mayPlay(lookUpOutstanding: true) && !gate.fromSheet(lookUpOutstanding: true), "sheet: nothing from the sheet while the session has a look-up outstanding")
        gate.request("q"); try check(!gate.mayPlay(lookUpOutstanding: true) && !gate.fromSheet(lookUpOutstanding: false), "sheet: nothing from the sheet while a look-up is requested")
        try check(gate.authorize("q") && gate.mayPlay(lookUpOutstanding: false) && !gate.fromSheet(lookUpOutstanding: false), "sheet: an answered turn is not a sheet turn")
        gate.voiceTurnEnded(); try check(gate.fromSheet(lookUpOutstanding: false), "sheet: after the answered turn, sheet mode again")
        gate.request("r"); gate.revoke()
        try check(!gate.mayPlay(lookUpOutstanding: true) && !gate.fromSheet(lookUpOutstanding: true),
                  "sheet: a revoked turn permit with the look-up still outstanding permits nothing")
        try check(gate.fromSheet(lookUpOutstanding: false), "sheet: once no look-up is outstanding, the sheet again")

        try check(StandSession.acceptedSheet("NONE") == nil && StandSession.acceptedSheet("none.") == nil
                  && StandSession.acceptedSheet("  \n") == nil, "NONE or nothing is no sheet")
        try check(StandSession.acceptedSheet(String(repeating: "x", count: StandSession.sheetLimit + 1)) == nil, "an oversized sheet is no sheet")
        try check(StandSession.acceptedSheet(" I am Aster.\n") == "I am Aster.", "a short sheet is kept as written")
        try check(BrainSettings.load(root: URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stand-no-settings-" + UUID().uuidString)).syntheticsSheet == false,
                  "the sheet is off by default")
        let settingsDir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stand-settings-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: settingsDir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: settingsDir) }
        try Data("{\"connectionMode\": \"synthetics\"}\n".utf8).write(to: settingsDir.appendingPathComponent("brain.json"))
        try check(BrainSettings.load(root: settingsDir).syntheticsSheet == false, "a settings file without the key leaves the sheet off")

        // Instructions: byte-identical without a sheet; with one, the sheet and its limits.
        let identity = EmployeeVoiceIdentity(name: "Aster", persona: "You are Aster, an engineer.", aliases: ["A"])
        let expected = try String(contentsOf: root.appendingPathComponent("prompts/synthetics-voice.md"), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .replacingOccurrences(of: "{name}", with: "Aster").replacingOccurrences(of: "{persona}", with: "You are Aster, an engineer.")
            .replacingOccurrences(of: "{aliases}", with: "A")
        let without = try Project.instructions(root: root, talk: "", identity: identity)
        try check(without == expected, "no sheet: the voice instructions are unchanged")
        let with = try Project.instructions(root: root, talk: "", identity: identity, sheet: "Aster works on the Larch release.")
        try check(with.hasPrefix(expected) && with.contains("Aster works on the Larch release."), "sheet: the voice gets the sheet")
        try check(with.contains("Never make a commitment, promise, or agreement to an action")
                  && with.contains("always go through `look_it_up`")
                  && with.contains("While a `look_it_up` call is outstanding, do not speak from the sheet"), "sheet: commitments always go through the employee")
        let request = try String(contentsOf: root.appendingPathComponent("prompts/synthetics-sheet-request.txt"), encoding: .utf8)
        try check(request.contains("without a re-check") && request.contains("Leave out commitments")
                  && request.contains("answer only NONE"), "sheet request: spoken unchecked, stable facts only, NONE allowed")

        // A real StandSession with the setting on.
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appendingPathComponent("stand-sheet-check-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: scratch) }
        for name in ["identity", "prompts", "talks"] {
            try manager.createSymbolicLink(at: scratch.appendingPathComponent(name), withDestinationURL: root.appendingPathComponent(name))
        }
        try Data("{\"syntheticsSheet\": true}\n".utf8).write(to: scratch.appendingPathComponent("brain.json"))
        let employee = ProbeEmployee(), voice = ProbeVoice(), played = Counter()
        var settings = StandSession.Settings()
        settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
        settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
        settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
        let session = StandSession(root: scratch, label: "sheet-check", settings: settings,
                                   brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                   voiceKey: { "fixture-no-provider-call" })
        session.onSpeech = { data in played.add(data.count) }
        try await session.open()
        defer { session.closeAndWait(reason: "fixture finished") }
        try check(voice.instructions.contains("# The employee's sheet") && voice.instructions.contains("I am Aster, the engineer."),
                  "the employee's own sheet reaches the voice")
        try check(session.log.contains { $0.type == "synthetics_sheet" && ($0.detail ?? "").contains("characters") }, "the sheet is logged")
        let pcm = Data(count: 4800)
        voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete)
        _ = session.log
        try check(played.value == pcm.count, "sheet: a turn from the sheet plays without a look-up")
        try check(session.log.contains { $0.type == "from_sheet" && $0.detail == "I am Aster, the engineer." }, "sheet: the turn is logged from_sheet")
        voice.emit(.lookUp(id: "deep", question: "What did you decide yesterday?"))
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == pcm.count, "sheet: nothing plays while the look-up is outstanding")
        try await wait("employee answer") { voice.responseCount > 0 }
        voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete)
        _ = session.log
        try check(played.value == 2 * pcm.count, "sheet: the answered turn plays")
        try check(session.log.filter { $0.type == "from_sheet" }.count == 1, "sheet: an answered turn is not logged from_sheet")
        voice.emit(.said("I work on the Larch release.")); voice.emit(.audio(pcm)); voice.emit(.interrupted)
        _ = session.log
        try check(session.log.contains { $0.type == "from_sheet" && $0.detail == "(cut off) I work on the Larch release." },
                  "sheet: an interrupted sheet turn is logged from_sheet too")
        try check(employee.spokenObservations.contains { $0.text == "I work on the Larch release." && !$0.played && $0.cutAt != nil },
                  "sheet: an interrupted sheet turn reaches the employee as spoken, not played, with its cut time")
        try await outstandingChecks(root: root)
        print("PASS sheet trial: off by default, unchanged without a sheet, sheet turns only while no look-up is outstanding, logged from_sheet, cut turns passed back as spoken")
    }

    /// B1 (Rowan, stand#6): whatever ends a turn's permit, a sheet turn must not play while the
    /// employee is still answering a look-up. One fresh session per disturbance, a slow employee.
    private static func outstandingChecks(root: URL) async throws {
        let disturbances: [(String, (ProbeVoice) -> Void)] = [
            ("interrupted", { $0.emit(.interrupted) }),
            ("second look-up", { $0.emit(.lookUp(id: "second", question: "slow: and the week before?")) }),
            ("reconnected", { $0.emit(.reconnected("fixture reconnect")) }),
        ]
        var failed: [String] = []
        for (name, disturb) in disturbances {
            let manager = FileManager.default
            let scratch = manager.temporaryDirectory.appendingPathComponent("stand-outstanding-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
            defer { try? manager.removeItem(at: scratch) }
            for dir in ["identity", "prompts", "talks"] {
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: root.appendingPathComponent(dir))
            }
            try Data("{\"syntheticsSheet\": true}\n".utf8).write(to: scratch.appendingPathComponent("brain.json"))
            let employee = ProbeEmployee(), voice = ProbeVoice(), played = Counter()
            var settings = StandSession.Settings()
            settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
            settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
            settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
            let session = StandSession(root: scratch, label: "outstanding-check", settings: settings,
                                       brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                       voiceKey: { "fixture-no-provider-call" })
            session.onSpeech = { data in played.add(data.count) }
            try await session.open()
            let pcm = Data(count: 4800)
            voice.emit(.lookUp(id: "deep", question: "slow: What did you decide yesterday?"))
            _ = session.log
            disturb(voice)
            _ = session.log
            voice.emit(.said("We decided to ship Friday.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete)
            _ = session.log
            let bytes = played.value
            let sheetTurns = session.log.filter { $0.type == "from_sheet" }.count
            let stillAnswering = employee.answering
            let ok = bytes == 0 && sheetTurns == 0 && stillAnswering
            print("\(ok ? "PASS" : "FAIL") outstanding \(name): played \(bytes) bytes, from_sheet \(sheetTurns), employee still answering \(stillAnswering)")
            if !ok { failed.append(name) }
            session.closeAndWait(reason: "fixture finished")
        }
        try check(failed.isEmpty, "sheet: nothing from the sheet while the employee is still answering (failed: \(failed.joined(separator: ", ")))")
    }

    private static func floorChecks(python: String, home: String, key: String, expectedMemory: String?) async throws {
        let brain = SyntheticsBrain(command: [python, "-m", "synthetics"], home: home, keyFile: key,
                                     brief: "Introduce yourself and discuss the team.")
        if let problem = await brain.start() { throw StandError(problem) }
        defer { brain.stop() }
        try check(brain.identity?.name == "Aster", "actual Floor identity")
        // Before the voice connects nothing has been heard or noted: the employee must still answer.
        let early = try await brain.answer("Before the meeting opens: anything to prepare?")
        try check(!early.isEmpty, "actual Floor answers an ask before any heard line")
        print("PASS actual Floor answered an ask sent before any heard or note line")
        brain.observe(.heard("A question from an unidentified speaker"))
        brain.observe(.note("The panel supplied this correction"))
        let answer = try await brain.answer("Introduce yourself")
        try check(answer.contains("Aster"), "actual Floor answer")
        if let expectedMemory {
            let recalled = try await brain.answer("What project code name is stored in your memory? Use memory_search to check it.")
            try check(recalled.contains(expectedMemory), "employee must retrieve its durable memory")
            print("PASS employee response retrieved the expected durable memory")
        }
        brain.observe(.spoken(answer, played: false, cutAt: nil))
        brain.observe(.spoken(answer, played: true, cutAt: nil))
        let slow = Task { try await brain.answer("slow fixture request") }
        try await Task.sleep(nanoseconds: 50_000_000)
        brain.giveUp()
        do { _ = try await slow.value; throw StandError("Cancelled Floor request returned an answer") }
        catch let error as StandError {
            try check(!error.description.contains("returned an answer"), error.description)
        }
        let ended = await brain.end()
        try check(ended, "actual Floor process must finish its normal end")
        print("PASS actual Floor process: identity, observations, answer and cancellation; awaiting normal end/wrap in the fixture driver")
    }

    private static func protocolChecks(python: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stand-floor-protocol-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("floor.py")
        try #"""
import json,sys,os
assert not any(key.startswith(("ANTHROPIC_","CLAUDE_CODE_","OPENAI_","CODEX_")) for key in os.environ)
mode=sys.argv[1]
def emit(**item):
    print(json.dumps(dict(v=1,**item)),flush=True)
first=json.loads(sys.stdin.readline())
if mode=="denied":
    emit(type="error",message="meetings are not enabled")
    raise SystemExit(2)
if mode=="malformed":
    print("not json",flush=True)
    raise SystemExit(2)
if mode=="bool-version":
    print(json.dumps(dict(v=True,type="ready",name="Aster",persona="Aster")),flush=True)
else:
    emit(type="waiting")
    emit(type="ready",name="Aster",persona="You are Aster.",aliases=[])
for raw in sys.stdin:
    line=json.loads(raw)
    if line["type"]=="end":
        emit(type="ended")
        break
    if line["type"]!="ask": continue
    if mode=="crash": raise SystemExit(3)
    if mode=="timeout": continue
    if mode=="stale":
        emit(type="stale",id=line["id"])
    elif mode=="wrong-rev":
        emit(type="answer",id=line["id"],rev=line["rev"]+1,text="wrong revision")
    else:
        if mode=="old-id": emit(type="answer",id="old",rev=line["rev"],text="old answer")
        emit(type="answer",id=line["id"],rev=line["rev"],text="fresh answer")
"""#.write(to: script, atomically: true, encoding: .utf8)
        for mode in ["denied", "malformed", "bool-version", "stale", "wrong-rev", "crash", "timeout", "old-id"] {
            let brain = SyntheticsBrain(command: [python, script.path, mode], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 1, answerSeconds: 0.08)
            let problem = await brain.start()
            if ["denied", "malformed", "bool-version"].contains(mode) {
                try check(problem != nil, "bad startup must fail closed: " + mode)
            } else {
                try check(problem == nil, "valid startup: " + mode)
                if mode == "old-id" {
                    let answer = try await brain.answer("current")
                    try check(answer == "fresh answer", "old response ID must never win")
                    let cancelled = Task { () throws -> String in
                        await Task.yield()
                        return try await brain.answer("cancel before registration")
                    }
                    cancelled.cancel()
                    do { _ = try await cancelled.value; throw StandError("pre-cancelled task returned content") }
                    catch is CancellationError {}
                } else {
                    do { _ = try await brain.answer("current"); throw StandError("invalid response returned content: " + mode) }
                    catch let error as StandError {
                        try check(!error.description.contains("returned content"), error.description)
                    }
                }
            }
            let ended = await brain.end()
            try check(ended, "owned fixture process must exit: " + mode)
        }
        print("PASS Floor client: refused/malformed startup, bool version, stale/old IDs, wrong revision, crash, timeout and pre-registration cancellation")
    }

    private final class Counter {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
        func add(_ value: Int) { lock.lock(); defer { lock.unlock() }; count += value }
    }

    private final class ProbeEmployee: EmployeeBrain {
        var onAsk: (@Sendable (BrainAsk) async -> Bool)?
        var onActivity: (@Sendable (String) -> Void)?
        var onMeetingEnded: (@Sendable (String) -> Void)?
        let summary = "fixture employee"
        let identity: EmployeeVoiceIdentity? = .init(name: "Aster", persona: "You are Aster, an engineer.", aliases: [])
        private let lock = NSLock()
        private var observed = 0
        var observationCount: Int { lock.lock(); defer { lock.unlock() }; return observed }
        private var spoken: [(text: String, played: Bool, cutAt: Double?)] = []
        private var inFlight = 0
        var spokenObservations: [(text: String, played: Bool, cutAt: Double?)] { lock.lock(); defer { lock.unlock() }; return spoken }
        var answering: Bool { lock.lock(); defer { lock.unlock() }; return inFlight > 0 }
        func observe(_ observation: MeetingObservation) {
            lock.lock(); defer { lock.unlock() }; observed += 1
            if case .spoken(let text, let played, let cutAt) = observation { spoken.append((text, played, cutAt)) }
        }
        func start() async -> String? { nil }
        func stop() {}
        func giveUp() {}
        private func began() { lock.lock(); defer { lock.unlock() }; inFlight += 1 }
        private func ended() { lock.lock(); defer { lock.unlock() }; inFlight -= 1 }
        func answer(_ question: String) async throws -> String {
            began(); defer { ended() }
            // "slow:" questions stand for an employee still working when the room moves on.
            try await Task.sleep(nanoseconds: question.contains("slow:") ? 3_000_000_000 : 50_000_000)
            if question == "fail" { throw StandError("fixture failure") }
            return "I am Aster, the engineer."
        }
    }

    private final class ProbeVoice: VoiceConnection {
        var callback: ((LiveEvent) -> Void)?
        var employeeResponses = false, askHuman = false
        var instructions = ""
        private let lock = NSLock()
        private var responses = 0
        var responseCount: Int { lock.lock(); defer { lock.unlock() }; return responses }
        func emit(_ event: LiveEvent) { callback?(event) }
        func connect(apiKey: String, instructions: String, model: String, voice: String,
                     lookUp: String?, quiet: String?, askHuman: String?, showPage: String?, scrollPage: String?,
                     floor: Bool, marksActivity: Bool, context: (limit: Int, keep: Int)?, employeeResponses: Bool) async throws {
            self.instructions = instructions; self.employeeResponses = employeeResponses; self.askHuman = askHuman != nil
        }
        func respond(lookUp id: String, answer: String, quietly: Bool) { lock.lock(); defer { lock.unlock() }; responses += 1 }
        func respond(askHuman id: String, result: String, aloud: Bool) {}
        func respond(showPage id: String, result: String) {}
        func respond(scrollPage id: String, result: String) {}
        func sendMicrophone(_ pcm: Data) {}
        func activity(started: Bool) {}
        func instruct(_ text: String) {}
        func nudge(_ text: String) {}
        func inform(_ text: String) {}
        func close() {}
    }
}
