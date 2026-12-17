import Foundation
import StandCore
import StandAvatar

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
        // A sheet failure is reported after the Floor client checks, so one run shows both.
        var sheetFailure: Error?
        do { try await sheetChecks(root: root) } catch { print(error); sheetFailure = error }
        do { try await hearingChecks(root: root) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        do { try await verbatimChecks(root: root) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        do { try await sayChecks(root: root) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        do { try await supersedeChecks(root: root) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        do { try await overtakenChecks(root: root) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        do { try await pauseChecks(root: root) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        // stand#13: resuming after a goAway or a drop, against a scripted server.
        if !(await ResumeProbe.checks()) && sheetFailure == nil { sheetFailure = StandError("Synthetics check failed: resume (see FAIL lines)") }
        func option(_ key: String) -> String? {
            arguments.firstIndex(of: key).flatMap { arguments.indices.contains($0 + 1) ? arguments[$0 + 1] : nil }
        }
        if let python = option("--fixture-python") {
            try await protocolChecks(python: python)
            do { try await sayProtocolChecks(python: python) } catch { print(error); if sheetFailure == nil { sheetFailure = error } }
        }
        if let sheetFailure { throw sheetFailure }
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
            try manager.createSymbolicLink(at: scratch.appendingPathComponent(name), withDestinationURL: Project.file(name, root: root))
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
        let avatar = AvatarAudioTimeline()
        session.onSpeech = { data in
            played.add(data.count)
            avatar.enqueue(data, at: 10)
        }
        session.onFlush = { avatar.flush() }
        session.onUpdate = { update in
            if case .askingHuman = update { humanQuestions.add(1) }
        }
        try await session.open()
        defer { session.closeAndWait(reason: "fixture finished") }
        try check(voice.employeeResponses && !voice.askHuman, "voice must use employee response mode without a second human-answer path")
        try check(voice.instructions.contains("every substantive answer") && voice.instructions.contains("You are Aster"), "employee identity and response contract")
        try check(!voice.instructions.contains("# Your character") && !voice.instructions.contains("Stan is you"), "no inherited Stand personality")
        try check(session.speakerName == "Aster", "transcript attribution")
        try check(session.speakerIdentity?.appearance.accent == "#22C55E"
                  && session.speakerIdentity?.role == "Engineer", "public employee face identity")
        voice.emit(.askHuman(id: "rogue-question", question: "A question invented by the voice")); _ = session.log
        try check(humanQuestions.value == 0, "the voice cannot create its own human questions")

        let pcm = PCM.data([Int16](repeating: 10_000, count: 2400))
        // The permitted answer is still sounding at the boundaries below (ten seconds), so what they
        // cut is speech being heard: with only 0.1 s it had often run out before the look-up was
        // answered, the boundary counted as a dropped turn, and the face check raced the clock.
        let answer = PCM.data([Int16](repeating: 10_000, count: 240_000))
        voice.emit(.said("independent content")); voice.emit(.audio(pcm))
        _ = session.log // drain the real session queue
        try check(played.value == 0 && session.lines.isEmpty, "unrequested voice output must never play or become a spoken line")
        try check(avatar.mouthLevel(at: 10.01) == 0, "unpermitted speech must never animate the face")
        voice.emit(.lookUp(id: "one", question: "Introduce yourself"))
        voice.emit(.turnComplete) // tool-call generation may finish before its result
        voice.emit(.audio(pcm))
        _ = session.log
        try check(played.value == 0, "no speech while the employee is thinking")
        try await wait("first employee answer") { voice.responseCount > 0 }
        voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(answer)); voice.emit(.turnComplete)
        _ = session.log
        try check(played.value == answer.count, "correlated employee answer permits its voice turn")
        try check(avatar.mouthLevel(at: 10.01) > 0, "permitted playback supplies the face envelope")
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == answer.count, "a completed turn cannot reuse its permit")

        for (number, boundary) in [LiveEvent.interrupted, .reconnected("fixture")].enumerated() {
            let before = voice.responseCount
            voice.emit(.lookUp(id: "cut-\(number)", question: "A response"))
            try await wait("response before boundary") { voice.responseCount > before }
            voice.emit(boundary); voice.emit(.audio(pcm)); _ = session.log
            try check(played.value == answer.count, "interruption/reconnection revokes permission")
            try check(avatar.mouthLevel(at: 10.01) == 0, "interruption/reconnection clears the face envelope")
        }
        let beforeCorrection = voice.responseCount
        voice.emit(.lookUp(id: "corrected", question: "Old question")); _ = session.log
        session.tell("A correction before the response"); _ = session.log
        try await wait("overtaken response") { voice.responseCount > beforeCorrection }
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == answer.count, "a panel correction invalidates an earlier response")
        let beforeFailure = voice.responseCount
        voice.emit(.lookUp(id: "fail", question: "fail"))
        try await wait("failed response") { voice.responseCount > beforeFailure }
        voice.emit(.audio(pcm)); _ = session.log
        try check(played.value == answer.count, "a failed employee cannot become a voice fallback")
        session.tell("A panel correction"); _ = session.log
        voice.emit(.heard("An unidentified person in the room")); _ = session.log
        try await wait("observations") { employee.observationCount >= 3 }

        // R8 (stand#13): a look-up still outstanding when the connection is resumed. The resumed
        // conversation never issued its id: no tool response goes to it, and both ends are logged.
        do {
            voice.emit(.lookUp(id: "r8", question: "slow: when did M2 ship?"))
            voice.emit(.reconnected("fixture goAway"))
            var waited = 0
            while waited < 600, !session.log.contains(where: { $0.type == "lookup_answer_after_resume" }) {
                try await Task.sleep(nanoseconds: 10_000_000); waited += 1
            }
            try await Task.sleep(nanoseconds: 100_000_000)
            let log = session.log
            let lost = log.filter { $0.type == "lookup_lost_on_resume" }.map { $0.detail ?? "" }
            let after = log.filter { $0.type == "lookup_answer_after_resume" }.map { $0.detail ?? "" }
            let sent = voice.respondedIds.filter { $0 == "r8" }.count
            let ok = lost == ["slow: when did M2 ship?"] && after.count == 1 && !after[0].contains("Aster") && after[0].contains("characters") && sent == 0
            print("\(ok ? "PASS" : "FAIL") resume R8 look-up outstanding across a resume: tool responses to r8 \(sent), lost \(lost), answer after resume \(after)")
            try check(ok, "R8: a look-up outstanding across a resume is logged and gets no tool response")
        }

        // R8n (stand#13): the same look-up across a resume without an employee brain. The answer
        // is lost by design here too: no "still looking" and no answer goes to the resumed
        // conversation, and both ends are logged.
        do {
            var plainSettings = settings
            plainSettings.lookUpPatience = 0.3 // the resume comes first; the slow notice is due after it
            let plainVoice = ProbeVoice(), plainBrain = ProbePlainBrain()
            let plain = StandSession(root: scratch, label: "r8-plain-check", settings: plainSettings,
                                     brainFactory: { plainBrain }, voiceFactory: { callback in plainVoice.callback = callback; return plainVoice },
                                     voiceKey: { "fixture-no-provider-call" })
            try await plain.open()
            defer { plain.closeAndWait(reason: "fixture finished") }
            try check(!plainVoice.employeeResponses, "R8n runs in non-employee mode")
            plainVoice.emit(.lookUp(id: "r8n", question: "slow: when did M2 ship?"))
            plainVoice.emit(.reconnected("fixture goAway"))
            var waited = 0
            while waited < 600, !plain.log.contains(where: { $0.type == "lookup_answer_after_resume" }) {
                try await Task.sleep(nanoseconds: 10_000_000); waited += 1
            }
            try await Task.sleep(nanoseconds: 100_000_000)
            let log = plain.log
            let lost = log.filter { $0.type == "lookup_lost_on_resume" }.map { $0.detail ?? "" }
            let after = log.filter { $0.type == "lookup_answer_after_resume" }.map { $0.detail ?? "" }
            let slow = log.filter { $0.type == "lookup_slow" }.count
            let sent = plainVoice.respondedIds.filter { $0 == "r8n" }.count
            let ok = lost == ["slow: when did M2 ship?"] && after.count == 1 && !after[0].contains("Aster") && after[0].contains("characters") && sent == 0 && slow == 0
            print("\(ok ? "PASS" : "FAIL") resume R8n non-employee look-up across a resume: tool responses to r8n \(sent), slow notices \(slow), lost \(lost), answer after resume \(after)")
            try check(ok, "R8n: without an employee, a look-up across a resume is logged and gets no tool response")
        }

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
        let expected = try String(contentsOf: Project.file("prompts/synthetics-voice.md", root: root), encoding: .utf8)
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
        let request = try String(contentsOf: Project.file("prompts/synthetics-sheet-request.txt", root: root), encoding: .utf8)
        try check(request.contains("without a re-check") && request.contains("Leave out commitments")
                  && request.contains("answer only NONE"), "sheet request: spoken unchecked, stable facts only, NONE allowed")

        // A real StandSession with the setting on.
        let manager = FileManager.default
        let scratch = manager.temporaryDirectory.appendingPathComponent("stand-sheet-check-" + UUID().uuidString, isDirectory: true)
        try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
        defer { try? manager.removeItem(at: scratch) }
        for name in ["identity", "prompts", "talks"] {
            try manager.createSymbolicLink(at: scratch.appendingPathComponent(name), withDestinationURL: Project.file(name, root: root))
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
        // Logged once its playback has run out (stand#8), not when generation ends.
        try await wait("from_sheet after playback") { session.log.contains { $0.type == "from_sheet" && $0.detail == "I am Aster, the engineer." } }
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
        try await withdrawChecks(root: root)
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
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: Project.file(dir, root: root))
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

    /// stand#18: a look_it_up that arrives while another is pending. The newest ask wins: the
    /// pending one is superseded (its call answered quietly at once, its answer dropped when it
    /// lands), and the new one waits, unsent, until the employee is free. Never two asks in flight.
    private static func supersedeChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") supersede \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        func meeting(sheet: Bool = false, limit: Double? = nil, prepare: @escaping (ProbeEmployee) -> Void = { _ in }) async throws -> SheetMeeting {
            try await SheetMeeting(root: root, sheetSetting: sheet, lookUpLimit: limit, prepare: { e in e.slowSeconds = 1.0; prepare(e) })
        }
        func asked(_ m: SheetMeeting) -> [String] { m.employee.questions.filter { $0.purpose != "sheet" }.map(\.question) }
        func responses(_ m: SheetMeeting, _ id: String) -> [(answer: String, quietly: Bool)] {
            m.voice.lookUpResponses.filter { $0.id == id }.map { ($0.answer, $0.quietly) }
        }
        func idle(_ m: SheetMeeting) -> Int { m.idleTurn("Here is what I found.") }
        /// Waits up to 3 s; a case that never gets there fails on its own line, and the next case still runs.
        func until(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<300 { if condition() { return true }; try? await Task.sleep(nanoseconds: 10_000_000) }
            return false
        }

        // Q1: A pending, B arrives. B is logged on arrival, A is superseded and answered quietly at
        // once; B goes to the employee only after A lands, and B's answer plays. A's words never play.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a1", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b1", question: "When did M2 ship?")); _ = m.session.log
            let aAtOnce = responses(m, "a1")
            let calls = m.entries("lookup_call")
            let askedEarly = asked(m)
            _ = await until { responses(m, "b1").count == 1 }
            let played = idle(m)
            let sent = m.entries("lookup_sent")
            let ok = calls.count == 2 && calls[0].contains("a1") && calls[1].contains("b1") && calls[1].contains("When did M2 ship?")
                && aAtOnce.count == 1 && aAtOnce[0].quietly && askedEarly == ["slow: did M2 slip?"]
                && asked(m) == ["slow: did M2 slip?", "When did M2 ship?"] && m.employee.mostAtOnce == 1
                && m.entries("lookup_superseded") == ["slow: did M2 slip?"] && played == 4800
                && responses(m, "a1").count == 1 && m.entries("employee_response_unavailable").isEmpty
                && sent.count == 1 && sent[0].hasPrefix("after ") && sent[0].hasSuffix(" s: When did M2 ship?")
            report("Q1 newest ask waits, then is answered and played", ok,
                   "calls \(calls), a1 at once \(aAtOnce.count), asked \(asked(m)), most at once \(m.employee.mostAtOnce), played \(played), sent \(sent), unavailable \(m.entries("employee_response_unavailable"))")
        }

        // Q2: exactly one tool response per call id, and the superseded one's before its answer lands;
        // the superseded answer is logged by length only.
        do {
            let m = try await meeting(); defer { m.close() }
            m.employee.replyText = "Aster's private words"
            m.voice.emit(.lookUp(id: "a2", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b2", question: "When did M2 ship?")); _ = m.session.log
            let early = m.voice.respondedIds
            _ = await until { responses(m, "b2").count == 1 }
            try await Task.sleep(nanoseconds: 100_000_000)
            let dropped = m.entries("lookup_answer_superseded")
            let ids = m.voice.respondedIds
            let ok = early == ["a2"] && ids.filter { $0 == "a2" }.count == 1 && ids.filter { $0 == "b2" }.count == 1
                && dropped.count == 1 && dropped[0].contains("characters") && !dropped[0].contains("private")
            report("Q2 one tool response per call id", ok, "at once \(early), all \(ids), superseded answer \(dropped)")
        }

        // Q3: A lands while B is still with the employee; B's permit survives A's landing.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a3", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b3", question: "slow: when did M2 ship?")); _ = m.session.log
            _ = await until { asked(m).count == 2 }
            let between = idle(m)
            _ = await until { responses(m, "b3").count == 1 }
            let played = idle(m)
            let ok = between == 0 && played == 4800 && m.entries("employee_response_unavailable").isEmpty
            report("Q3 newest permit survives the superseded answer landing", ok, "played while b3 out \(between), after \(played)")
        }

        // Q4: a third ask replaces the waiting one; only the newest is sent and played.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a4", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b4", question: "When did M2 ship?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "c4", question: "And M3?")); _ = m.session.log
            let bAtOnce = responses(m, "b4")
            _ = await until { responses(m, "c4").count == 1 }
            let played = idle(m)
            try await Task.sleep(nanoseconds: 100_000_000)
            let ok = bAtOnce.count == 1 && bAtOnce[0].quietly && responses(m, "b4").count == 1 && m.entries("lookup_replaced") == ["When did M2 ship?"]
                && asked(m) == ["slow: did M2 slip?", "And M3?"] && played == 4800 && m.entries("lookup_call").count == 3
            report("Q4 a third ask replaces the waiting one", ok, "b4 \(bAtOnce.count) quietly, asked \(asked(m)), played \(played)")
        }

        // Q5: the in-flight ask reaches its limit while one waits: only it is given up; the waiting one goes.
        do {
            let m = try await meeting(limit: 0.8, prepare: { $0.giveUpEndsAnswer = true; $0.slowSeconds = 3 })
            defer { m.close() }
            m.voice.emit(.lookUp(id: "a5", question: "slow: did M2 slip?")); _ = m.session.log
            try await Task.sleep(nanoseconds: 400_000_000)
            m.voice.emit(.lookUp(id: "b5", question: "When did M2 ship?")); _ = m.session.log
            _ = await until { responses(m, "b5").count == 1 }
            let played = idle(m)
            let ok = m.employee.gaveUp == 1 && asked(m) == ["slow: did M2 slip?", "When did M2 ship?"] && played == 4800
                && responses(m, "a5").count == 1 && m.employee.mostAtOnce == 1
            report("Q5 in-flight limit gives up only the in-flight ask", ok, "gave up \(m.employee.gaveUp), asked \(asked(m)), played \(played)")
        }

        // Q5w: a waiting ask whose own limit runs out is answered quietly, dropped unsent, logged,
        // and never gives up anything (the in-flight ask, past its own limit, was given up once).
        do {
            let m = try await meeting(limit: 0.5, prepare: { $0.slowSeconds = 1.2 })
            defer { m.close() }
            m.voice.emit(.lookUp(id: "a5w", question: "slow: did M2 slip?")); _ = m.session.log
            try await Task.sleep(nanoseconds: 200_000_000)
            m.voice.emit(.lookUp(id: "b5w", question: "When did M2 ship?")); _ = m.session.log
            _ = await until { !m.entries("lookup_waiting_expired").isEmpty }
            try await Task.sleep(nanoseconds: 1_000_000_000) // a1 lands by now
            let b = responses(m, "b5w")
            let ok = b.count == 1 && b[0].quietly && m.employee.gaveUp == 1 && asked(m) == ["slow: did M2 slip?"]
                && m.entries("lookup_waiting_expired") == ["When did M2 ship?"] && idle(m) == 0
            report("Q5w waiting ask's limit drops it unsent, without giving up", ok, "b5w \(b.count), gave up \(m.employee.gaveUp), asked \(asked(m))")
        }

        // Q6: a hush drops the waiting ask unsent, length only; nothing plays.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a6", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b6", question: "When did M2 ship?")); _ = m.session.log
            m.session.hush(); _ = m.session.log
            let b = responses(m, "b6"), hushDrop = m.entries("lookup_dropped_hush")
            try await Task.sleep(nanoseconds: 1_300_000_000)
            let played = idle(m)
            let ok = b.count == 1 && b[0].quietly && responses(m, "b6").count == 1 && asked(m) == ["slow: did M2 slip?"]
                && hushDrop.count == 1 && hushDrop[0].contains("characters") && !hushDrop[0].contains("M2") && played == 0
            report("Q6 hush drops the waiting ask unsent", ok, "b6 \(b.count), asked \(asked(m)), logged \(hushDrop), played \(played)")
        }

        // Q7: a resume while one waits: both lost, the waiting one never sent and never answered
        // on the new connection (stand#13: no orphan tool response).
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a7", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b7", question: "When did M2 ship?")); _ = m.session.log
            m.voice.emit(.reconnected("fixture goAway")); _ = m.session.log
            try await Task.sleep(nanoseconds: 1_300_000_000)
            let played = idle(m)
            let lost = m.entries("lookup_lost_on_resume")
            let ok = responses(m, "b7").isEmpty && responses(m, "a7").count == 1 && asked(m) == ["slow: did M2 slip?"]
                && lost.sorted() == ["When did M2 ship?", "slow: did M2 slip?"].sorted() && played == 0
            report("Q7 resume loses the waiting ask unsent", ok, "b7 \(responses(m, "b7").count), asked \(asked(m)), lost \(lost), played \(played)")
        }

        // Q8: sheet on; while one ask waits nothing plays from the sheet.
        do {
            let m = try await meeting(sheet: true); defer { m.close() }
            m.voice.emit(.lookUp(id: "a8", question: "slow: did M2 slip?")); _ = m.session.log
            m.voice.emit(.lookUp(id: "b8", question: "slow: when did M2 ship?")); _ = m.session.log
            _ = await until { asked(m).count == 2 }
            let between = idle(m)
            let sheetTurns = m.entries("from_sheet").count
            _ = await until { responses(m, "b8").count == 1 }
            let ok = between == 0 && sheetTurns == 0 && idle(m) == 4800
            report("Q8 nothing from the sheet while an ask waits", ok, "played \(between), from_sheet \(sheetTurns)")
        }

        // Q9: the employee withdraws its sheet while an ask is pending; a second ask still gets through.
        do {
            let m = try await meeting(sheet: true); defer { m.close() }
            m.voice.emit(.lookUp(id: "a9", question: "slow: did M2 slip?")); _ = m.session.log
            m.employee.withdraw(); _ = m.session.log
            m.voice.emit(.lookUp(id: "b9", question: "When did M2 ship?")); _ = m.session.log
            _ = await until { responses(m, "b9").count == 1 }
            let played = idle(m)
            let ok = played == 4800 && asked(m) == ["slow: did M2 slip?", "When did M2 ship?"]
            report("Q9 withdraw while pending, then a second ask", ok, "asked \(asked(m)), played \(played)")
        }

        // Q0: without an employee every call is logged on arrival too.
        do {
            let manager = FileManager.default
            let scratch = manager.temporaryDirectory.appendingPathComponent("stand-supersede-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
            defer { try? manager.removeItem(at: scratch) }
            for dir in ["identity", "prompts", "talks"] {
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: Project.file(dir, root: root))
            }
            var settings = StandSession.Settings()
            settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
            settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
            let voice = ProbeVoice(), brain = ProbePlainBrain()
            let plain = StandSession(root: scratch, label: "supersede-plain-check", settings: settings,
                                     brainFactory: { brain }, voiceFactory: { callback in voice.callback = callback; return voice },
                                     voiceKey: { "fixture-no-provider-call" })
            try await plain.open()
            defer { plain.closeAndWait(reason: "fixture finished") }
            voice.emit(.lookUp(id: "p1", question: "When did M2 ship?"))
            voice.emit(.lookUp(id: "p2", question: "And M3?"))
            let calls = plain.log.filter { $0.type == "lookup_call" }.map { $0.detail ?? "" }
            let ok = !voice.employeeResponses && calls.count == 2 && calls[0].contains("p1") && calls[1].contains("p2")
            report("Q0 non-employee calls are logged on arrival", ok, "calls \(calls)")
        }
        try check(failed.isEmpty, "supersede (stand#18): \(failed.joined(separator: ", "))")
    }

    /// stand#18 residual: room speech overtakes the only answer. The call gets one response that gives the
    /// voice model a turn to ask again (never the answer's words); every other cause keeps today's quiet one.
    /// ProbeVoice calls nothing on its own while its call is pending, as a blocking look_it_up does.
    private static func overtakenChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") overtaken \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        func meeting(sheet: Bool = false, limit: Double? = nil) async throws -> SheetMeeting {
            try await SheetMeeting(root: root, sheetSetting: sheet, lookUpLimit: limit, prepare: { e in
                e.slowSeconds = 0.6; e.replyText = "Aster's private words"
            })
        }
        func asked(_ m: SheetMeeting) -> [String] { m.employee.questions.filter { $0.purpose != "sheet" }.map(\.question) }
        func responses(_ m: SheetMeeting, _ id: String) -> [(answer: String, quietly: Bool)] {
            m.voice.lookUpResponses.filter { $0.id == id }.map { ($0.answer, $0.quietly) }
        }
        func until(_ condition: () -> Bool) async -> Bool {
            for _ in 0..<300 { if condition() { return true }; try? await Task.sleep(nanoseconds: 10_000_000) }
            return false
        }
        let prompt = "The room spoke before the employee's answer arrived, so none of it was said. If the room still wants something from the employee, call look_it_up now with the question as it stands. Don't answer it yourself. Otherwise stay silent."
        func prompted(_ r: [(answer: String, quietly: Bool)]) -> Bool { r.count == 1 && !r[0].quietly && r[0].answer == prompt }
        func silent(_ r: [(answer: String, quietly: Bool)]) -> Bool { r.count == 1 && r[0].quietly && r[0].answer != prompt }

        // R1 (fail-first): A pending, the room speaks, A lands. One response, WHEN_IDLE, with the re-ask text
        // and none of A's words; A's length logged; a turn the model then takes itself is blocked with no
        // second prompt; the model's re-ask B is sent, answered and played.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a1", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            _ = await until { !responses(m, "a1").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            let a = responses(m, "a1")
            let own = m.idleTurn("It shipped, I think.")
            let blocked = m.entries("employee_speech_blocked").count
            m.voice.emit(.lookUp(id: "b1", question: "When did M2 ship?")); _ = m.session.log
            _ = await until { responses(m, "b1").count == 1 }
            let played = m.idleTurn("Here is what I found.")
            try await Task.sleep(nanoseconds: 100_000_000)
            let length = m.entries("lookup_answer_overtaken"), prompts = m.entries("lookup_reask_prompt")
            let words = m.voice.lookUpResponses.contains { $0.answer.contains("private") && $0.id == "a1" }
            let ok = prompted(a) && responses(m, "a1").count == 1 && !words && own == 0 && blocked == 1
                && length.count == 1 && length[0].hasSuffix(" s: 21 characters") && prompts == ["slow: has M2 shipped?"]
                && asked(m) == ["slow: has M2 shipped?", "When did M2 ship?"] && played == 4800
                && m.entries("room_start").count == 1
            report("R1 room speech overtakes the only answer: one re-ask prompt, then the re-ask plays", ok,
                   "a1 \(a.map { ($0.quietly, $0.answer.prefix(30)) }), own turn \(own), blocked \(blocked), logged \(length), prompts \(prompts), asked \(asked(m)), played \(played)")
        }

        // R2: a newer call during the room speech supersedes A as before: no prompt for A, B plays.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a2", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.lookUp(id: "b2", question: "When did M2 ship?")); _ = m.session.log
            _ = await until { responses(m, "b2").count == 1 }
            try await Task.sleep(nanoseconds: 100_000_000)
            let played = m.idleTurn("Here is what I found.")
            let ok = silent(responses(m, "a2")) && responses(m, "b2").count == 1 && !responses(m, "b2")[0].quietly
                && m.entries("lookup_reask_prompt").isEmpty && m.entries("lookup_superseded") == ["slow: has M2 shipped?"] && played == 4800
            report("R2 a newer call supersedes as before, no prompt", ok, "a2 \(responses(m, "a2").map(\.quietly)), prompts \(m.entries("lookup_reask_prompt")), played \(played)")
        }

        // R3: the room speaks, then a hush: quiet, no prompt, nothing plays.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a3", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.session.hush(); _ = m.session.log
            _ = await until { !responses(m, "a3").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            let ok = silent(responses(m, "a3")) && m.entries("lookup_reask_prompt").isEmpty && m.idleTurn("It shipped.") == 0
            report("R3 hush keeps the quiet response", ok, "a3 \(responses(m, "a3").map(\.quietly)), prompts \(m.entries("lookup_reask_prompt"))")
        }

        // R4: the room speaks, then the look-up runs out of time (a failure note): quiet, no prompt, no length.
        do {
            let m = try await meeting(limit: 0.3); defer { m.close() }
            m.voice.emit(.lookUp(id: "a4", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            _ = await until { !responses(m, "a4").isEmpty }
            try await Task.sleep(nanoseconds: 600_000_000)
            let ok = silent(responses(m, "a4")) && m.entries("lookup_reask_prompt").isEmpty && m.entries("lookup_answer_overtaken").isEmpty
                && m.entries("employee_response_unavailable") == ["gave up waiting"]
            report("R4 a failure keeps the quiet response", ok, "a4 \(responses(m, "a4").map(\.quietly)), unavailable \(m.entries("employee_response_unavailable"))")
        }

        // R5: the permit was lost to a note before the room spoke: the room's speech is not its cause; quiet, no prompt.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a5", question: "slow: has M2 shipped?")); _ = m.session.log
            m.session.tell("Keep it short"); _ = m.session.log
            m.roomSpeaks()
            _ = await until { !responses(m, "a5").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            let ok = silent(responses(m, "a5")) && m.entries("lookup_reask_prompt").isEmpty && m.entries("lookup_answer_overtaken").count == 1
            report("R5 a note's revoke keeps the quiet response", ok, "a5 \(responses(m, "a5").map(\.quietly)), prompts \(m.entries("lookup_reask_prompt"))")
        }

        // R5r: the room speaks, then the connection is resumed: the call is lost (stand#13), no response at all.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a5r", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.reconnected("fixture goAway")); _ = m.session.log
            try await Task.sleep(nanoseconds: 900_000_000)
            let ok = responses(m, "a5r").isEmpty && m.entries("lookup_reask_prompt").isEmpty && m.entries("lookup_answer_after_resume").count == 1
            report("R5r a resume keeps no response", ok, "a5r \(responses(m, "a5r").count), prompts \(m.entries("lookup_reask_prompt"))")
        }

        // R6: sheet on: the prompt goes, and nothing from the sheet plays before the re-ask is answered.
        // R6b: the same with the sheet withdrawn in the same window, as in the live run.
        for withdraw in [false, true] {
            let name = withdraw ? "R6b sheet withdrawn in the same window" : "R6 sheet on"
            let m = try await meeting(sheet: true); defer { m.close() }
            m.voice.emit(.lookUp(id: "a6", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            if withdraw { m.employee.withdraw(); _ = m.session.log }
            _ = await until { !responses(m, "a6").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            let own = m.idleTurn("I work on the Larch release.")
            m.voice.emit(.lookUp(id: "b6", question: "When did M2 ship?")); _ = m.session.log
            _ = await until { responses(m, "b6").count == 1 }
            let played = m.idleTurn("Here is what I found.")
            let sheetTurns = m.entries("from_sheet").count
            // With the sheet in force a turn of the model's own may play from it, as without a prompt; withdrawn, nothing does.
            let ok = prompted(responses(m, "a6")) && played == 4800 && (withdraw ? own == 0 && sheetTurns == 0 : true)
                && m.entries("lookup_reask_prompt").count == 1
            report(name, ok, "a6 \(responses(m, "a6").map(\.quietly)), own turn \(own), played \(played), from_sheet \(sheetTurns)")
        }
        // stand#18 residual: a turn of the voice model's own was blocked while the call was outstanding.
        let afterBlocked = "The room spoke before the employee's answer arrived, so none of it was said. Nothing you said yourself since then was heard either. If the room still wants something from the employee, call look_it_up now with the question as it stands. Don't answer it yourself. Otherwise stay silent."
        let fact = "Larch milestone M2 shipped on 2026-11-26."
        // R7 (fail-first): the blocked turn is still in progress when the answer lands: the prompt says the
        // voice's own words weren't heard either, and goes INTERRUPT.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a7", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.said(fact)); m.voice.emit(.audio(Data(count: 4800))); _ = m.session.log
            _ = await until { !responses(m, "a7").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            m.voice.emit(.turnComplete); _ = m.session.log
            let r = responses(m, "a7"), scheduling = m.entries("lookup_reask_scheduling")
            let ok = r.count == 1 && !r[0].quietly && r[0].answer == afterBlocked && m.voice.interruptedIds == ["a7"]
                && scheduling == ["INTERRUPT; blocked since call: yes"] && m.entries("employee_speech_blocked").count == 1
            report("R7 blocked turn in progress: the after-blocked prompt, INTERRUPT", ok,
                   "a7 \(r.map { ($0.quietly, $0.answer.prefix(60)) }), interrupted \(m.voice.interruptedIds), scheduling \(scheduling)")
        }
        // R8 (fail-first): the blocked turn ended before the answer landed: the after-blocked prompt, WHEN_IDLE.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a8", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.said(fact)); m.voice.emit(.audio(Data(count: 4800))); m.voice.emit(.turnComplete); _ = m.session.log
            _ = await until { !responses(m, "a8").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            let r = responses(m, "a8"), scheduling = m.entries("lookup_reask_scheduling")
            let ok = r.count == 1 && !r[0].quietly && r[0].answer == afterBlocked && m.voice.interruptedIds.isEmpty
                && scheduling == ["WHEN_IDLE; blocked since call: yes"]
            report("R8 blocked turn over: the after-blocked prompt, WHEN_IDLE", ok,
                   "a8 \(r.map { ($0.quietly, $0.answer.prefix(60)) }), interrupted \(m.voice.interruptedIds), scheduling \(scheduling)")
        }
        // R9 (pin): no blocked turn: today's prompt, WHEN_IDLE.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a9", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            _ = await until { !responses(m, "a9").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            let scheduling = m.entries("lookup_reask_scheduling"), asked = m.entries("lookup_reask_prompt")
            let ok = prompted(responses(m, "a9")) && m.voice.interruptedIds.isEmpty
                && scheduling == ["WHEN_IDLE; blocked since call: no"] && asked == ["slow: has M2 shipped?"]
            report("R9 no blocked turn: today's prompt, not INTERRUPT", ok,
                   "a9 \(responses(m, "a9").map(\.quietly)), interrupted \(m.voice.interruptedIds), scheduling \(scheduling), prompt \(asked)")
        }
        // R10 (pin): part of the turn in progress was played (from the sheet) before the rest was blocked: never INTERRUPT.
        do {
            let m = try await meeting(sheet: true); defer { m.close() }
            m.voice.emit(.said("I'm Aster.")); m.voice.emit(.audio(Data(count: 4800))); _ = m.session.log
            m.voice.emit(.lookUp(id: "a10", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.said(fact)); m.voice.emit(.audio(Data(count: 4800))); _ = m.session.log
            _ = await until { !responses(m, "a10").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            m.voice.emit(.turnComplete); _ = m.session.log
            let r = responses(m, "a10")
            let scheduling = m.entries("lookup_reask_scheduling")
            let ok = r.count == 1 && !r[0].quietly && m.voice.interruptedIds.isEmpty && m.played.value == 4800
                && scheduling == ["WHEN_IDLE; blocked since call: yes"]
            report("R10 a turn partly played is never interrupted", ok,
                   "a10 \(r.map(\.quietly)), interrupted \(m.voice.interruptedIds), played \(m.played.value), scheduling \(scheduling)")
        }
        // R11 (pin): the turn in progress was blocked, but an earlier turn is still being heard: never INTERRUPT.
        do {
            let m = try await meeting(sheet: true); defer { m.close() }
            let long = m.idleTurn("I'm Aster, the engineer on Larch.", bytes: 240_000)
            m.voice.emit(.lookUp(id: "a11", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.said(fact)); m.voice.emit(.audio(Data(count: 4800))); _ = m.session.log
            _ = await until { !responses(m, "a11").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            m.voice.emit(.turnComplete); _ = m.session.log
            let r = responses(m, "a11")
            let ok = long == 240_000 && r.count == 1 && !r[0].quietly && m.voice.interruptedIds.isEmpty
            report("R11 never INTERRUPT while earlier speech is still playing", ok,
                   "played \(long), a11 \(r.map(\.quietly)), interrupted \(m.voice.interruptedIds)")
        }
        // R12: an earlier turn played and ended; the blocked turn now in progress has played nothing: INTERRUPT.
        do {
            let m = try await meeting(); defer { m.close() }
            _ = try await m.answeredTurn("q12", "Who are you?", words: "I'm Aster.")
            try await Task.sleep(nanoseconds: 300_000_000)
            m.voice.emit(.lookUp(id: "a12", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.said(fact)); m.voice.emit(.audio(Data(count: 4800))); _ = m.session.log
            _ = await until { !responses(m, "a12").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            m.voice.emit(.turnComplete); _ = m.session.log
            let ok = m.voice.interruptedIds == ["a12"] && m.played.value == 4800
            report("R12 an earlier turn's sound doesn't count against the turn in progress", ok,
                   "interrupted \(m.voice.interruptedIds), played \(m.played.value)")
        }
        // R13: a blocked turn in progress, but the look-up ran out of time: the quiet response, never INTERRUPT.
        do {
            let m = try await meeting(limit: 0.3); defer { m.close() }
            m.voice.emit(.lookUp(id: "a13", question: "slow: has M2 shipped?")); _ = m.session.log
            m.roomSpeaks()
            m.voice.emit(.said(fact)); m.voice.emit(.audio(Data(count: 4800))); _ = m.session.log
            _ = await until { !responses(m, "a13").isEmpty }
            try await Task.sleep(nanoseconds: 100_000_000)
            m.voice.emit(.turnComplete); _ = m.session.log
            let ok = silent(responses(m, "a13")) && m.voice.interruptedIds.isEmpty && m.entries("lookup_reask_scheduling").isEmpty
            report("R13 a failed look-up keeps the quiet response with a blocked turn in progress", ok,
                   "a13 \(responses(m, "a13").map(\.quietly)), interrupted \(m.voice.interruptedIds)")
        }
        try check(failed.isEmpty, "overtaken (stand#18): \(failed.joined(separator: ", "))")
    }

    /// stand#21: a room turn that passes with nothing said and nothing looked up pauses sheet turns until
    /// the employee answers a question asked since; a withdrawn sheet stays withdrawn. Fixtures only.
    private static func pauseChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") pause \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        func text(_ name: String) -> String {
            ((try? String(contentsOf: Project.file("prompts/" + name, root: root), encoding: .utf8)) ?? "(no prompts/\(name))")
                .trimmingCharacters(in: .whitespacesAndNewlines)
        }
        let pausedText = text("synthetics-sheet-paused.txt"), resumedText = text("synthetics-sheet-resumed.txt")
        let rule = "If anyone in the meeting has said something that contradicts, corrects or updates a fact on the sheet, never say that fact from the sheet again, even when asked about it directly: call `look_it_up`."
        let paused = "sheet_paused: kept_quiet room turn"
        func meeting(sheet: Bool = true, limit: Double? = nil) async throws -> SheetMeeting {
            try await SheetMeeting(root: root, sheetSetting: sheet, lookUpLimit: limit, prepare: { e in e.slowSeconds = 0.6 })
        }
        /// The sheet's changes in the log, in order, without the line saying how it was written:
        /// withdrawals as their synthetics_sheet detail, pauses and resumes as "<type>: <detail>".
        func changes(_ m: SheetMeeting) -> [String] {
            m.session.log.compactMap { e -> String? in
                switch e.type {
                case "synthetics_sheet": return (e.detail ?? "").hasSuffix(" characters") ? nil : e.detail ?? ""
                case "sheet_paused", "sheet_resumed": return "\(e.type): \(e.detail ?? "")"
                default: return nil
                }
            }
        }
        func told(_ m: SheetMeeting, _ text: String) -> Int { m.voice.informs.filter { $0 == text }.count }
        func settle() async { try? await Task.sleep(nanoseconds: 300_000_000) }
        /// The room speaks and the voice calls nothing_to_say: no sound, no look-up.
        func passes(_ m: SheetMeeting) { m.roomSpeaks(); m.voice.emit(.keptQuiet); _ = m.session.log }
        let fact = "Larch milestone M2 shipped on 2026-11-26."

        // S1 (fail-first): the room speaks, the voice keeps quiet, then a sheet turn: blocked, the voice told once.
        do {
            let m = try await meeting(); defer { m.close() }
            passes(m)
            let bytes = m.idleTurn(fact)
            await settle()
            let sheetLines = changes(m), blocked = m.entries("employee_speech_blocked").count
            let ok = bytes == 0 && blocked == 1 && m.entries("from_sheet").isEmpty && sheetLines == [paused] && told(m, pausedText) == 1
            report("S1 a room turn passed unanswered pauses the sheet", ok,
                   "played \(bytes), blocked \(blocked), from_sheet \(m.entries("from_sheet").count), sheet \(sheetLines), told \(told(m, pausedText))")
        }

        // S2: the voice answered the room from the sheet, then kept quiet: no pause, the next sheet turn plays.
        do {
            let m = try await meeting(); defer { m.close() }
            m.roomSpeaks()
            let first = m.idleTurn("I'm Aster.")
            m.voice.emit(.keptQuiet); _ = m.session.log
            let second = m.idleTurn(fact)
            await settle()
            let ok = first == 4800 && second == 4800 && changes(m).isEmpty && m.entries("from_sheet").count == 2
                && told(m, pausedText) == 0
            report("S2 kept quiet after a sheet answer: no pause", ok,
                   "played \(first), \(second), sheet \(changes(m)), from_sheet \(m.entries("from_sheet").count)")
        }

        // S3 (fail-first): paused, then a look-up is answered and played: sheet turns play again, the voice told.
        do {
            let m = try await meeting(); defer { m.close() }
            passes(m)
            let answered = try await m.answeredTurn("q3", "When did M2 ship?", words: "It slipped.")
            let after = m.idleTurn("I'm Aster.")
            await settle()
            let ok = answered == 4800 && after == 4800 && changes(m) == [paused, "sheet_resumed: q3"]
                && told(m, pausedText) == 1 && told(m, resumedText) == 1 && m.entries("from_sheet") == ["I'm Aster."]
            report("S3 an answered look-up ends the pause", ok,
                   "answered \(answered), after \(after), sheet \(changes(m)), told \(told(m, pausedText))/\(told(m, resumedText))")
        }

        // S4 (fail-first): a look-up asked before the pause lands: the pause stays, nothing from the sheet plays.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.lookUp(id: "a4", question: "slow: what is M2?")); _ = m.session.log
            passes(m)
            try await SyntheticsProbe.wait("response to a4") { m.voice.lookUpResponses.contains { $0.id == "a4" } }
            try await Task.sleep(nanoseconds: 100_000_000)
            let bytes = m.idleTurn(fact)
            await settle()
            let ok = bytes == 0 && changes(m) == [paused] && told(m, resumedText) == 0 && m.entries("from_sheet").isEmpty
            report("S4 an answer to a question asked before the pause doesn't end it", ok,
                   "played \(bytes), sheet \(changes(m)), from_sheet \(m.entries("from_sheet").count)")
        }

        // S4b (fail-first): paused, then a look-up that runs out of time: no answer, so the pause stays.
        do {
            let m = try await meeting(limit: 0.3); defer { m.close() }
            passes(m)
            m.voice.emit(.lookUp(id: "a4b", question: "slow: what is M2?")); _ = m.session.log
            try await SyntheticsProbe.wait("response to a4b") { m.voice.lookUpResponses.contains { $0.id == "a4b" } }
            try await Task.sleep(nanoseconds: 600_000_000)
            let bytes = m.idleTurn(fact)
            await settle()
            let ok = bytes == 0 && changes(m) == [paused] && m.entries("employee_response_unavailable") == ["gave up waiting"]
            report("S4b a failed look-up doesn't end the pause", ok,
                   "played \(bytes), sheet \(changes(m)), unavailable \(m.entries("employee_response_unavailable"))")
        }

        // S5 (fail-first): paused, then the sheet is withdrawn, then a look-up is answered: the sheet stays withdrawn.
        do {
            let m = try await meeting(); defer { m.close() }
            passes(m)
            m.employee.withdraw(); _ = m.session.log
            try await Task.sleep(nanoseconds: 100_000_000)
            let answered = try await m.answeredTurn("q5", "When did M2 ship?", words: "It slipped.")
            let after = m.idleTurn(fact)
            await settle()
            let ok = answered == 4800 && after == 0 && changes(m) == [paused, "withdrawn after 0 sheet turns"]
                && told(m, resumedText) == 0 && m.entries("from_sheet").isEmpty
            report("S5 a resume after a withdrawal doesn't bring the sheet back", ok,
                   "answered \(answered), after \(after), sheet \(changes(m)), told \(told(m, resumedText))")
        }

        // S6: the voice looked the room's question up, then kept quiet: no pause.
        do {
            let m = try await meeting(); defer { m.close() }
            m.roomSpeaks()
            m.voice.emit(.lookUp(id: "q6", question: "When did M2 ship?")); _ = m.session.log
            try await SyntheticsProbe.wait("response to q6") { m.voice.lookUpResponses.contains { $0.id == "q6" } }
            m.voice.emit(.keptQuiet); _ = m.session.log
            let bytes = m.idleTurn("I'm Aster.")
            let sheetTurn = m.idleTurn(fact)
            await settle()
            let ok = bytes == 4800 && sheetTurn == 4800 && changes(m).isEmpty && told(m, pausedText) == 0
            report("S6 a look-up since the room spoke: no pause", ok,
                   "played \(bytes), \(sheetTurn), sheet \(changes(m))")
        }

        // S7: kept quiet with nobody having spoken: no pause.
        do {
            let m = try await meeting(); defer { m.close() }
            m.voice.emit(.keptQuiet); _ = m.session.log
            let bytes = m.idleTurn("I'm Aster.")
            await settle()
            let ok = bytes == 4800 && changes(m).isEmpty
            report("S7 kept quiet with no room speech: no pause", ok, "played \(bytes), sheet \(changes(m))")
        }

        // S8: the setting off: the same turn pauses nothing and tells the voice nothing; the rule isn't in its instructions.
        do {
            let m = try await meeting(sheet: false); defer { m.close() }
            passes(m)
            await settle()
            let ok = changes(m).isEmpty && told(m, pausedText) == 0 && !m.voice.instructions.contains(rule)
            report("S8 setting off: nothing paused", ok, "sheet \(changes(m)), told \(told(m, pausedText))")
        }

        // S9: with the sheet, the voice's instructions carry the rule for a contradicted fact (P1, bytes only).
        do {
            let m = try await meeting(); defer { m.close() }
            report("S9 the sheet instructions carry the contradicted-fact rule", m.voice.instructions.contains(rule),
                   "rule in instructions: \(m.voice.instructions.contains(rule))")
        }
        try check(failed.isEmpty, "pause (stand#21): \(failed.joined(separator: ", "))")
    }

    /// One real StandSession for the withdraw cases (stand#9), on a scratch project folder.
    private final class SheetMeeting {
        let session: StandSession, employee: ProbeEmployee, voice = ProbeVoice()
        let played = Counter(), flushes = Counter()
        private let scratch: URL
        init(root: URL, sheetSetting: Bool, sheetText: String? = nil, sheetSeconds: Double? = nil, lookUpLimit: Double? = nil,
             prepare: (ProbeEmployee) -> Void = { _ in }) async throws {
            let manager = FileManager.default
            scratch = manager.temporaryDirectory.appendingPathComponent("stand-withdraw-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
            for dir in ["identity", "prompts", "talks"] {
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: Project.file(dir, root: root))
            }
            if sheetSetting { try Data("{\"syntheticsSheet\": true}\n".utf8).write(to: scratch.appendingPathComponent("brain.json")) }
            let employee = ProbeEmployee(); employee.sheetText = sheetText; prepare(employee)
            self.employee = employee
            var settings = StandSession.Settings()
            settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
            settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
            settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
            if let sheetSeconds { settings.sheetSeconds = sheetSeconds }
            if let lookUpLimit { settings.lookUpLimit = lookUpLimit }
            let voice = self.voice
            session = StandSession(root: scratch, label: "withdraw-check", settings: settings,
                                   brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                   voiceKey: { "fixture-no-provider-call" })
            let played = self.played, flushes = self.flushes
            session.onSpeech = { data in played.add(data.count) }
            session.onFlush = { flushes.add(1) }
            try await session.open()
        }
        func close() {
            session.closeAndWait(reason: "fixture finished")
            try? FileManager.default.removeItem(at: scratch)
        }
        var log: [String: Int] { Dictionary(session.log.map { ($0.type, 1) }, uniquingKeysWith: +) }
        func entries(_ type: String) -> [String] { session.log.filter { $0.type == type }.map { $0.detail ?? "" } }
        /// Someone in the room starts speaking: loud enough to be marked (0.33 s of a square wave).
        func roomSpeaks() {
            var loud = Data()
            for i in 0..<8000 { var sample = Int16(i % 32 < 16 ? 8000 : -8000); withUnsafeBytes(of: &sample) { loud.append(contentsOf: $0) } }
            session.hear(loud); _ = session.log
        }
        /// One idle voice turn; returns the bytes it played.
        func idleTurn(_ words: String, bytes: Int = 4800) -> Int {
            let before = played.value
            voice.emit(.said(words)); voice.emit(.audio(Data(count: bytes))); voice.emit(.turnComplete)
            _ = session.log
            return played.value - before
        }
        /// A look-up the employee answers, then its voice turn; returns the bytes it played.
        func answeredTurn(_ id: String, _ question: String, words: String, bytes: Int = 4800, complete: Bool = true) async throws -> Int {
            let before = voice.responseCount, bytesBefore = played.value
            voice.emit(.lookUp(id: id, question: question)); _ = session.log
            try await SyntheticsProbe.wait("answer to \(id)") { voice.responseCount > before }
            voice.emit(.said(words)); voice.emit(.audio(Data(count: bytes)))
            if complete { voice.emit(.turnComplete) }
            _ = session.log
            return played.value - bytesBefore
        }
    }

    /// stand#9: the employee withdraws its sheet mid-meeting. Final for the meeting; the gate
    /// holds it (the old words stay in the voice's instructions). Fixtures only.
    private static func withdrawChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") withdraw \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        let pcm = 4800, long = 240_000 // 0.1 s and 5 s of speech at 24 kHz
        let withdrawnText = ((try? String(contentsOf: Project.file("prompts/synthetics-sheet-withdrawn.txt", root: root), encoding: .utf8))
            ?? "(no prompts/synthetics-sheet-withdrawn.txt)").trimmingCharacters(in: .whitespacesAndNewlines)

        // The gate itself: no way back to sheet mode; an answered turn still plays.
        var gate = EmployeeSpeechGate(sheet: true)
        gate.withdrawSheet()
        let gateIdle = gate.mayPlay(lookUpOutstanding: false) || gate.fromSheet(lookUpOutstanding: false)
        gate.request("q"); let gateAnswer = gate.authorize("q") && gate.mayPlay(lookUpOutstanding: false)
        gate.voiceTurnEnded(); let gateAfter = gate.mayPlay(lookUpOutstanding: false)
        report("0 gate", !gateIdle && gateAnswer && !gateAfter && !gate.sheet,
               "idle may play \(gateIdle), answer plays \(gateAnswer), idle after the answer \(gateAfter), sheet \(gate.sheet)")

        // 1. Idle turn after a withdrawal: blocked, not from the sheet.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            m.employee.withdraw(); _ = m.session.log
            let bytes = m.idleTurn("I am Aster, the engineer.")
            try? await Task.sleep(nanoseconds: 300_000_000)
            let blocked = m.log["employee_speech_blocked", default: 0], sheetTurns = m.entries("from_sheet").count
            report("1 idle", bytes == 0 && blocked == 1 && sheetTurns == 0, "played \(bytes), blocked \(blocked), from_sheet \(sheetTurns)")
            m.close()
        }
        // 2. An answer after a withdrawal still plays, once; the idle turn after it blocks.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            m.employee.withdraw(); _ = m.session.log
            let answered = try await m.answeredTurn("q2", "What are you working on?", words: "The Larch release.")
            let idle = m.idleTurn("And the week before.")
            try? await Task.sleep(nanoseconds: 300_000_000)
            report("2 answer then idle", answered == pcm && idle == 0 && m.entries("from_sheet").isEmpty,
                   "answer played \(answered), idle after it \(idle), from_sheet \(m.entries("from_sheet").count)")
            m.close()
        }
        // 3. A sheet turn still being generated: cut at once, passed back unplayed, logged cut off once.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            m.voice.emit(.said("I work on the Larch release.")); m.voice.emit(.audio(Data(count: long))); _ = m.session.log
            let flushesBefore = m.flushes.value
            m.employee.withdraw(); _ = m.session.log
            let after = m.played.value
            m.voice.emit(.audio(Data(count: pcm))); m.voice.emit(.turnComplete); _ = m.session.log
            try? await Task.sleep(nanoseconds: 300_000_000)
            let flushed = m.flushes.value > flushesBefore
            let unplayed = m.employee.spokenObservations.contains { $0.text == "I work on the Larch release." && !$0.played && $0.cutAt != nil }
            let entries = m.entries("from_sheet")
            report("3 cut while generating", flushed && unplayed && m.played.value == after
                   && entries == ["(cut off) I work on the Larch release."],
                   "flushed \(flushed), passed back unplayed \(unplayed), later audio \(m.played.value - after), from_sheet \(entries)")
            m.close()
        }
        // 4. Generation over, playback still running (the stand#8 window): cut the same way.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            _ = m.idleTurn("I work on the Larch release.", bytes: long)
            try? await Task.sleep(nanoseconds: 200_000_000)
            let flushesBefore = m.flushes.value
            m.employee.withdraw(); _ = m.session.log
            try? await Task.sleep(nanoseconds: 300_000_000)
            let flushed = m.flushes.value > flushesBefore
            let unplayed = m.employee.spokenObservations.contains { $0.text == "I work on the Larch release." && !$0.played && $0.cutAt != nil }
            let entries = m.entries("from_sheet")
            let logged = m.entries("synthetics_sheet").filter { $0.hasPrefix("withdrawn") }
            report("4 cut during playback", flushed && unplayed && entries == ["(cut off) I work on the Larch release."]
                   && logged == ["withdrawn after 0 sheet turns"],
                   "flushed \(flushed), passed back unplayed \(unplayed), from_sheet \(entries), log \(logged)")
            // The cut part is gone from Stand's timeline too: an answer after it plays out at once,
            // not after the 5 s the withdrawn turn would have taken.
            _ = try await m.answeredTurn("q4", "What did you ship?", words: "Larch.")
            let started = Date()
            try? await wait("answer played") { m.employee.spokenObservations.contains { $0.text == "Larch." && $0.played } }
            let took = Date().timeIntervalSince(started)
            report("4 timeline cut", took < 1.5, String(format: "answer played out after %.2f s", took))
            m.close()
        }
        // 5. stand#8 alone: the room interrupts in that window, no withdrawal: one cut-off entry.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            _ = m.idleTurn("I work on the Larch release.", bytes: long)
            try? await Task.sleep(nanoseconds: 200_000_000)
            m.voice.emit(.interrupted); _ = m.session.log
            try? await Task.sleep(nanoseconds: 300_000_000)
            let entries = m.entries("from_sheet")
            report("5 #8 interrupted during playback", entries == ["(cut off) I work on the Larch release."], "from_sheet \(entries)")
            m.close()
        }
        // 6. An answered turn playing when the sheet is withdrawn plays on, whole.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            let bytes = try await m.answeredTurn("q6", "What did you ship?", words: "The Larch release.", bytes: 12_000, complete: false)
            let flushesBefore = m.flushes.value
            m.employee.withdraw(); _ = m.session.log
            m.voice.emit(.turnComplete); _ = m.session.log
            try await wait("answered turn played") { m.employee.spokenObservations.contains { $0.text == "The Larch release." && $0.played } }
            // Words as they arrive reach the employee as unplayed with no cut time; a cut has one.
            let cut = m.employee.spokenObservations.contains { !$0.played && $0.cutAt != nil }
            report("6 answered turn plays on", bytes == 12_000 && m.flushes.value == flushesBefore && !cut,
                   "played \(bytes), flushed \(m.flushes.value > flushesBefore), any cut \(cut)")
            m.close()
        }
        // 7. A resumed voice after a withdrawal: still no sheet turns.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            m.employee.withdraw(); _ = m.session.log
            m.voice.emit(.reconnected("fixture reconnect")); _ = m.session.log
            let bytes = m.idleTurn("I am Aster, the engineer.")
            report("7 reconnected", bytes == 0 && m.entries("from_sheet").isEmpty, "played \(bytes)")
            m.close()
        }
        // 8. The voice is told once; the withdrawal is logged.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            _ = m.idleTurn("I am Aster, the engineer.")
            try? await Task.sleep(nanoseconds: 300_000_000)
            let flushesBefore = m.flushes.value
            m.employee.withdraw(); _ = m.session.log
            let told = m.voice.informs.filter { $0 == withdrawnText }.count
            let logged = m.entries("synthetics_sheet").filter { $0.hasPrefix("withdrawn") }
            // That turn has played out: nothing is audible, so nothing is flushed.
            let flushed = m.flushes.value > flushesBefore
            report("8 told and logged", told == 1 && logged == ["withdrawn after 1 sheet turn"] && !flushed,
                   "informs \(told), log \(logged), flushed \(flushed)")
            m.close()
        }
        // 9. The sheet request says it is the sheet; ordinary look-ups say nothing.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            _ = try await m.answeredTurn("q9", "What are you working on?", words: "The Larch release.")
            let purposes = m.employee.questions.map { $0.purpose ?? "-" }
            report("9 sheet ask marked", purposes == ["sheet", "-"], "purposes \(purposes)")
            m.close()
        }
        // 10. Setting off: a stray withdrawal neither ends the meeting nor lets anything play.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: false)
            m.employee.withdraw(); _ = m.session.log
            let bytes = m.idleTurn("I am Aster, the engineer.")
            report("10 setting off: stays", !m.session.closed && bytes == 0 && m.voice.informs.filter { $0 == withdrawnText }.isEmpty,
                   "closed \(m.session.closed), played \(bytes)")
            let logged = m.entries("synthetics_sheet")
            report("10 setting off: logged", logged == ["withdrawn: ignored, no sheet in force"], "log \(logged)")
            m.close()
        }
        // 11. Setting on but no sheet (NONE): the same.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true, sheetText: "NONE")
            m.employee.withdraw(); _ = m.session.log
            let bytes = m.idleTurn("I am Aster, the engineer.")
            report("11 no sheet: stays", !m.session.closed && bytes == 0 && m.voice.informs.filter { $0 == withdrawnText }.isEmpty,
                   "closed \(m.session.closed), played \(bytes)")
            let logged = m.entries("synthetics_sheet").filter { $0.hasPrefix("withdrawn") }
            report("11 no sheet: logged", logged == ["withdrawn: ignored, no sheet in force"], "log \(logged)")
            m.close()
        }
        // 13/16. Twice (duplicate): the second is a no-op apart from its log line.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            m.employee.withdraw(); m.employee.withdraw(); _ = m.session.log
            let told = m.voice.informs.filter { $0 == withdrawnText }.count
            let logged = m.entries("synthetics_sheet").filter { $0.hasPrefix("withdrawn") }
            report("16 duplicate: stays", !m.session.closed && m.idleTurn("x") == 0, "closed \(m.session.closed)")
            report("16 duplicate: once", told == 1 && logged == ["withdrawn after 0 sheet turns", "withdrawn: ignored, already withdrawn"],
                   "informs \(told), log \(logged)")
            m.close()
        }
        // 17. A withdrawal before the sheet ask is answered is latched: the answer that then
        // arrives installs no sheet, so no sheet turn plays and the voice never gets the sheet.
        do {
            let employee = { (e: ProbeEmployee) in e.withdrawWhileWritingSheet = true }
            let m = try await SheetMeeting(root: root, sheetSetting: true, prepare: employee)
            _ = m.session.log
            let logged = m.entries("synthetics_sheet")
            let bytes = m.idleTurn("I am Aster, the engineer.")
            report("17 before the sheet is answered: no sheet", !m.session.closed
                   && logged == ["withdrawn before the sheet was in force", "none: withdrawn before the sheet was in force"]
                   && bytes == 0 && m.entries("from_sheet").isEmpty
                   && !m.voice.instructions.contains("# The employee's sheet")
                   && m.voice.informs.filter { $0 == withdrawnText }.isEmpty,
                   "closed \(m.session.closed), log \(logged), sheet turn played \(bytes)")
            m.close()
        }
        // 21. Back to back: the withdrawal comes in the same read as the sheet's answer, before
        // open() has taken the answer in. Either way round, no sheet turn may play.
        do {
            let employee = { (e: ProbeEmployee) in e.withdrawWithSheetAnswer = true }
            let m = try await SheetMeeting(root: root, sheetSetting: true, prepare: employee)
            _ = m.session.log
            let logged = m.entries("synthetics_sheet").filter { $0.hasPrefix("withdrawn") }
            let bytes = m.idleTurn("I am Aster, the engineer.")
            let safeLog = logged == ["withdrawn before the sheet was in force"] || logged == ["withdrawn after 0 sheet turns"]
            report("21 back to back: no sheet", !m.session.closed && safeLog && bytes == 0 && m.entries("from_sheet").isEmpty,
                   "closed \(m.session.closed), log \(logged), sheet turn played \(bytes)")
            m.close()
        }
        // 22. stand#7: a sheet request that fails at once is logged as a failure, with what failed,
        // not as the wait running out; the meeting goes on with no sheet.
        do {
            let started = Date()
            let m = try await SheetMeeting(root: root, sheetSetting: true, sheetSeconds: 5) { $0.sheetFails = true }
            let took = Date().timeIntervalSince(started)
            _ = m.session.log
            let logged = m.entries("synthetics_sheet")
            let bytes = m.idleTurn("I am Aster, the engineer.")
            // The time logged is how long the request took, not the wait allowed (5 s).
            let loggedSeconds = logged.first.flatMap { Double($0.dropFirst("none: the sheet request failed after ".count).prefix { $0 != " " }) }
            report("22 #7 sheet request fails", !m.session.closed && took < 2.5 && logged.count == 1
                   && logged[0].hasPrefix("none: the sheet request failed after ") && logged[0].hasSuffix(" s: fixture sheet failure")
                   && (loggedSeconds ?? 99) <= took && m.employee.gaveUp == 0
                   && bytes == 0 && m.entries("from_sheet").isEmpty && !m.voice.instructions.contains("# The employee's sheet"),
                   String(format: "open took %.2f s, log \(logged), sheet turn played \(bytes), gave up \(m.employee.gaveUp)", took))
            m.close()
        }
        // 23. stand#7, the other side: a sheet request still unanswered when the wait runs out is
        // logged as no sheet after the wait, not as a failure.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true, sheetSeconds: 1) { $0.sheetDelay = 2 }
            _ = m.session.log
            let logged = m.entries("synthetics_sheet")
            let bytes = m.idleTurn("I am Aster, the engineer.")
            report("23 #7 sheet request times out", !m.session.closed && logged == ["none: no sheet after 1 s"] && bytes == 0
                   && m.employee.gaveUp == 1, "log \(logged), sheet turn played \(bytes), gave up \(m.employee.gaveUp)")
            m.close()
        }
        // 18. A withdrawal naming another meeting (or none): logged, nothing else; the sheet stays.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            m.employee.withdraw(forThisMeeting: false); _ = m.session.log
            let logged = m.entries("synthetics_sheet").filter { $0.hasPrefix("withdrawn") }
            let bytes = m.idleTurn("I am Aster, the engineer.")
            report("18 another meeting", !m.session.closed && logged == ["withdrawn: ignored, another meeting"] && bytes > 0
                   && m.voice.informs.filter { $0 == withdrawnText }.isEmpty,
                   "closed \(m.session.closed), log \(logged), sheet turn played \(bytes)")
            m.close()
        }
        // 14. Setting off: the voice instructions and the ask are as before (no sheet, no purpose).
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: false)
            _ = try await m.answeredTurn("q14", "What are you working on?", words: "The Larch release.")
            let purposes = m.employee.questions.map { $0.purpose ?? "-" }
            report("14 setting off unchanged", purposes == ["-"] && !m.voice.instructions.contains("# The employee's sheet"), "purposes \(purposes)")
            m.close()
        }
        // 15. Withdrawn while a look-up is outstanding: its answer plays when it comes; idle blocks after.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            let before = m.voice.responseCount
            m.voice.emit(.lookUp(id: "slow15", question: "slow: what did you decide?")); _ = m.session.log
            m.employee.withdraw(); _ = m.session.log
            try await wait("slow answer") { m.voice.responseCount > before }
            let bytesBefore = m.played.value
            m.voice.emit(.said("We decided Friday.")); m.voice.emit(.audio(Data(count: pcm))); m.voice.emit(.turnComplete); _ = m.session.log
            let answered = m.played.value - bytesBefore
            let idle = m.idleTurn("I am Aster, the engineer.")
            report("15 outstanding look-up", answered == pcm && idle == 0, "answer played \(answered), idle after \(idle)")
            m.close()
        }
        // 20. A sheet turn cut earlier leaves nothing behind: a later withdrawal while an
        // answered turn plays cuts nothing.
        do {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            _ = m.idleTurn("I work on the Larch release.", bytes: long)
            try? await Task.sleep(nanoseconds: 100_000_000)
            m.voice.emit(.interrupted); _ = m.session.log
            _ = try await m.answeredTurn("q17", "What did you ship?", words: "Larch.", bytes: 12_000, complete: false)
            let flushesBefore = m.flushes.value
            m.employee.withdraw(); _ = m.session.log
            m.voice.emit(.turnComplete); _ = m.session.log
            try await wait("answered turn played") { m.employee.spokenObservations.contains { $0.text == "Larch." && $0.played } }
            report("20 earlier cut leaves no sheet turn", m.flushes.value == flushesBefore, "flushed \(m.flushes.value > flushesBefore)")
            m.close()
        }
        // 19. A second sheet turn generated while the first still plays: both cut, both logged once.
        for (name, disturb) in [("withdrawn", { (m: SheetMeeting) in m.employee.withdraw() }),
                                ("interrupted", { (m: SheetMeeting) in m.voice.emit(.interrupted) })] {
            let m = try await SheetMeeting(root: root, sheetSetting: true)
            _ = m.idleTurn("I am Aster.", bytes: long)
            m.voice.emit(.said("I work on Larch.")); m.voice.emit(.audio(Data(count: pcm))); _ = m.session.log
            disturb(m); _ = m.session.log
            try? await Task.sleep(nanoseconds: 300_000_000)
            let entries = m.entries("from_sheet").sorted()
            let unplayed = Set(m.employee.spokenObservations.filter { !$0.played && $0.cutAt != nil }.map(\.text))
            report("19 two turns queued, \(name)", entries == ["(cut off) I am Aster.", "(cut off) I work on Larch."]
                   && unplayed == ["I am Aster.", "I work on Larch."], "from_sheet \(entries), passed back cut \(unplayed.sorted())")
            m.close()
        }
        try check(failed.isEmpty, "withdrawn sheet (failed: \(failed.joined(separator: ", ")))")
    }

    /// Fragments as the room's words came in the stand#6 rerun, and some awkward bytes.
    static let roomWords = ["Hasta, ¿cuándo duerme usted?", " M2 slipped", "I'm too slipped ", "Aster,  when did M2 ship?",
                            "e\u{301} \"quoted\" back\\slash", "\u{1F600} tab\there"]

    /// stand#6 rerun: the meeting's language (`syntheticsLanguage`, off by default) and the room's words.
    private static func hearingChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") hearing \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        // 1. The setting: off by default, read when it is a language code, ignored otherwise.
        func load(_ json: String?) throws -> String {
            let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stand-language-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            if let json { try Data(json.utf8).write(to: dir.appendingPathComponent("brain.json")) }
            return BrainSettings.load(root: dir).syntheticsLanguage
        }
        let settingValues = try [load(nil), load("{\"connectionMode\": \"synthetics\"}"), load("{\"syntheticsLanguage\": \"en-US\"}"),
                                 load("{\"syntheticsLanguage\": \"es\"}"), load("{\"syntheticsLanguage\": \"English please\"}"),
                                 load("{\"syntheticsLanguage\": 3}")]
        report("1 setting", settingValues == ["", "", "en-US", "es", "", ""], "read \(settingValues)")

        // 2. The setup message: without a Hearing exactly as before; with one, only the input transcription differs.
        func json(_ object: Any) -> String {
            String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
        }
        let tools: [[String: Any]] = [["name": "look_it_up", "description": "fixture", "behavior": "BLOCKING"]]
        let hearing = Hearing(languageCodes: ["en-US"], vocabulary: ["Aster", "A"])
        let plain = GeminiLive.setupMessage(model: "gemini-3.8-live", voice: "Puck", instructions: "fixture", tools: tools,
                                            marksActivity: true, context: (limit: 30_000, keep: 20_000), hearing: nil)
        let heard = GeminiLive.setupMessage(model: "gemini-3.8-live", voice: "Puck", instructions: "fixture", tools: tools,
                                            marksActivity: true, context: (limit: 30_000, keep: 20_000), hearing: hearing)
        var plainRest = plain, heardRest = heard
        plainRest["inputAudioTranscription"] = nil; heardRest["inputAudioTranscription"] = nil
        let plainTranscription = json(plain["inputAudioTranscription"] ?? "missing")
        let heardTranscription = json(heard["inputAudioTranscription"] ?? "missing")
        report("2a setup without a language", plainTranscription == "{}" && Set(plain.keys) == ["model", "generationConfig", "systemInstruction",
               "inputAudioTranscription", "outputAudioTranscription", "contextWindowCompression", "tools", "realtimeInputConfig"],
               "inputAudioTranscription \(plainTranscription)")
        report("2b setup with a language", heardTranscription == #"{"customVocabulary":["Aster","A"],"languageCodes":["en-US"]}"#
               && json(plainRest) == json(heardRest), "inputAudioTranscription \(heardTranscription), rest equal \(json(plainRest) == json(heardRest))")
        let noWords = json(GeminiLive.setupMessage(model: "m", voice: "Puck", instructions: "x", tools: [], marksActivity: false, context: nil,
                                                   hearing: Hearing(languageCodes: ["en-US"], vocabulary: []))["inputAudioTranscription"] ?? "missing")
        report("2c setup with a language and no words", noWords == #"{"languageCodes":["en-US"]}"#, "inputAudioTranscription \(noWords)")

        // 3. Instructions: unchanged without a language; with one, the language line after the voice's own.
        let identity = EmployeeVoiceIdentity(name: "Aster", persona: "You are Aster, an engineer.", aliases: ["A"])
        let without = try Project.instructions(root: root, talk: "", identity: identity)
        let with = try Project.instructions(root: root, talk: "", identity: identity, language: "English")
        let withSheet = try Project.instructions(root: root, talk: "", identity: identity, sheet: "Aster works on Larch.", language: "English")
        let line = "The meeting is in English."
        report("3 instructions", !without.contains("The meeting is in") && with.hasPrefix(without) && with.contains(line)
               && with.contains("write every `look_it_up` question in English") && with.contains("Aster or A")
               && withSheet.hasPrefix(with) && withSheet.contains("Aster works on Larch."),
               "without has no line \(!without.contains("The meeting is in")), with adds it \(with.hasPrefix(without) && with.contains(line)), sheet after \(withSheet.hasPrefix(with))")
        let ordinary = try Project.instructions(root: root, talk: "", brief: "b", canLookUp: true, language: "English")
        report("3b ordinary instructions ignore a language", ordinary == (try Project.instructions(root: root, talk: "", brief: "b", canLookUp: true)),
               "equal \(ordinary == (try Project.instructions(root: root, talk: "", brief: "b", canLookUp: true)))")

        // 4-6. Real sessions: employee mode with and without the setting, and ordinary Stand with it.
        func session(employee: ProbeEmployee?, settingsJSON: String?) async throws -> (StandSession, ProbeVoice, URL) {
            let manager = FileManager.default
            let scratch = manager.temporaryDirectory.appendingPathComponent("stand-hearing-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
            for dir in ["identity", "prompts", "talks"] {
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: Project.file(dir, root: root))
            }
            if let settingsJSON { try Data(settingsJSON.utf8).write(to: scratch.appendingPathComponent("brain.json")) }
            let voice = ProbeVoice()
            var settings = StandSession.Settings()
            settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
            settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
            settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
            let session = StandSession(root: scratch, label: "hearing-check", settings: settings,
                                       brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                       voiceKey: { "fixture-no-provider-call" })
            try await session.open()
            return (session, voice, scratch)
        }
        do {
            let employee = ProbeEmployee()
            let (s, voice, scratch) = try await session(employee: employee, settingsJSON: nil)
            report("4 employee, setting off", voice.hearing == nil && !voice.instructions.contains("The meeting is in")
                   && !s.log.contains { $0.type == "synthetics_language" },
                   "hearing \(String(describing: voice.hearing)), language line \(voice.instructions.contains("The meeting is in"))")
            // 6. Each heard fragment's language is logged; the words go to the employee byte for byte (D).
            for (index, text) in Self.roomWords.enumerated() { voice.emit(.heard(text, language: index == 0 ? "es" : (index == 1 ? nil : "en"))) }
            _ = s.log
            try await wait("heard fragments") { employee.heard.count >= Self.roomWords.count }
            let logged = s.log.filter { $0.type == "heard_language" }.map { $0.detail ?? "" }
            let expected = Self.roomWords.enumerated().compactMap { index, text in index == 1 ? nil : (index == 0 ? "es" : "en") + ": " + text }
            report("6 heard language logged", logged == expected, "\(logged.count) lines, equal \(logged == expected)")
            report("6b heard text to the employee byte for byte", employee.heard.map { Array($0.utf8) } == Self.roomWords.map { Array($0.utf8) },
                   "\(employee.heard.count) fragments")
            s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch)
        }
        do {
            let employee = ProbeEmployee(); employee.aliases = ["A", "Aster", " "]
            let (s, voice, scratch) = try await session(employee: employee, settingsJSON: "{\"syntheticsLanguage\": \"en-US\"}")
            let note = s.log.first { $0.type == "synthetics_language" }?.detail ?? "none"
            report("5 employee, setting on", voice.hearing == Hearing(languageCodes: ["en-US"], vocabulary: ["Aster", "A"])
                   && voice.instructions.contains("The meeting is in English.") && voice.instructions.contains("something like Aster or A is")
                   && note == "en-US (English); listening for: Aster, A",
                   "hearing \(String(describing: voice.hearing)), logged \(note)")
            s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch)
        }
        do {
            let (s, voice, scratch) = try await session(employee: nil, settingsJSON: "{\"syntheticsLanguage\": \"en-US\"}")
            voice.emit(.heard("M2 slipped", language: "en")); _ = s.log
            report("5b ordinary Stand, setting on", voice.hearing == nil && !voice.instructions.contains("The meeting is in")
                   && !s.log.contains { $0.type == "heard_language" || $0.type == "synthetics_language" },
                   "hearing \(String(describing: voice.hearing)), language line \(voice.instructions.contains("The meeting is in"))")
            s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch)
        }
        // 8. The service's message: the fragment's languageCode is kept.
        let parsed = [GeminiLive.heard(["inputTranscription": ["text": "M2 slipped", "languageCode": "en-US"]]),
                      GeminiLive.heard(["inputTranscription": ["text": "M2 slipped"]]),
                      GeminiLive.heard(["inputTranscription": ["text": "", "languageCode": "en"]]),
                      GeminiLive.heard(["inputTranscription": ["text": "M2 slipped", "languageCode": ""]])]
        let described = parsed.map { event -> String in
            if case .heard(let text, let language)? = event { return "\(text)|\(language ?? "-")" }
            return "nil"
        }
        report("8 languageCode read from the service", described == ["M2 slipped|en-US", "M2 slipped|-", "nil", "M2 slipped|-"], "\(described)")
        try check(failed.isEmpty, "hearing (failed: \(failed.joined(separator: ", ")))")
    }

    /// Voice fidelity (`syntheticsVerbatim`, off by default): the employee's answer is played as written
    /// through a speech stream in the session's voice; the voice model learns it silently and plays nothing.
    private static func verbatimChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") verbatim \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        func json(_ object: Any) -> String {
            String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
        }
        // 1. The setting: off by default, on only for a JSON true.
        func load(_ text: String?) throws -> Bool {
            let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stand-verbatim-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            if let text { try Data(text.utf8).write(to: dir.appendingPathComponent("brain.json")) }
            return BrainSettings.load(root: dir).syntheticsVerbatim
        }
        let values = try [load(nil), load("{\"connectionMode\": \"synthetics\"}"), load("{\"syntheticsVerbatim\": true}"),
                          load("{\"syntheticsVerbatim\": false}"), load("{\"syntheticsVerbatim\": \"yes\"}")]
        report("1 setting", values == [false, false, true, false, false], "read \(values)")

        // 2. Instructions: off, today's; on, only the relay sentence replaced, with a language and a sheet after it as before.
        let identity = EmployeeVoiceIdentity(name: "Aster", persona: "You are Aster, an engineer.", aliases: ["A"])
        let replacement = try String(contentsOf: Project.file("prompts/synthetics-voice-verbatim.md", root: root), encoding: .utf8)
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let off = try Project.instructions(root: root, talk: "", identity: identity, sheet: "Aster works on Larch.", language: "English")
        let offDefault = try Project.instructions(root: root, talk: "", identity: identity, sheet: "Aster works on Larch.", language: "English", verbatim: false)
        let on = try Project.instructions(root: root, talk: "", identity: identity, sheet: "Aster works on Larch.", language: "English", verbatim: true)
        report("2 instructions", off == offDefault && off.contains(Project.relaySentence) && !on.contains(Project.relaySentence)
               && on.contains("played to the room directly") && on.replacingOccurrences(of: replacement, with: Project.relaySentence) == off,
               "off unchanged \(off == offDefault), relay sentence gone \(!on.contains(Project.relaySentence)), on replaces only the sentence \(on.replacingOccurrences(of: replacement, with: Project.relaySentence) == off)")
        let ordinary = try Project.instructions(root: root, talk: "", brief: "b", canLookUp: true, verbatim: true)
        report("2b ordinary instructions ignore it", ordinary == (try Project.instructions(root: root, talk: "", brief: "b", canLookUp: true)), "")

        // 2c. A voice prompt that has lost the sentence is refused with the setting on, not silently left as it is.
        do {
            let manager = FileManager.default
            let edited = manager.temporaryDirectory.appendingPathComponent("stand-verbatim-prompt-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: edited.appendingPathComponent("prompts"), withIntermediateDirectories: true)
            defer { try? manager.removeItem(at: edited) }
            for name in ["synthetics-voice.md", "synthetics-voice-verbatim.md"] {
                var text = try String(contentsOf: Project.file("prompts/" + name, root: root), encoding: .utf8)
                if name == "synthetics-voice.md" { text = text.replacingOccurrences(of: Project.relaySentence, with: "If the employee answers, say it.") }
                try text.write(to: edited.appendingPathComponent("prompts/" + name), atomically: true, encoding: .utf8)
            }
            let refused = (try? Project.instructions(root: edited, talk: "", identity: identity, verbatim: true)) == nil
            let offStill = (try? Project.instructions(root: edited, talk: "", identity: identity)) != nil
            report("2c prompt without the sentence", refused && offStill, "refused with the setting \(refused), fine without \(offStill)")
        } catch { report("2c prompt without the sentence", false, "\(error)") }

        // 3. The speech request, byte for byte, and what each streamed line is taken as.
        let request = json(GeminiSpeech.request(text: "My records say M2 shipped Nov 26, but the room says it slipped.", voice: "Puck"))
        let expected = #"{"generation_config":{"speech_config":[{"voice":"Puck"}]},"input":[{"content":[{"text":"My records say M2 shipped Nov 26, but the room says it slipped.","type":"text"}],"type":"user_input"}],"model":"gemini-3.8-flash-tts","response_format":{"mime_type":"audio\/l16","sample_rate":24000,"type":"audio"},"stream":true}"#
        report("3 speech request", request == expected, request)
        let pcm = Data(count: 4800)
        let pieces = [GeminiSpeech.piece("data: {\"event_type\":\"step.delta\",\"delta\":{\"type\":\"audio\",\"data\":\"\(pcm.base64EncodedString())\"}}"),
                      GeminiSpeech.piece("data: {\"event_type\":\"step.delta\",\"delta\":{\"type\":\"text\",\"text\":\"x\"}}"),
                      GeminiSpeech.piece("data: {\"event_type\":\"interaction.start\"}"),
                      GeminiSpeech.piece("event: message"), GeminiSpeech.piece(""),
                      GeminiSpeech.piece("data: {\"error\":{\"code\":429,\"message\":\"Your prepayment credits are depleted.\"}}"),
                      GeminiSpeech.piece("{\"error\":{\"message\":\"model not found\"}}")]
        report("3b streamed lines", pieces == [.audio(pcm), .nothing, .nothing, .nothing, .nothing, .failed(GeminiLive.outOfCredit), .failed("model not found")],
               "\(pieces.map { piece -> String in if case .audio(let d) = piece { return "audio \(d.count)" }; return "\(piece)" })")

        // 4. What is spoken: the words as written, Markdown symbols out; nothing else changes.
        let plain = "I need to correct something: my records say M2 shipped Nov 26 — but I'm not sure, and the room said it slipped."
        let marked = "## M2\n- **M2** shipped on `Nov 26`, per [my records](https://x.example/m2).\n> I *think* so.\n* snake_case_name stays"
        let spokenMarked = Verbatim.spoken(marked)
        report("4 spoken text", Verbatim.spoken(plain) == plain
               && spokenMarked == "M2\nM2 shipped on Nov 26, per my records.\nI think so.\nsnake_case_name stays", "\(spokenMarked.debugDescription)")

        // 5-. Real sessions.
        func session(employee: ProbeEmployee?, settingsJSON: String?, speaker: ProbeSpeaker, made: Counter)
            async throws -> (StandSession, ProbeVoice, Counter, URL, Counter) {
            let manager = FileManager.default
            let scratch = manager.temporaryDirectory.appendingPathComponent("stand-verbatim-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
            for dir in ["identity", "prompts", "talks"] {
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: Project.file(dir, root: root))
            }
            if let settingsJSON { try Data(settingsJSON.utf8).write(to: scratch.appendingPathComponent("brain.json")) }
            let voice = ProbeVoice(), played = Counter()
            var settings = StandSession.Settings()
            settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
            settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
            settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
            let session = StandSession(root: scratch, label: "verbatim-check", settings: settings,
                                       brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                       voiceKey: { "fixture-no-provider-call" }, speaker: { made.add(1); return speaker })
            let flushed = Counter()
            session.onSpeech = { played.add($0.count) }
            session.onFlush = { flushed.add(1) }
            try await session.open()
            return (session, voice, played, scratch, flushed)
        }
        let onJSON = "{\"syntheticsVerbatim\": true}"
        func types(_ s: StandSession) -> [String] { s.log.map(\.type) }
        // 5. Setting on: the answer goes to the voice model SILENT, and to speech byte for byte in the session's voice.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            employee.replyText = plain
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q1", question: "When did M2 ship?"))
            try await wait("answer") { voice.responseCount > 0 }
            _ = s.log
            let response = voice.lookUpResponses.last
            let request = speaker.requests.last
            report("5 answer silent to the voice, as written to speech", response?.id == "q1" && response?.answer == plain && response?.quietly == true
                   && speaker.requests.count == 1 && request.map { Array($0.text.utf8) } == Array(plain.utf8) && request?.voice == s.voice
                   && request?.key == "fixture-no-provider-call" && voice.instructions.contains("played to the room directly")
                   && !voice.instructions.contains(Project.relaySentence) && types(s).contains("synthetics_verbatim"),
                   "quietly \(String(describing: response?.quietly)), speech text equal \(request?.text == plain), voice \(request?.voice ?? "-")")
            // 6. Nothing of the voice model's own plays between SILENT and the end of the speech.
            voice.emit(.said("M2 actually shipped Nov 26.")); voice.emit(.audio(pcm)); _ = s.log
            let beforeSpeech = played.value
            speaker.send(pcm); _ = s.log
            let afterFirst = played.value
            voice.emit(.said("M2 actually shipped.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete); _ = s.log
            let duringSpeech = played.value
            speaker.send(pcm); speaker.end(); speaker.send(pcm); _ = s.log // the last after the end: never played
            try await wait("played as written") { employee.spokenObservations.contains { $0.text == plain && $0.played } }
            voice.emit(.audio(pcm)); _ = s.log
            report("6 only the speech plays", beforeSpeech == 0 && afterFirst == pcm.count && duringSpeech == pcm.count && played.value == 2 * pcm.count
                   && s.lines.filter { $0.text == plain }.count == 1,
                   "before \(beforeSpeech), first chunk \(afterFirst), voice during \(duringSpeech - afterFirst), after \(played.value - 2 * pcm.count)")
            let t = types(s)
            report("6b logged", t.contains("verbatim") && t.contains("verbatim_start") && t.contains("verbatim_played")
                   && !t.contains("verbatim_failed") && !t.contains("verbatim_cut"), "\(t.filter { $0.hasPrefix("verbatim") })")
            report("6c employee told spoken once, played", employee.spokenObservations.filter { $0.text == plain }.map(\.played) == [true], "")
        } catch { report("5-6 session", false, "\(error)") }
        // 7-10. Hush, the voice model's interruption, a note and the end each stop it; late audio never plays.
        for stop in ["hush", "interrupted", "note", "finish"] {
          do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, flushed) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { speaker.requests.count == 1 }
            let long = Data(count: 480_000) // ten seconds: still playing when it is stopped
            speaker.send(long); _ = s.log
            let flushesBefore = flushed.value
            switch stop {
            case "hush": s.hush()
            case "interrupted": voice.emit(.interrupted)
            case "note": s.tell("Stop there")
            default: s.closeAndWait(reason: "fixture finished")
            }
            _ = s.log
            let cancelled = speaker.stream?.cancelled == true
            speaker.send(pcm); speaker.end(); _ = s.log
            let told = employee.spokenObservations.filter { $0.text == "I am Aster, the engineer." }
            report("7 \(stop) stops it", cancelled && played.value == long.count && flushed.value > flushesBefore && told.count == 1 && told.first?.played == false
                   && s.log.contains { $0.type == "verbatim_cut" } && !s.log.contains { $0.type == "verbatim_played" },
                   "cancelled \(cancelled), flushed \(flushed.value > flushesBefore), late audio played \(played.value - long.count), employee told \(told.map(\.played))")
            if stop != "finish" { s.closeAndWait(reason: "fixture finished") }
          } catch { report("7 \(stop) stops it", false, "\(error)") }
        }
        // 11. Speech fails before its first sound: nothing is said, it is logged, the employee is told.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { speaker.requests.count == 1 }
            let responses = voice.lookUpResponses.count
            speaker.end("HTTP 404: model not found"); _ = s.log
            voice.emit(.said("I am Aster.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete); _ = s.log
            let failed = s.log.first { $0.type == "verbatim_failed" }?.detail ?? "none"
            report("11 failure says nothing", played.value == 0 && failed == "HTTP 404: model not found" && voice.lookUpResponses.count == responses
                   && employee.spokenObservations.filter { $0.text == "I am Aster, the engineer." }.map(\.played) == [false],
                   "played \(played.value), logged \(failed)")
        } catch { report("11 failure", false, "\(error)") }
        // 12. A replaced voice connection doesn't stop it.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { speaker.requests.count == 1 }
            speaker.send(pcm); voice.emit(.reconnected("fixture")); speaker.send(pcm); _ = s.log
            report("12 reconnection keeps it", speaker.stream?.cancelled == false && played.value == 2 * pcm.count, "played \(played.value)")
        } catch { report("12 reconnection", false, "\(error)") }
        // 13. Markdown in the answer is spoken without its symbols; the voice model still gets the answer as written.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            employee.replyText = marked
            let (s, voice, _, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "M2?"))
            try await wait("answer") { speaker.requests.count == 1 }
            report("13 markdown", speaker.requests.first?.text == spokenMarked && voice.lookUpResponses.last?.answer == marked, "")
        } catch { report("13 markdown", false, "\(error)") }
        // 16. A sheet in force doesn't let the voice model speak over the answer; after it, sheet turns are as before.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: "{\"syntheticsVerbatim\": true, \"syntheticsSheet\": true}",
                                                                   speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { speaker.requests.count == 1 }
            speaker.send(pcm); _ = s.log
            voice.emit(.said("Something from the sheet.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete); _ = s.log
            let during = played.value
            speaker.end()
            try await wait("played") { s.log.contains { $0.type == "verbatim_played" } }
            voice.emit(.said("Something from the sheet.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete); _ = s.log
            report("16 sheet turn waits for the speech", s.log.contains { $0.type == "synthetics_sheet" && ($0.detail ?? "").hasSuffix("characters") }
                   && during == pcm.count && played.value == 2 * pcm.count, "during \(during), after \(played.value)")
        } catch { report("16 sheet", false, "\(error)") }
        // 17. A stopped answer's late audio never plays inside the next one.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q1", question: "Introduce yourself"))
            try await wait("first answer") { speaker.requests.count == 1 }
            s.tell("Stop there"); _ = s.log
            voice.emit(.lookUp(id: "q2", question: "Introduce yourself again"))
            try await wait("second answer") { speaker.requests.count == 2 }
            speaker.send(pcm, to: 0); _ = s.log
            let stale = played.value
            speaker.send(pcm, to: 1); _ = s.log
            report("17 stale audio", stale == 0 && played.value == pcm.count, "stale played \(stale), current \(played.value)")
        } catch { report("17 stale audio", false, "\(error)") }
        // 18. Someone starts speaking (marked activity): the answer stops then, and is stopped as that, not by loudness alone.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { speaker.requests.count == 1 }
            speaker.send(Data(count: 480_000)); _ = s.log
            var loud = Data()
            for i in 0..<8000 { var sample = Int16(i % 32 < 16 ? 8000 : -8000); withUnsafeBytes(of: &sample) { loud.append(contentsOf: $0) } }
            s.hear(loud); _ = s.log
            let cut = s.log.first { $0.type == "verbatim_cut" }?.detail ?? "none"
            report("18 someone speaks", speaker.stream?.cancelled == true && cut.hasPrefix("someone spoke") && played.value == 480_000,
                   "cut: \(cut.prefix(60))")
        } catch { report("18 someone speaks", false, "\(error)") }
        // 14. Setting off: the voice model says the answer, as today; no speech is made.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: nil, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { voice.responseCount > 0 }
            voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(pcm)); voice.emit(.turnComplete); _ = s.log
            report("14 setting off", made.value == 0 && voice.lookUpResponses.last?.quietly == false && played.value == pcm.count
                   && voice.instructions.contains(Project.relaySentence) && !s.log.contains { $0.type.hasPrefix("synthetics_verbatim") || $0.type.hasPrefix("verbatim") },
                   "speaker made \(made.value), quietly \(String(describing: voice.lookUpResponses.last?.quietly)), played \(played.value)")
        } catch { report("14 setting off", false, "\(error)") }
        // 15. Ordinary Stand with the setting on: unchanged.
        do {
            let speaker = ProbeSpeaker(), made = Counter()
            let (s, voice, played, scratch, _) = try await session(employee: nil, settingsJSON: onJSON, speaker: speaker, made: made)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            voice.emit(.said("I am Stand.")); voice.emit(.audio(pcm)); _ = s.log
            report("15 ordinary Stand", made.value == 0 && played.value == pcm.count && !s.log.contains { $0.type == "synthetics_verbatim" }, "")
        } catch { report("15 ordinary Stand", false, "\(error)") }
        try check(failed.isEmpty, "verbatim (failed: \(failed.joined(separator: ", ")))")
    }

    // stand#30: the employee's own line (Floor's `say`), opt-in `syntheticsSay`, with exactly one `say_done`.
    private static func sayChecks(root: URL) async throws {
        var failed: [String] = []
        func report(_ name: String, _ ok: Bool, _ detail: String) {
            print("\(ok ? "PASS" : "FAIL") say \(name): \(detail)")
            if !ok { failed.append(name) }
        }
        func json(_ object: Any) -> String {
            String(decoding: (try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])) ?? Data(), as: UTF8.self)
        }
        // S1. The setting: off by default, on only for a JSON true.
        func load(_ text: String?) throws -> Bool {
            let dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stand-say-" + UUID().uuidString)
            try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
            defer { try? FileManager.default.removeItem(at: dir) }
            if let text { try Data(text.utf8).write(to: dir.appendingPathComponent("brain.json")) }
            return BrainSettings.load(root: dir).syntheticsSay
        }
        let values = try [load(nil), load("{\"syntheticsVerbatim\": true}"), load("{\"syntheticsSay\": true}"),
                          load("{\"syntheticsSay\": false}"), load("{\"syntheticsSay\": \"yes\"}"), load("{\"syntheticsSay\": 1}")]
        report("S1 setting", values == [false, false, true, false, false, false], "read \(values)")

        // S2. The say_done lines, key for key.
        let lines = [SayOutcome.played(seconds: 2.4127).line(id: "S"), SayOutcome.cut(at: 1.1249, reason: "room_spoke").line(id: "S"),
                     SayOutcome.failed(reason: "tts: HTTP 404", cutAt: nil).line(id: "S"),
                     SayOutcome.failed(reason: "tts: dropped", cutAt: 0.5).line(id: "S"), SayOutcome.refused("busy").line(id: "S")].map(json)
        let expected = [#"{"id":"S","outcome":"played","played_s":2.41,"type":"say_done"}"#,
                        #"{"cut_at":1.12,"id":"S","outcome":"cut","reason":"room_spoke","type":"say_done"}"#,
                        #"{"id":"S","outcome":"failed","reason":"tts: HTTP 404","type":"say_done"}"#,
                        #"{"cut_at":0.5,"id":"S","outcome":"failed","reason":"tts: dropped","type":"say_done"}"#,
                        #"{"id":"S","outcome":"refused","reason":"busy","type":"say_done"}"#]
        report("S2 say_done lines", lines == expected, lines.joined(separator: " "))

        func session(employee: ProbeEmployee?, settingsJSON: String?, speaker: ProbeSpeaker)
            async throws -> (StandSession, ProbeVoice, Counter, URL, Counter) {
            let manager = FileManager.default
            let scratch = manager.temporaryDirectory.appendingPathComponent("stand-say-" + UUID().uuidString, isDirectory: true)
            try manager.createDirectory(at: scratch, withIntermediateDirectories: true)
            for dir in ["identity", "prompts", "talks"] {
                try manager.createSymbolicLink(at: scratch.appendingPathComponent(dir), withDestinationURL: Project.file(dir, root: root))
            }
            if let settingsJSON { try Data(settingsJSON.utf8).write(to: scratch.appendingPathComponent("brain.json")) }
            let voice = ProbeVoice(), played = Counter()
            var settings = StandSession.Settings()
            settings.talk = ""; settings.brief = "Introduce yourself and discuss the team."
            settings.hasPrompter = false; settings.hasWatch = false; settings.hasEar = false
            settings.shortestRemark = 0; settings.shortestReplyToNote = 0; settings.lookUpPatience = 0.01
            let session = StandSession(root: scratch, label: "say-check", settings: settings,
                                       brainFactory: { employee }, voiceFactory: { callback in voice.callback = callback; return voice },
                                       voiceKey: { "fixture-no-provider-call" }, speaker: { speaker })
            let flushed = Counter()
            session.onSpeech = { played.add($0.count) }
            session.onFlush = { flushed.add(1) }
            try await session.open()
            return (session, voice, played, scratch, flushed)
        }
        let onJSON = "{\"syntheticsSay\": true}"
        let line = "I'll unmute, say this, and mute again."
        let second = Data(count: 48_000) // one second of 24 kHz 16-bit mono
        func dones(_ e: ProbeEmployee, _ id: String) -> [SayOutcome] { e.sayDones.filter { $0.id == id }.map(\.outcome) }
        func types(_ s: StandSession) -> [String] { s.log.map(\.type) }

        // S3. Played: as written to speech, the voice told SILENT, its own turns withheld, and `played` only at the end of the timeline.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            employee.say("s1", line)
            try await wait("speech asked") { speaker.requests.count == 1 }
            let told = voice.informs.contains { $0.contains(line) }
            speaker.send(second); _ = s.log
            voice.emit(.said("Let me add something.")); voice.emit(.audio(second)); voice.emit(.turnComplete); _ = s.log
            let withheld = played.value == second.count
            speaker.end(); _ = s.log
            let endedAt = Date()
            let early = dones(employee, "s1")
            try await wait("played") { !dones(employee, "s1").isEmpty }
            let waited = Date().timeIntervalSince(endedAt)
            let outcome = dones(employee, "s1")
            var seconds = -1.0
            if case .played(let s)? = outcome.first { seconds = s }
            report("S3 played", speaker.requests.first.map { Array($0.text.utf8) } == Array(line.utf8) && speaker.requests.first?.voice == s.voice
                   && told && withheld && early.isEmpty && outcome.count == 1 && abs(seconds - 1.0) < 0.05 && waited > 0.8,
                   "told \(told), withheld \(withheld), early \(early), outcome \(outcome), waited \(String(format: "%.2f", waited)) s")
            let t = types(s)
            report("S3b logged", t.contains("say") && t.contains("say_start") && t.contains("say_done"), "\(t.filter { $0.hasPrefix("say") })")
            report("S3c employee told spoken once, played", employee.spokenObservations.filter { $0.text == line }.map(\.played) == [true], "")
            try await Task.sleep(nanoseconds: 200_000_000)
            report("S3d exactly one say_done", dones(employee, "s1").count == 1, "\(dones(employee, "s1"))")
        } catch { report("S3 played", false, "\(error)") }

        // S4-S7. Hush, someone speaking, a note and the end each cut it: one `cut` with its reason.
        for (stop, reason) in [("hush", "hush"), ("room", "room_spoke"), ("interrupted", "room_spoke"), ("note", "note"), ("finish", "meeting_end")] {
          do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker()
            let (s, voice, played, scratch, flushed) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker)
            defer { try? FileManager.default.removeItem(at: scratch) }
            employee.say("c", line)
            try await wait("speech asked") { speaker.requests.count == 1 }
            speaker.send(Data(count: 480_000)); _ = s.log // ten seconds: still playing when it is cut
            let flushesBefore = flushed.value
            switch stop {
            case "hush": s.hush()
            case "room":
                var loud = Data()
                for i in 0..<8000 { var sample = Int16(i % 32 < 16 ? 8000 : -8000); withUnsafeBytes(of: &sample) { loud.append(contentsOf: $0) } }
                s.hear(loud)
            case "note": s.tell("Stop there")
            case "interrupted": voice.emit(.interrupted)
            default: s.closeAndWait(reason: "fixture finished")
            }
            _ = s.log
            if stop == "finish" { try? await Task.sleep(nanoseconds: 100_000_000) }
            speaker.send(second); speaker.end(); _ = s.log
            let outcome = dones(employee, "c")
            var cutReason = "-", cutAt = -1.0
            if case .cut(let at, let why)? = outcome.first { cutReason = why; cutAt = at }
            report("S4 \(stop) cuts it", outcome.count == 1 && cutReason == reason && cutAt >= 0 && cutAt < 5
                   && speaker.stream?.cancelled == true && played.value == 480_000 && (stop == "finish" || flushed.value > flushesBefore),
                   "outcome \(outcome), late audio \(played.value - 480_000)")
            if stop != "finish" { s.closeAndWait(reason: "fixture finished") }
          } catch { report("S4 \(stop) cuts it", false, "\(error)") }
        }

        // S8. Speech fails before any sound: `failed`, nothing plays.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker()
            let (s, _, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            employee.say("f", line)
            try await wait("speech asked") { speaker.requests.count == 1 }
            speaker.end("HTTP 404: model not found"); _ = s.log
            try await wait("say_done") { !dones(employee, "f").isEmpty }
            report("S8 failure", played.value == 0 && dones(employee, "f") == [.failed(reason: "tts: HTTP 404: model not found", cutAt: nil)],
                   "\(dones(employee, "f"))")
        } catch { report("S8 failure", false, "\(error)") }

        // S9. Refusals, never queued: busy (a say asked for or playing; the voice model sounding), wrong meeting, empty, not ready.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker()
            let (s, voice, _, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker)
            defer { try? FileManager.default.removeItem(at: scratch) }
            employee.say("w", line, meeting: "stand-another-meeting")
            employee.say("e", "** **")
            try await wait("refusals") { dones(employee, "w").count + dones(employee, "e").count == 2 }
            employee.say("a", line)
            try await wait("speech asked") { speaker.requests.count == 1 }
            // Asked for but not sounding yet (no audio, so nothing scheduled): still busy.
            employee.say("p", "A line before the first sounds.")
            try await wait("busy before sound") { !dones(employee, "p").isEmpty }
            speaker.send(second); _ = s.log
            employee.say("b", "A second line.")
            try await wait("busy") { !dones(employee, "b").isEmpty }
            let firstStill = speaker.stream?.cancelled == false && dones(employee, "a").isEmpty
            speaker.end()
            try await wait("first played") { !dones(employee, "a").isEmpty }
            // The voice model's own permitted answer is sounding: busy too.
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { voice.responseCount > 0 }
            voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(Data(count: 480_000))); _ = s.log
            employee.say("v", line)
            try await wait("busy while the voice speaks") { !dones(employee, "v").isEmpty }
            s.closeAndWait(reason: "fixture finished")
            employee.say("n", line)
            try await wait("not ready") { !dones(employee, "n").isEmpty }
            report("S9 refusals", dones(employee, "w") == [.refused("wrong_meeting")] && dones(employee, "e") == [.refused("empty")]
                   && dones(employee, "p") == [.refused("busy")] && dones(employee, "b") == [.refused("busy")] && firstStill && dones(employee, "v") == [.refused("busy")]
                   && dones(employee, "n") == [.refused("not_ready")] && speaker.requests.count == 1,
                   "w \(dones(employee, "w")), e \(dones(employee, "e")), p \(dones(employee, "p")), b \(dones(employee, "b")), first kept \(firstStill), v \(dones(employee, "v")), n \(dones(employee, "n")), speech asked \(speaker.requests.count)")
        } catch { report("S9 refusals", false, "\(error)") }

        // S10. A look-up while the line plays doesn't cut it, and its answer doesn't sound over it.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker()
            let (s, voice, played, scratch, _) = try await session(employee: employee, settingsJSON: onJSON, speaker: speaker)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            employee.say("k", line)
            try await wait("speech asked") { speaker.requests.count == 1 }
            speaker.send(second); _ = s.log
            voice.emit(.lookUp(id: "q", question: "Introduce yourself"))
            try await wait("answer") { voice.responseCount > 0 }
            voice.emit(.said("I am Aster, the engineer.")); voice.emit(.audio(second)); _ = s.log
            let dropped = s.log.contains { $0.type == "lookup_dropped_say" }
            let asked = employee.questions.filter { $0.purpose == nil }.count
            report("S10 look-up during a say", speaker.stream?.cancelled == false && played.value == second.count && dones(employee, "k").isEmpty
                   && dropped && asked == 0,
                   "cancelled \(String(describing: speaker.stream?.cancelled)), played \(played.value), dropped \(dropped), employee asked \(asked)")
        } catch { report("S10 look-up during a say", false, "\(error)") }

        // S11. Setting off: the session takes no `say`; nothing is spoken, nothing changes.
        do {
            let employee = ProbeEmployee(), speaker = ProbeSpeaker()
            let (s, _, _, scratch, _) = try await session(employee: employee, settingsJSON: nil, speaker: speaker)
            defer { s.closeAndWait(reason: "fixture finished"); try? FileManager.default.removeItem(at: scratch) }
            report("S11 setting off", employee.onSay == nil && !types(s).contains { $0.hasPrefix("say") }, "onSay set \(employee.onSay != nil)")
        } catch { report("S11 setting off", false, "\(error)") }

        try check(failed.isEmpty, "say (failed: \(failed.joined(separator: ", ")))")
    }

    // stand#30: the wire itself, against a fixture Floor: `accepts` only with the setting, `say` reaches the
    // session only then (otherwise it still fails the meeting), and `say_done` goes out as one line.
    private static func sayProtocolChecks(python: String) async throws {
        let directory = FileManager.default.temporaryDirectory.appendingPathComponent("stand-say-protocol-" + UUID().uuidString)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: directory) }
        let script = directory.appendingPathComponent("floor.py"), out = directory.appendingPathComponent("lines.jsonl")
        try #"""
import json,sys
out=open(sys.argv[1],"a")
def emit(**item):
    print(json.dumps(dict(v=1,**item)),flush=True)
first=json.loads(sys.stdin.readline())
out.write(json.dumps(first)+"\n"); out.flush()
emit(type="ready",name="Aster",persona="You are Aster.",aliases=[])
emit(type="say",meeting=first["meeting"],id="S1",text="One line, as written.")
for raw in sys.stdin:
    line=json.loads(raw)
    out.write(json.dumps(line)+"\n"); out.flush()
    if line["type"]=="end":
        emit(type="ended"); break
"""#.write(to: script, atomically: true, encoding: .utf8)
        func lines() -> [[String: Any]] {
            ((try? String(contentsOf: out, encoding: .utf8)) ?? "").split(separator: "\n")
                .compactMap { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        }
        // On: begin lists `say`; the line reaches onSay; say_done is one line.
        do {
            try? FileManager.default.removeItem(at: out)
            let meeting = "stand-" + UUID().uuidString.lowercased()
            let data = try JSONEncoder().encode(["action": "attend", "home": directory.path, "meeting": meeting])
            let brain = SyntheticsBrain(command: [python, script.path, out.path], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 2, answerSeconds: 1, acceptsSay: true, request: SessionRequest(data))
            let got = Counter(), ended = Counter()
            let seen = SayBox()
            brain.onSay = { request in seen.set(request); got.add(1) }
            brain.onMeetingEnded = { _ in ended.add(1) }
            let problem = await brain.start()
            try check(problem == nil, "say on: startup \(problem ?? "")")
            try await wait("say reaches onSay") { got.value == 1 }
            brain.sayDone("S1", .played(seconds: 1.5))
            try await wait("say_done written") { lines().contains { $0["type"] as? String == "say_done" } }
            let begin = lines().first ?? [:]
            let done = lines().first { $0["type"] as? String == "say_done" } ?? [:]
            try check(begin["meeting"] as? String == meeting, "IPC meeting ID reaches Floor begin")
            try check((begin["accepts"] as? [String]) == ["say"], "say on: begin carries accepts [say]")
            try check(seen.value == SayRequest(meeting: brain.meetingID, id: "S1", text: "One line, as written.") && ended.value == 0,
                      "say on: the say line reaches the session, the meeting goes on")
            try check(done["id"] as? String == "S1" && done["outcome"] as? String == "played" && (done["played_s"] as? Double) == 1.5
                      && (done["v"] as? Int) == 1, "say on: one say_done line")
            _ = await brain.end()
            print("PASS say protocol: accepts, say to the session, say_done on the wire")
        }
        // On, but no session has taken it yet: refused not_ready at once, and the meeting goes on.
        do {
            try? FileManager.default.removeItem(at: out)
            let brain = SyntheticsBrain(command: [python, script.path, out.path], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 2, answerSeconds: 1, acceptsSay: true)
            let ended = Counter()
            brain.onMeetingEnded = { _ in ended.add(1) }
            _ = await brain.start()
            try await wait("say_done written") { lines().contains { $0["type"] as? String == "say_done" } }
            let done = lines().first { $0["type"] as? String == "say_done" } ?? [:]
            try check(done["id"] as? String == "S1" && done["outcome"] as? String == "refused" && done["reason"] as? String == "not_ready"
                      && ended.value == 0, "say before the session takes it: refused not_ready, meeting goes on")
            _ = await brain.end()
            print("PASS say protocol: a say before the session takes it is refused not_ready")
        }
        // Off: begin as before (no accepts), and a say line still fails the meeting.
        do {
            try? FileManager.default.removeItem(at: out)
            let brain = SyntheticsBrain(command: [python, script.path, out.path], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 2, answerSeconds: 1)
            let ended = Counter()
            brain.onMeetingEnded = { _ in ended.add(1) }
            _ = await brain.start()
            try await wait("unexpected say fails the meeting") { ended.value == 1 }
            let begin = lines().first ?? [:]
            try check(begin["accepts"] == nil && Set(begin.keys) == ["v", "type", "meeting", "goal"], "say off: begin unchanged, keys \(begin.keys.sorted())")
            _ = await brain.end()
            print("PASS say protocol off: begin unchanged, an unexpected say still fails the meeting")
        }
    }

    private final class SayBox: @unchecked Sendable {
        private let lock = NSLock(); private var request: SayRequest?
        var value: SayRequest? { lock.lock(); defer { lock.unlock() }; return request }
        func set(_ r: SayRequest) { lock.lock(); defer { lock.unlock() }; request = r }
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
heard=[]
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
    extra={}
    if mode=="appearance": extra=dict(role="Engineer",appearance=dict(v=1,style="robot",accent="#22C55E"))
    if mode=="human-appearance": extra=dict(role="Engineer",appearance=dict(v=2,style="human",preset="portrait-02",accent="#22C55E"))
    if mode=="bad-appearance": extra=dict(appearance=dict(v=2,style="photo",path="private-file"))
    if mode=="scalar-appearance": extra=dict(appearance="invalid")
    if mode=="null-appearance": extra=dict(appearance=None)
    if mode=="array-appearance": extra=dict(appearance=["invalid"])
    if mode=="large-appearance": extra=dict(appearance=dict(v=1,style="robot",accent="x"*5000))
    emit(type="ready",name="Aster",persona="You are Aster.",aliases=[],**extra)
for raw in sys.stdin:
    line=json.loads(raw)
    if line["type"]=="end":
        emit(type="ended")
        break
    if line["type"]=="heard": heard.append(line["text"]); continue
    if line["type"]!="ask": continue
    if mode=="heard-echo":
        emit(type="answer",id=line["id"],rev=line["rev"],text=json.dumps(heard))
        continue
    if mode in ("withdraw","withdraw-other","withdraw-nomeeting","bogus"):
        emit(type="answer",id=line["id"],rev=line["rev"],text="purpose=%s"%line.get("purpose"))
        if mode=="bogus": emit(type="bogus")
        elif line.get("purpose")=="sheet":
            if mode=="withdraw-nomeeting": emit(type="sheet_withdrawn")
            else: emit(type="sheet_withdrawn",meeting=first["meeting"] if mode=="withdraw" else "stand-other")
        continue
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
        for mode in ["denied", "malformed", "bool-version", "stale", "wrong-rev", "crash", "timeout", "old-id",
                     "appearance", "human-appearance", "bad-appearance", "scalar-appearance", "null-appearance", "array-appearance", "large-appearance"] {
            let brain = SyntheticsBrain(command: [python, script.path, mode], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 1, answerSeconds: 0.08)
            let problem = await brain.start()
            if ["denied", "malformed", "bool-version"].contains(mode) {
                try check(problem != nil, "bad startup must fail closed: " + mode)
            } else {
                try check(problem == nil, "valid startup: " + mode)
                if mode.contains("appearance") {
                    try check(brain.identity?.name == "Aster", "visual metadata preserves employee identity")
                    let expected = mode == "appearance" || mode == "human-appearance" ? "#22C55E" : AvatarAppearance.robot.accent
                    try check(brain.identity?.appearance.accent == expected, "optional visual metadata: " + mode)
                    if mode == "human-appearance" {
                        try check(brain.identity?.appearance.style == "human" && brain.identity?.appearance.preset == "portrait-02",
                                  "the employee's human portrait reaches Stand without changing its identity")
                    } else {
                        try check(brain.identity?.appearance.style == "robot", "legacy/invalid appearance retains robot fallback")
                    }
                    let answer = try await brain.answer("current")
                    try check(answer == "fresh answer", "visual metadata preserves answers")
                } else if mode == "old-id" {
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
        // stand#9: the sheet ask is marked; `sheet_withdrawn` is passed on and never ends the
        // meeting, marked as not this meeting's when it names another meeting or none (18);
        // any unknown line still ends the meeting as before.
        var failed: [String] = []
        for mode in ["withdraw", "withdraw-other", "withdraw-nomeeting", "bogus"] {
            let brain = SyntheticsBrain(command: [python, script.path, mode], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 1, answerSeconds: 1)
            let withdrawn = Counter(), ended = Counter()
            let other = Counter()
            brain.onSheetWithdrawn = { forThis in (forThis ? withdrawn : other).add(1) }
            brain.onMeetingEnded = { _ in ended.add(1) }
            let started = await brain.start()
            try check(started == nil, "valid startup: " + mode)
            let first = try? await (mode == "bogus" ? brain.answer("current") : brain.answer("sheet", purpose: "sheet"))
            try? await Task.sleep(nanoseconds: 200_000_000)
            let second = try? await brain.answer("current")
            let ok: Bool, detail = "first \(first ?? "-"), second \(second ?? "-"), withdrawn \(withdrawn.value), other \(other.value), ended \(ended.value)"
            switch mode {
            case "withdraw": ok = first == "purpose=sheet" && second == "purpose=None" && withdrawn.value == 1 && other.value == 0 && ended.value == 0
            case "bogus": ok = withdrawn.value == 0 && other.value == 0 && ended.value == 1 && second == nil
            default: ok = first == "purpose=sheet" && second == "purpose=None" && withdrawn.value == 0 && other.value == 1 && ended.value == 0
            }
            print("\(ok ? "PASS" : "FAIL") Floor line \(mode): \(detail)")
            if !ok { failed.append(mode) }
            _ = await brain.end()
        }
        try check(failed.isEmpty, "Floor sheet lines (failed: \(failed.joined(separator: ", ")))")
        // H7 (stand#6 rerun): the room's words reach Floor byte for byte, as heard lines.
        do {
            let brain = SyntheticsBrain(command: [python, script.path, "heard-echo"], home: directory.path, keyFile: "fixture-key-path",
                                         brief: "fixture", startSeconds: 1, answerSeconds: 1)
            let started = await brain.start()
            try check(started == nil, "valid startup: heard-echo")
            for text in Self.roomWords { brain.observe(.heard(text)) }
            let echoed = try await brain.answer("what was heard?")
            let got = (try? JSONSerialization.jsonObject(with: Data(echoed.utf8))) as? [String] ?? []
            let ok = got == Self.roomWords && got.map { Array($0.utf8) } == Self.roomWords.map { Array($0.utf8) }
            print("\(ok ? "PASS" : "FAIL") hearing 7 heard text reaches Floor byte for byte: \(got.count)/\(Self.roomWords.count) lines equal")
            _ = await brain.end()
            try check(ok, "heard lines must reach Floor byte for byte")
        }
        print("PASS Floor client: refused/malformed startup, bool version, stale/old IDs, wrong revision, crash, timeout and pre-registration cancellation")
    }

    private final class Counter {
        private let lock = NSLock()
        private var count = 0
        var value: Int { lock.lock(); defer { lock.unlock() }; return count }
        func add(_ value: Int) { lock.lock(); defer { lock.unlock() }; count += value }
    }

    private final class ProbeEmployee: EmployeeBrain, EmployeeSaying {
        // stand#30: what Floor's `say` would bring, and every `say_done` sent back.
        let meetingID = "stand-fixture-meeting"
        var onSay: (@Sendable (SayRequest) -> Void)?
        private var done: [(id: String, outcome: SayOutcome)] = []
        var sayDones: [(id: String, outcome: SayOutcome)] { lock.lock(); defer { lock.unlock() }; return done }
        func sayDone(_ id: String, _ outcome: SayOutcome) { lock.lock(); defer { lock.unlock() }; done.append((id, outcome)) }
        /// Floor sends a `say` for this meeting, or the one named.
        func say(_ id: String, _ text: String, meeting: String? = nil) {
            onSay?(SayRequest(meeting: meeting ?? meetingID, id: id, text: text))
        }
        var onAsk: (@Sendable (BrainAsk) async -> Bool)?
        var onActivity: (@Sendable (String) -> Void)?
        var onMeetingEnded: (@Sendable (String) -> Void)?
        var onSheetWithdrawn: (@Sendable (Bool) -> Void)?
        let summary = "fixture employee"
        var aliases: [String] = []
        var identity: EmployeeVoiceIdentity? {
            .init(name: "Aster", persona: "You are Aster, an engineer.", aliases: aliases,
                  role: "Engineer", appearance: try! .init(accent: "#22C55E"))
        }
        private var heardTexts: [String] = []
        /// The room's words as the session passed them on, one entry per fragment.
        var heard: [String] { lock.lock(); defer { lock.unlock() }; return heardTexts }
        private let lock = NSLock()
        private var observed = 0
        var observationCount: Int { lock.lock(); defer { lock.unlock() }; return observed }
        private var spoken: [(text: String, played: Bool, cutAt: Double?)] = []
        private var inFlight = 0
        /// What look-ups are answered with; "I am Aster, the engineer." by default.
        var replyText: String?
        /// What the sheet request is answered with; "I am Aster, the engineer." by default.
        var sheetText: String?
        private var asked: [(question: String, purpose: String?)] = []
        var questions: [(question: String, purpose: String?)] { lock.lock(); defer { lock.unlock() }; return asked }
        /// The employee withdraws its sheet, as Floor's `sheet_withdrawn` line delivers it.
        func withdraw(forThisMeeting: Bool = true) { onSheetWithdrawn?(forThisMeeting) }
        /// Withdraws while the sheet request is still unanswered, then answers it.
        var withdrawWhileWritingSheet = false
        /// Withdraws as the sheet answer is handed back, as one Floor read with both lines does.
        var withdrawWithSheetAnswer = false
        /// The sheet request throws at once, as a Floor that answers with an error does (stand#7).
        var sheetFails = false
        /// The sheet request takes this long before it is answered.
        var sheetDelay: Double = 0
        var spokenObservations: [(text: String, played: Bool, cutAt: Double?)] { lock.lock(); defer { lock.unlock() }; return spoken }
        var answering: Bool { lock.lock(); defer { lock.unlock() }; return inFlight > 0 }
        func observe(_ observation: MeetingObservation) {
            lock.lock(); defer { lock.unlock() }; observed += 1
            if case .spoken(let text, let played, let cutAt) = observation { spoken.append((text, played, cutAt)) }
            if case .heard(let text) = observation { heardTexts.append(text) }
        }
        func start() async -> String? { nil }
        func stop() {}
        private var gaveUpCount = 0
        var gaveUp: Int { lock.lock(); defer { lock.unlock() }; return gaveUpCount }
        func giveUp() { lock.lock(); defer { lock.unlock() }; gaveUpCount += 1; givenUp = giveUpEndsAnswer }
        /// How long a "slow:" question takes; 3 s unless a check sets it.
        var slowSeconds = 3.0
        /// giveUp() ends the answer under way, as Floor's cancel does (stand#18).
        var giveUpEndsAnswer = false
        private var givenUp = false, most = 0
        /// The most questions the employee was answering at one time.
        var mostAtOnce: Int { lock.lock(); defer { lock.unlock() }; return most }
        private var wasGivenUp: Bool { lock.lock(); defer { lock.unlock() }; return givenUp }
        private func began() { lock.lock(); defer { lock.unlock() }; inFlight += 1; most = max(most, inFlight); givenUp = false }
        private func ended() { lock.lock(); defer { lock.unlock() }; inFlight -= 1 }
        func answer(_ question: String, purpose: String) async throws -> String {
            lock.lock(); asked.append((question, purpose)); lock.unlock()
            if purpose == "sheet", sheetDelay > 0 { try await Task.sleep(nanoseconds: UInt64(sheetDelay * 1e9)) }
            if purpose == "sheet", sheetFails { throw StandError("fixture sheet failure") }
            if purpose == "sheet", withdrawWhileWritingSheet {
                onSheetWithdrawn?(true)
                try await Task.sleep(nanoseconds: 200_000_000)
            }
            if purpose == "sheet", withdrawWithSheetAnswer {
                defer { onSheetWithdrawn?(true) }
                return sheetText ?? "I am Aster, the engineer."
            }
            if purpose == "sheet", let sheetText { return sheetText }
            return try await reply(question)
        }
        func answer(_ question: String) async throws -> String {
            lock.lock(); asked.append((question, nil)); lock.unlock()
            if question.contains("write a short sheet"), let sheetText { return sheetText }
            return try await reply(question)
        }
        private func reply(_ question: String) async throws -> String {
            began(); defer { ended() }
            // "slow:" questions stand for an employee still working when the room moves on.
            let seconds = question.contains("slow:") ? slowSeconds : 0.05
            let until = Date().addingTimeInterval(seconds)
            while Date() < until {
                if wasGivenUp { throw StandError("fixture: the response was cancelled") }
                try await Task.sleep(nanoseconds: 10_000_000)
            }
            if question == "fail" { throw StandError("fixture failure") }
            return replyText ?? "I am Aster, the engineer."
        }
    }

    /// Speech played as written, without a provider: the check sends its audio and ends it.
    private final class ProbeSpeaker: VerbatimSpeaker {
        final class Stream: VerbatimStream {
            private let lock = NSLock()
            private var wasCancelled = false
            var cancelled: Bool { lock.lock(); defer { lock.unlock() }; return wasCancelled }
            func cancel() { lock.lock(); defer { lock.unlock() }; wasCancelled = true }
        }
        private let lock = NSLock()
        private var asked: [(text: String, voice: String, key: String)] = []
        private var handlers: [(audio: (Data) -> Void, end: (String?) -> Void)] = []
        private(set) var stream: Stream?
        var requests: [(text: String, voice: String, key: String)] { lock.lock(); defer { lock.unlock() }; return asked }
        func speak(_ text: String, voice: String, apiKey: String,
                   onAudio: @escaping (Data) -> Void, onEnd: @escaping (String?) -> Void) -> VerbatimStream {
            lock.lock(); defer { lock.unlock() }
            asked.append((text, voice, apiKey)); handlers.append((onAudio, onEnd))
            let stream = Stream(); self.stream = stream
            return stream
        }
        /// Sent even after a cancel, as a late chunk on the wire would be: the session must drop it.
        /// To the latest stream, or to an earlier one by its number.
        func send(_ pcm: Data, to index: Int? = nil) {
            lock.lock(); let call = index.map { handlers[$0] } ?? handlers.last; lock.unlock(); call?.audio(pcm)
        }
        func end(_ problem: String? = nil) { lock.lock(); let call = handlers.last; lock.unlock(); call?.end(problem) }
    }

    /// A brain that is not an employee: Stand's own look-up path (non-employee mode).
    private final class ProbePlainBrain: Brain {
        var onAsk: (@Sendable (BrainAsk) async -> Bool)?
        var onActivity: (@Sendable (String) -> Void)?
        let summary = "fixture plain brain"
        func start() async -> String? { nil }
        func stop() {}
        func giveUp() {}
        func answer(_ question: String) async throws -> String {
            try await Task.sleep(nanoseconds: question.contains("slow:") ? 1_000_000_000 : 50_000_000)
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
                     floor: Bool, marksActivity: Bool, context: (limit: Int, keep: Int)?, employeeResponses: Bool,
                     hearing: Hearing?) async throws {
            self.instructions = instructions; self.employeeResponses = employeeResponses; self.askHuman = askHuman != nil
            self.hearing = hearing
        }
        var hearing: Hearing?
        func respond(lookUp id: String, answer: String, quietly: Bool) {
            lock.lock(); defer { lock.unlock() }; responses += 1; responded.append((id, answer, quietly))
        }
        /// INTERRUPT responses (stand#18): kept with the others, and their ids apart.
        func interrupt(lookUp id: String, answer: String) {
            lock.lock(); defer { lock.unlock() }; responses += 1; responded.append((id, answer, false)); interrupting.append(id)
        }
        private var interrupting: [String] = []
        var interruptedIds: [String] { lock.lock(); defer { lock.unlock() }; return interrupting }
        private var responded: [(id: String, answer: String, quietly: Bool)] = []
        var lookUpResponses: [(id: String, answer: String, quietly: Bool)] { lock.lock(); defer { lock.unlock() }; return responded }
        var respondedIds: [String] { lock.lock(); defer { lock.unlock() }; return responded.map(\.id) }
        func respond(askHuman id: String, result: String, aloud: Bool) {}
        func respond(showPage id: String, result: String) {}
        func respond(scrollPage id: String, result: String) {}
        func sendMicrophone(_ pcm: Data) {}
        func activity(started: Bool) {}
        func instruct(_ text: String) {}
        func nudge(_ text: String) {}
        private var told: [String] = []
        var informs: [String] { lock.lock(); defer { lock.unlock() }; return told }
        func inform(_ text: String) { lock.lock(); defer { lock.unlock() }; told.append(text) }
        func close() {}
    }
}
