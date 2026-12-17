import AppKit
import StandCore
import StandAvatar

/// What the window shows and what its buttons do. It owns one session at a time, wired
/// to the real microphone, the system audio tap and the speakers.
@MainActor
final class SessionController: ObservableObject {
    enum Phase { case idle, connecting, running, stopping }

    /// One place Stand's notes come from, as the panel lists it.
    struct SourceRow: Identifiable {
        let id: String
        let name: String
        let place: String
        var detail: String
        var problem: String?
        /// Its position in brain.json's "sources". Nil for the project's own folder, which stays.
        let index: Int?
    }

    /// Something Stand wants to know from its human, to pass on to the meeting.
    struct Question: Identifiable {
        let id: String
        let text: String
    }

    /// Something Stand's brain wants a yes for before it does it.
    struct Ask: Identifiable {
        let id: String
        let what: String
        let until: Date
    }

    @Published var phase = Phase.idle
    @Published var standSpeaking = false
    @Published var roomSpeaking = false
    @Published private(set) var faceName = "Stand"
    @Published private(set) var faceChoice = AvatarAppearance.default.preset ?? "portrait-01"
    @Published private(set) var employeeFaceManaged = false
    let virtualCamera = VirtualCameraController()
    @Published var floorOpen = false
    @Published var lookingUp = false
    /// What the brain is doing just now, when it is doing more than reading the notes.
    @Published var brainBusy: String?
    /// The brain's open question to its human, if there is one.
    @Published var ask: Ask?
    @Published var elapsed = 0
    @Published var standText = ""
    @Published var roomText = ""
    @Published var message: String?
    @Published var lastRun: URL?
    @Published var lastRunSummary: String?
    @Published var talks = [String]()
    /// The talk Stand will give, as a path. Empty when it gives none and joins the discussion.
    @Published var talk = "talks/introducing-stand.md" {
        didSet {
            guard talk != oldValue else { return }
            if isLive { UserDefaults.standard.set(talk, forKey: "StandTalk") }
            checkTalkForPages()
        }
    }
    /// The chosen talk names pages for its sections, so it is given with a window of pages to share in the call.
    @Published var talkShowsPages = false
    /// Where those pages are put up: in a window of Stand's own, or in one Stand opens in its
    /// human's own Chrome. The choice is kept on this Mac.
    @Published var pagesInChrome = false {
        didSet {
            guard pagesInChrome != oldValue else { return }
            if isLive { UserDefaults.standard.set(pagesInChrome ? "chrome" : "window", forKey: "StandPagesIn") }
        }
    }
    /// The pages the chosen talk names that are not there, each in a sentence: a document that
    /// is not in the folders Stand was given, or a heading its document does not have.
    @Published var talkPagesMissing = [String]()
    var attending: Bool { urlMeeting || talk.isEmpty }
    /// The voices Stand can speak with, and the one chosen, by name. The choice is kept on this Mac.
    @Published var voices = [Voice]()
    @Published var voice = Voices.usual {
        didSet {
            guard voice != oldValue else { return }
            samplePlayer.stop() // the sample of the voice just left is not heard on under the new name
            hearing = nil
            playWhenFetched = nil
            if isLive { UserDefaults.standard.set(voice, forKey: "StandVoice") }
        }
    }
    /// The voice whose sample has been asked for and has not made a sound yet.
    @Published var hearing: String?

    /// What the human wrote about the next meeting. Kept in brief.md.
    @Published var brief = "" { didSet { if !loadingBrief && brief != oldValue { briefChanged() } } }
    /// "14 files from 2 places", or what is wrong.
    @Published var notesLine = "Looking for notes…"
    @Published var sources = [SourceRow]()
    @Published var showingSources = false
    @Published var checkingSources = false
    /// While the pages among the sources are being read through the browser.
    @Published var readingPages = false
    /// Why a page among the sources could not be read, by its address, since it was last tried.
    private var pageProblems = [String: String]()
    @Published var sourcesMessage: String?
    /// While the brain is writing a talk for the meeting described in the brief: what it is doing just now.
    @Published var preparing: String?
    /// The talk the brain last wrote here, said in a line, until another talk is chosen.
    @Published var preparedLine: String?
    /// What the prompter last put in front of Stand, and the last point it thought worth saying.
    @Published var sheet: String?
    @Published var cue: String?
    /// What Stand has asked its human and is waiting on, oldest first, and the answer being typed.
    @Published var questions = [Question]()
    @Published var reply = ""
    /// The note being typed to Stand during a meeting, and the ones already passed.
    @Published var note = ""
    @Published var passed = [String]()
    /// True until this Mac has a key for the voice model. The panel then asks for one, once.
    @Published var needsKey = false
    /// What stands in the way of looking things up on this Mac, if anything does.
    @Published var brainNotice: String?
    /// What the sessions kept here add up to, by their own estimates. The voice service is
    /// paid from a balance Stand cannot see, and this is the only number to watch it by.
    @Published var spendLine: String?
    /// Which build this is, on a packaged app: shown small, so that a report from another Mac can say.
    let build = Bundle.main.object(forInfoDictionaryKey: "StandBuild") as? String

    /// Counts up each time the note field should take the keyboard.
    @Published var noteFocusRequests = 0
    /// Called when a note has been passed or given up, so the keyboard can go back where it was.
    var onNoteDone: (() -> Void)?

    private var session: StandSession?
    private var audio: AudioIO?
    /// The window a talk's pages are shown in, when the talk names any. Its human shares it in the call.
    private var pageScreen: PageScreen?
    private var screenIsFor: String? // the project folder the open window reads its pages from
    /// What last came of asking the screen for a page, for the panel.
    @Published var screenSays: String?
    /// What the brain's watch last changed about the talk: it waits, it goes on, it moved.
    @Published var watchSays: String?
    /// The samples already fetched, so that hearing a voice a second time costs nothing; the
    /// ones on their way; and what plays them.
    private var samples = [String: Data]()
    private var fetching = Set<String>()
    /// A voice asked for again while its sample was still on its way and no longer playing: it is played once it is all here.
    private var playWhenFetched: String?
    private let samplePlayer: SpeechPlayer
    /// How much of the sample now playing has come out of the speakers, in seconds. For the check that presses "Hear it" with nobody there.
    var samplePlayed: Double { samplePlayer.played }
    private var clock: Timer?
    private var avatarClock: Timer?
    private let avatarAudio = AvatarAudioTimeline()
    private var avatarWindow: AvatarWindowController?
    private var faceIdentity = try! AvatarState(name: "Stand", role: "Meeting attendant")
    private var faceHasJoined = false
    private var standaloneFaceAppearance = AvatarAppearance.default
    private var linkedCheck: Timer?
    private var briefSaveFailed = false
    private var briefSave: DispatchWorkItem?
    private var startedAt = Date()
    private let root: URL?
    /// False for a controller that only draws a picture of the panel. It must never write
    /// to disk: its brief is made up.
    private let isLive: Bool

    var status: String {
        switch phase {
        case .idle: return "Idle"
        case .connecting: return "Connecting…"
        case .stopping: return "Saving the run…"
        case .running:
            if standSpeaking { return "\(faceName) is speaking" }
            if lookingUp { return brainBusy.map { "Checking: \($0)" } ?? "Checking its notes" }
            if roomSpeaking { return "Hearing someone" }
            return floorOpen ? "Waiting for questions" : attending ? "In the meeting, listening" : "Listening"
        }
    }

    /// `live` is false for a controller that only draws a picture of the panel: it reads
    /// nothing from the network and starts no timers. `sampleVolume` is how loud a sample
    /// of a voice is played; zero is for checking "Hear it" without a sound.
    init(live: Bool = true, sampleVolume: Float = 1, fixtureRoot: URL? = nil) {
        isLive = live
        samplePlayer = SpeechPlayer(volume: sampleVolume)
        root = fixtureRoot ?? (try? Project.root())
        guard let root else {
            message = "Stand's text files were not found. Rebuild the app from the repo with mac/scripts/build.sh."
            notesLine = "No notes"
            return
        }
        talks = Project.talks(root: root)
        // What was chosen last time, a talk or none, is chosen again.
        if live, let last = UserDefaults.standard.string(forKey: "StandTalk"), last.isEmpty || talks.contains(last) { talk = last }
        if !talk.isEmpty, !talks.contains(talk) { talk = talks.first ?? "" }
        // Where pages go up: what this run was told (STAND_SCREEN), or what was chosen last time.
        if let told = PageScreen.Where.told { pagesInChrome = told == .browser }
        else if live { pagesInChrome = UserDefaults.standard.string(forKey: "StandPagesIn") == "chrome" }
        checkTalkForPages()
        voices = Voices.all(root: root)
        if live, let last = UserDefaults.standard.string(forKey: "StandVoice"), voices.contains(where: { $0.name == last }) { voice = last }
        brief = Project.brief(root: root)
        guard live else { return }
        if BrainSettings.load(root: root).permitsLaunch {
            let dir = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent(".stand-ipc")
            listener = SessionListener(directory: dir) { [weak self] request in
                self?.receive(request, directory: dir) ?? "unavailable"
            }
            if listener == nil { NSLog("Stand session listener unavailable") }
        }
        if let saved = UserDefaults.standard.data(forKey: "StandFaceAppearance"),
           let appearance = try? AvatarAppearance.decode(saved) {
            standaloneFaceAppearance = appearance
            faceChoice = appearance.preset ?? "robot"
        }
        resetFaceIdentity()
        // The 50 ms face clock runs only while the preview is open or a meeting app takes
        // Stand Camera's frames; only a signed camera build ever looks for the camera.
        virtualCamera.onGateChange = { [weak self] in self?.updateFaceClock() }
        virtualCamera.startWatching()
        needsKey = (try? Project.geminiKey(root: root)) == nil
        lookForBrain(root: root)
        addUpSpend()
        refreshSources(check: true)
        // Linked repositories are checked every ten minutes, in a meeting or out of one.
        linkedCheck = Timer.scheduledTimer(withTimeInterval: LinkedRepos.checkInterval, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshSources(check: true) }
        }
    }

    /// Looking for the brain can mean asking a shell where it is, which takes a moment: not on the main thread.
    private func lookForBrain(root: URL) {
        Task.detached(priority: .utility) {
            let notice = BrainFactory.missing(root: root)
            await MainActor.run { [weak self] in self?.brainNotice = notice }
        }
    }

    /// Adds up what the sessions kept here cost, off the main thread: there can be hundreds.
    private func addUpSpend() {
        guard isLive, let root else { return }
        Task.detached(priority: .utility) {
            let line = Spend.total(root: root).line
            await MainActor.run { [weak self] in self?.spendLine = line }
        }
    }

    // MARK: The meeting

    /// A public face contains only the connected employee's name, role and appearance.
    /// The private operator panel is never captured for the camera.
    func showFace() {
        if avatarWindow == nil {
            let window = AvatarWindowController(state: faceIdentity)
            window.onVisibilityChange = { [weak self] open in self?.virtualCamera.setPreviewOpen(open) }
            avatarWindow = window
        }
        refreshFace()
        avatarWindow?.show()
    }

    /// Standalone appearance is a local preference. Connected employees retain their
    /// own durable Synthetics appearance; this menu cannot override their identity.
    func chooseFace(_ choice: String) {
        guard phase == .idle, !employeeFaceManaged else { return }
        let appearance: AvatarAppearance?
        if choice == "robot" {
            appearance = try? AvatarAppearance(accent: standaloneFaceAppearance.accent)
        } else {
            appearance = try? .human(preset: choice, accent: standaloneFaceAppearance.accent)
        }
        guard let appearance else { return }
        standaloneFaceAppearance = appearance
        faceChoice = appearance.preset ?? "robot"
        if isLive, let data = try? JSONEncoder().encode(appearance) {
            UserDefaults.standard.set(data, forKey: "StandFaceAppearance")
        }
        resetFaceIdentity()
        refreshFace()
    }

    private func resetFaceIdentity() {
        let employee = root.map { BrainSettings.load(root: $0).connectionMode == "synthetics" } ?? false
        employeeFaceManaged = employee
        faceName = employee ? "Employee" : "Stand"
        faceIdentity = try! AvatarState(name: faceName, role: employee ? "Connect to load identity" : "Meeting attendant",
                                       appearance: employee ? .robot : standaloneFaceAppearance)
        faceHasJoined = false
        avatarAudio.flush()
    }

    private func adoptFaceIdentity(from session: StandSession) {
        if let identity = session.speakerIdentity {
            faceName = Self.faceLabel(identity.name, limit: 120, fallback: "Employee")
            faceIdentity = (try? AvatarState(name: faceName, role: Self.faceLabel(identity.role, limit: 300),
                                            appearance: identity.appearance)) ?? faceIdentity
        } else {
            faceName = "Stand"
            faceIdentity = try! AvatarState(name: "Stand", role: "Meeting attendant", appearance: standaloneFaceAppearance)
        }
        faceHasJoined = true
    }

    private static func faceLabel(_ text: String, limit: Int, fallback: String = "") -> String {
        var label = String(String.UnicodeScalarView(text.unicodeScalars.filter {
            !CharacterSet.controlCharacters.contains($0)
        })).split(whereSeparator: \.isWhitespace).joined(separator: " ")
        while label.utf8.count > limit { label.removeLast() }
        return label.isEmpty ? fallback : label
    }

    private func refreshFace() {
        let activity: AvatarActivity
        switch phase {
        case .running: activity = standSpeaking ? .speaking : lookingUp ? .thinking : .listening
        case .connecting: activity = .thinking
        case .stopping: activity = .offline
        case .idle: activity = faceHasJoined ? .offline : .idle
        }
        let mouth = activity == .speaking ? avatarAudio.mouthLevel(at: ProcessInfo.processInfo.systemUptime) : 0
        guard let frame = try? faceIdentity.updating(activity: activity, mouth: mouth) else { return }
        avatarWindow?.update(frame)
        virtualCamera.publish(frame)
    }

    private func updateFaceClock() {
        guard virtualCamera.gate.faceClockRuns else {
            avatarClock?.invalidate()
            avatarClock = nil
            return
        }
        guard avatarClock == nil else { return }
        let faceClock = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            Task { @MainActor in self?.refreshFace() }
        }
        avatarClock = faceClock
        RunLoop.main.add(faceClock, forMode: .common)
    }

    func stopFace() {
        virtualCamera.onGateChange = nil
        virtualCamera.stopWatching()
        avatarClock?.invalidate()
        avatarClock = nil
        avatarAudio.flush()
        virtualCamera.stopPublishing()
        avatarWindow?.close()
    }

    private var loadingBrief = false
    private var urlMeeting = false
    private var attempt: UUID?
    private var connecting: Task<Void, Never>?
    private var permission: () async -> Bool = { await AudioIO.microphoneAllowed() }
    private var openMeeting: (StandSession, StandSession.Settings) async throws -> (() -> Void) = { session, _ in
        try await session.open()
        return { session.closeAndWait(reason: "cancelled during connection") }
    }

    func handle(_ urls: [URL]) {
        guard let root, let action = LaunchAction(urls, root: root) else { return }
        switch action {
        case .end: stop()
        case .attend:
            guard phase == .idle, preparing == nil else { return }
            guard briefSave == nil, !briefSaveFailed, let fresh = try? LaunchAction.readBrief(root: root) else {
                message = "Finish saving brief.md before joining by URL."
                return
            }
            loadingBrief = true
            brief = fresh
            loadingBrief = false
            start(urlBrief: fresh)
        }
    }

    private var owner: SessionRequest?
    private var listener: SessionListener?

    // Admission, phase change and cancellation are one main-actor transaction.
    private func receive(_ request: SessionRequest, directory: URL) -> String {
        guard let root, request.matches(BrainSettings.load(root: root)) else { return "disabled_or_wrong_home" }
        if request.action == "end" {
            guard phase == .connecting || phase == .running,
                  owner?.meeting == request.meeting, owner?.home.utf8.elementsEqual(request.home.utf8) == true else {
                // Fence delayed Attend even if cancellation arrived first.
                _ = request.consume(in: directory)
                return "mismatch"
            }
            stop()
            return "accepted"
        }
        guard request.consume(in: directory) else { return "reused" }
        guard phase == .idle, preparing == nil else { return "busy" }
        guard briefSave == nil, !briefSaveFailed, let fresh = try? LaunchAction.readBrief(root: root) else {
            return "brief_unavailable"
        }
        loadingBrief = true
        brief = fresh
        loadingBrief = false
        start(urlBrief: fresh, request: request)
        return "accepted"
    }

    func start(urlBrief: String? = nil, request: SessionRequest? = nil) {
        guard phase == .idle else { return }
        let id = UUID()
        owner = request
        attempt = id
        urlMeeting = urlBrief != nil
        resetFaceIdentity()
        phase = .connecting
        message = nil
        standText = ""
        roomText = ""
        floorOpen = false
        passed = []
        note = ""
        samplePlayer.stop() // a sample of a voice must not play on into the meeting
        hearing = nil
        playWhenFetched = nil
        if !urlMeeting { saveBriefNow() }
        connecting = Task {
            defer { connecting = nil }
            do {
                try Task.checkCancellation()
                guard let root else { throw StandError("Stand's files were not found.") }
                let allowed = await permission()
                try Task.checkCancellation()
                guard allowed else {
                    throw StandError("Stand needs the microphone. Allow it in System Settings > Privacy & Security > Microphone, then start again.")
                }
                var settings = StandSession.Settings()
                settings.launchedByURL = urlMeeting
                settings.request = request
                settings.talk = urlMeeting ? "" : talk
                settings.brief = urlBrief ?? brief
                settings.voice = voice
                settings.echoSettle = 1.0 // the echo canceller leaks Stand's first second
                let session = StandSession(root: root, label: "app", settings: settings)
                // A talk that names pages for its sections is given with them up in a window,
                // Stand's own or one in Chrome, which its human shares in the call. Stand moves it.
                if !urlMeeting, let screen = openScreen(root: root) {
                    session.screen = screen
                    screenSays = "Share \(screen.toShare) in the call. Stand changes its pages."
                }
                let audio = AudioIO()
                let timeline = avatarAudio
                session.onSpeech = { [weak audio, timeline] pcm in
                    // This callback contains only speech permitted for playback, including
                    // employee authorization. Queue its envelope at playback speed.
                    timeline.enqueue(pcm, at: ProcessInfo.processInfo.systemUptime)
                    audio?.play(pcm)
                }
                session.onFlush = { [weak audio, timeline] in
                    timeline.flush()
                    audio?.flush()
                }
                session.onUpdate = { [weak self] update in
                    Task { @MainActor in
                        guard let self, self.attempt == id else { return }
                        if case .closed = update, self.session == nil { return }
                        self.apply(update)
                    }
                }
                let cleanUp = try await openMeeting(session, settings)
                if Task.isCancelled || session.closed {
                    cleanUp()
                    throw CancellationError()
                }
                precondition(isLive, "Offline probe reached audio startup")
                adoptFaceIdentity(from: session)
                audio.onHeard = { [weak session] pcm in session?.hear(pcm) }
                do {
                    try audio.start()
                } catch {
                    session.close(reason: "the audio could not start")
                    throw error
                }
                self.session = session
                self.audio = audio
                phase = .running
                startedAt = Date()
                elapsed = 0
                clock = Timer.scheduledTimer(withTimeInterval: 1, repeats: true) { [weak self] _ in
                    Task { @MainActor in
                        guard let self else { return }
                        self.elapsed = Int(Date().timeIntervalSince(self.startedAt))
                    }
                }
                session.begin()
                refreshSources(check: false) // the session has just checked the linked repositories itself
            } catch {
                avatarAudio.flush()
                attempt = nil
                urlMeeting = false
                message = Task.isCancelled ? nil : "\(error)"
                // A key the service will not take is asked for again, the way a missing one is.
                if message == GeminiLive.keyRefused { needsKey = true }
                phase = .idle
            }
        }
    }

    /// The window the chosen talk's pages are shown in, put in front for its human to share.
    /// Nil when the talk names no pages. A window left from the talk before is closed.
    func openScreen(root: URL) -> PageScreen? {
        checkTalkForPages()
        guard talkShowsPages else {
            pageScreen?.close()
            pageScreen = nil
            return nil
        }
        // The window that is already open is used again: its human may be sharing it.
        let place: PageScreen.Where = pagesInChrome ? .browser : .window
        if let open = pageScreen, screenIsFor == root.path, open.place == place {
            open.bringToFront()
            return open
        }
        pageScreen?.close()
        let screen = PageScreen(root: root, visible: true, in: place)
        screen.bringToFront()
        pageScreen = screen
        screenIsFor = root.path
        return screen
    }

    /// Before the meeting: opens the window with the talk's first page in it, so that its
    /// human can put it where they want it and share it in the call before Stand says a word.
    func showScreenNow() {
        guard phase == .idle, let root = try? Project.root(), let screen = openScreen(root: root),
              let plan = try? String(contentsOf: Project.file(talk, root: root), encoding: .utf8),
              let first = TalkPlan.sections(in: plan).compactMap(\.show).first else { return }
        Task {
            let look = await screen.show(first)
            if !look.shown { message = "The talk's first page did not come up: \(look.problem ?? "it is not known why.")" }
        }
    }

    private func checkTalkForPages() {
        guard !talk.isEmpty, let root = try? Project.root(),
              let plan = try? String(contentsOf: Project.file(talk, root: root), encoding: .utf8) else {
            talkShowsPages = false
            talkPagesMissing = []
            return
        }
        talkShowsPages = TalkPlan.sections(in: plan).contains { $0.show != nil }
        // A page that will not come up is better heard of now than in the meeting.
        talkPagesMissing = talkShowsPages ? Pages.missing(in: plan, sources: NotesSource.all(root: root, settings: BrainSettings.load(root: root)).sources) : []
    }

    func stop() {
        if phase == .connecting {
            phase = .stopping
            connecting?.cancel()
            return
        }
        guard phase == .running else { return }
        phase = .stopping
        avatarAudio.flush()
        refreshFace()
        session?.close(reason: "stopped from the app")
    }

    /// The override: Stand stops talking at once and waits to be spoken to.
    func hush() {
        guard phase == .running else { return }
        session?.hush()
    }

    /// Passes Stand what is in the note field. Only Stand gets it; nothing is said of the note itself.
    func tell() {
        let text = note.trimmingCharacters(in: .whitespacesAndNewlines)
        guard phase == .running, !text.isEmpty else { return }
        session?.tell(text)
        note = ""
        onNoteDone?()
    }

    /// Escape in the note field: nothing is passed.
    func dropNote() {
        note = ""
        onNoteDone?()
    }

    /// Keeps the key for the voice model, in .env in Stand's folder on this Mac.
    func saveKey(_ key: String) {
        let key = key.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let root, !key.isEmpty else { return }
        do {
            try Project.save(setting: "GEMINI_API_KEY", value: key, root: root)
            needsKey = false
            message = nil
        } catch {
            message = "The key could not be saved: \(error.localizedDescription)"
        }
    }

    /// The human's answer to what the brain asked to do.
    func answerAsk(_ allow: Bool) {
        guard let ask else { return }
        session?.answer(ask: ask.id, allow: allow)
        self.ask = nil
    }

    /// Answers the oldest question Stand has put to its human with what is typed, or,
    /// with `nothing`, tells Stand there is no answer.
    func answerQuestion(nothing: Bool = false) {
        guard let question = questions.first else { return }
        let text = reply.trimmingCharacters(in: .whitespacesAndNewlines)
        guard nothing || !text.isEmpty else { return }
        session?.answer(question: question.id, with: nothing ? nil : text)
        reply = ""
        onNoteDone?()
    }

    /// Puts the keyboard in the note field, from the hotkey.
    func focusNote() {
        guard phase == .running else { return }
        noteFocusRequests += 1
    }

    func reveal(_ url: URL) {
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    /// Makes the one file to send when something went wrong, and shows it in the Finder.
    func makeProblemReport() {
        guard let root else { return }
        Task.detached(priority: .utility) {
            do {
                let zip = try ProblemReport.make(root: root)
                await MainActor.run { [weak self] in self?.reveal(zip) }
            } catch {
                await MainActor.run { [weak self] in self?.message = "The report could not be made: \(error)" }
            }
        }
    }

    func openProjectFolder() {
        if let root { NSWorkspace.shared.open(root) }
    }

    // MARK: Whose voice

    /// Says a few lines in the chosen voice, so that it can be chosen by ear. The first
    /// time for each voice the lines come from the voice service, a second or so before
    /// the first word and about a quarter of a cent; after that they are kept until Stand quits.
    func hearVoice() {
        guard phase == .idle, let root else { return }
        let name = voice
        if let pcm = samples[name] {
            let stretch = samplePlayer.begin()
            samplePlayer.play(pcm, of: stretch)
            rest(stretch, after: pcm)
            return
        }
        if fetching.contains(name) {
            // On its way already. If it is no longer playing as it comes (another voice was chosen
            // in between), it is played from the start once the rest has arrived.
            if hearing != name, samplePlayer.played == 0 {
                hearing = name
                playWhenFetched = name
            }
            return
        }
        fetching.insert(name)
        hearing = name
        message = nil
        let player = samplePlayer
        let stretch = player.begin()
        Task.detached(priority: .userInitiated) {
            do {
                let pcm = try await Voices.sample(name, root: root) { piece in
                    player.play(piece, of: stretch)
                    Task { @MainActor [weak self] in
                        // The first sound ends the wait, unless this sample is now only being fetched to be played afterwards.
                        if self?.hearing == name, self?.playWhenFetched != name { self?.hearing = nil }
                    }
                }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.samples[name] = pcm
                    self.fetching.remove(name)
                    if self.hearing == name { self.hearing = nil }
                    if self.playWhenFetched == name {
                        self.playWhenFetched = nil
                        if self.voice == name, self.phase == .idle { self.hearVoice() } // now from what is kept
                    } else {
                        self.rest(stretch, after: pcm)
                    }
                }
            } catch {
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.fetching.remove(name)
                    if self.hearing == name { self.hearing = nil }
                    if self.playWhenFetched == name { self.playWhenFetched = nil }
                    self.message = "\(error)"
                    if self.message == GeminiLive.keyRefused { self.needsKey = true }
                }
            }
        }
    }

    /// Lets go of the speakers once a sample has had time to play out, unless another has begun.
    private func rest(_ stretch: Int, after pcm: Data) {
        let seconds = Double(pcm.count / 2) / GeminiLive.speechRate + 1
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            self?.samplePlayer.stop(ifStill: stretch)
        }
    }

    // MARK: Preparing a talk

    /// Has the brain write a talk for the meeting the brief describes, from the notes and
    /// the code, and chooses that talk. It takes a few minutes; nothing else waits on it.
    func prepare() {
        guard phase == .idle, preparing == nil, let root else { return }
        saveBriefNow()
        let request = brief
        preparing = "getting ready"
        preparedLine = nil
        message = nil
        Task.detached(priority: .userInitiated) {
            do {
                let talk = try await Preparation.prepare(root: root, request: request) { what in
                    Task { @MainActor [weak self] in
                        if self?.preparing != nil { self?.preparing = what }
                    }
                }
                await MainActor.run { [weak self] in
                    guard let self else { return }
                    self.preparing = nil
                    self.talks = Project.talks(root: root)
                    self.talk = talk.path
                    self.preparedLine = "Its brain wrote “\(talk.title)”: \(talk.sections) sections\(talk.pages > 0 ? ", \(talk.pages) with a page to show" : ""), in \(Int(talk.seconds / 60) + 1) min. Read it before the meeting."
                }
            } catch {
                await MainActor.run { [weak self] in
                    self?.preparing = nil
                    self?.message = "\(error)"
                }
            }
        }
    }

    /// Opens the chosen talk's file, to read or change.
    func openTalk() {
        guard let root, !talk.isEmpty else { return }
        NSWorkspace.shared.open(Project.file(talk, root: root))
    }

    // MARK: The brief

    private func briefChanged() {
        guard isLive else { return }
        // Saved a moment after the typing stops, and again when a meeting starts.
        briefSave?.cancel()
        let work = DispatchWorkItem { [weak self] in self?.saveBriefNow() }
        briefSave = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8, execute: work)
    }

    private func saveBriefNow() {
        briefSave?.cancel()
        briefSave = nil
        briefSaveFailed = false
        guard isLive, let root, brief.trimmingCharacters(in: .whitespacesAndNewlines) != Project.brief(root: root) else { return }
        do { try Project.saveBrief(brief, root: root) } catch {
            briefSaveFailed = true
            message = "The brief could not be saved: \(error.localizedDescription)"
        }
    }

    // MARK: Where the notes come from

    /// Reads the notes again and says what was found. With `check`, linked repositories
    /// are checked on GitHub first.
    func refreshSources(check: Bool) {
        guard let root else { return }
        if check {
            guard !checkingSources else { return }
            checkingSources = true
        }
        Task.detached(priority: .utility) {
            let library = NotesLibrary(root: root, settings: BrainSettings.load(root: root))
            let statuses = check ? await LinkedRepos.refresh(root: root, sources: library.sources)
                : LinkedRepos.statuses(root: root, sources: library.sources)
            let notes = library.current()
            await MainActor.run { [weak self] in self?.show(library: library, notes: notes, statuses: statuses, checked: check) }
        }
    }

    private func show(library: NotesLibrary, notes: Notes, statuses: [LinkedRepos.Status], checked: Bool) {
        if checked { checkingSources = false }
        var rows = [SourceRow]()
        var problems = library.problems
        for (source, count) in zip(library.sources, notes.counts) {
            var detail = count.files + count.others == 0 ? "nothing to read here"
                : count.others == 0 ? "\(count.files) \(count.files == 1 ? "file" : "files")"
                : "\(count.files) \(count.files == 1 ? "note" : "notes"), \(count.others) other \(count.others == 1 ? "file" : "files") to search"
            var problem: String?
            if let status = statuses.first(where: { $0.name == source.name }), source.repo != nil {
                if let error = status.error {
                    problem = status.sha == nil ? error : "Not updated: \(error)"
                } else if let sha = status.sha {
                    detail += ", at \(sha.prefix(7)), checked \(Self.ago(status.checkedAt))"
                }
            } else if let page = source.page {
                // A page from the browser: what is kept of it, and since when.
                let kept = root.flatMap { PageCopies.kept(page, root: $0) }
                detail = kept.map { "“\($0.title)”, read \(Self.ago($0.readAt))" } ?? (readingPages ? "being read…" : "not read yet")
                problem = pageProblems[page.absoluteString]
            } else if source.repo == nil, !FileManager.default.fileExists(atPath: source.folder.path) {
                problem = "This folder is not there."
            }
            if problem != nil { problems.append("\(source.name): \(problem!)") }
            rows.append(SourceRow(id: "\(source.index ?? -1)-\(source.name)", name: source.name, place: source.place,
                                  detail: detail, problem: problem, index: source.index))
        }
        sources = rows
        let settings = BrainSettings.load(root: root ?? URL(fileURLWithPath: "/"))
        let big = notes.fits(within: settings.docsStuffLimitChars) ? "" : " (a lot: answers will take longer)"
        // Without notes the brain can still look further, if brain.json lets it.
        let beyond = settings.web ? "the web" : !settings.mcpConfig.isEmpty || settings.claudeCodeSetup ? "its tools" : nil
        notesLine = notes.isEmpty ? (beyond.map { "No notes. Stand can still look things up on \($0)" } ?? "No notes: Stand will say when it does not know")
            : "Notes: \(notes.summary)\(big)"
        sourcesMessage = (problems + notes.leftOut).first
    }

    private static func ago(_ date: Date?) -> String {
        guard let date else { return "never" }
        let seconds = Int(Date().timeIntervalSince(date))
        return seconds < 60 ? "just now" : seconds < 3600 ? "\(seconds / 60) min ago" : "\(seconds / 3600) h ago"
    }

    /// Asks for a folder and adds it to the places Stand looks things up.
    func addFolder() {
        guard let root else { return }
        NSApp.activate(ignoringOtherApps: true)
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = "Use This Folder"
        panel.message = "Stand will look things up in this folder: its documents, its code, whatever is kept there. It reads nothing outside it without being asked to."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try BrainSettings.add(source: BrainSettings.source(from: url.path, root: root), root: root)
            refreshSources(check: false)
        } catch {
            sourcesMessage = "\(error)"
        }
    }

    /// Adds a GitHub repository from whatever was pasted for it. Returns false, with the
    /// reason shown, when the text is not a repository address.
    @discardableResult
    func addRepository(_ text: String) -> Bool {
        guard let root else { return false }
        do {
            try BrainSettings.add(source: BrainSettings.source(from: text, root: root), root: root)
            checkingSources = false
            refreshSources(check: true)
            return true
        } catch {
            sourcesMessage = "\(error)"
            return false
        }
    }

    /// Adds a page from the browser, by its address, and reads it there. Returns false, with
    /// the reason shown, when the text is not the address of a page.
    @discardableResult
    func addPage(_ text: String) -> Bool {
        guard let root else { return false }
        do {
            let source = try PageCopies.source(from: text)
            try BrainSettings.add(source: source, root: root)
            // Read now, whatever is kept of it from before: its human has just asked for it.
            readPages(only: source["page"])
            return true
        } catch {
            sourcesMessage = "\(error)"
            return false
        }
    }

    /// Reads the pages among the sources through the browser and keeps what they say. It
    /// opens a window there, so it happens when its human asks and never by itself.
    func readPages(only address: String? = nil) {
        guard let root, !readingPages else { return }
        let pages = NotesSource.all(root: root, settings: BrainSettings.load(root: root)).sources.filter { source in
            guard let page = source.page else { return false }
            return address == nil || page.absoluteString == address
        }
        guard !pages.isEmpty else {
            refreshSources(check: false)
            return
        }
        readingPages = true
        for page in pages.compactMap(\.page) { pageProblems[page.absoluteString] = nil }
        refreshSources(check: false)
        Task {
            let problems = await PageReading.read(pages, root: root)
            for (address, why) in problems { pageProblems[address.absoluteString] = why }
            readingPages = false
            refreshSources(check: false)
        }
    }

    /// The panel's "Check now": the linked repositories are checked, and the pages read again.
    func checkSources() {
        refreshSources(check: true)
        readPages()
    }

    func removeSource(_ row: SourceRow) {
        guard let root, let index = row.index else { return }
        do {
            try BrainSettings.removeSource(at: index, root: root)
            refreshSources(check: false)
        } catch {
            sourcesMessage = "\(error)"
        }
    }

    // MARK: What the session reports

    private func apply(_ update: StandSession.Update) {
        switch update {
        case .state(let stand, let room, let floor):
            standSpeaking = stand
            roomSpeaking = room
            floorOpen = floor
        case .transcript(.stand, let text):
            standText = String((standText + text).suffix(220))
        case .transcript(.room, let text):
            roomText = String((roomText + text).suffix(140))
        case .interrupted:
            standText = ""
            avatarAudio.flush()
        case .carryOn:
            break
        case .lookingUp:
            lookingUp = true
        case .lookedUp:
            lookingUp = false
            brainBusy = nil
        case .brainBusy(let what):
            // Reading the notes is the ordinary case and needs no words of its own.
            brainBusy = what == "reading the notes" ? nil : what
        case .asking(let id, let what, let seconds):
            ask = Ask(id: id, what: what, until: Date().addingTimeInterval(seconds))
        case .asked(let id, _):
            if ask?.id == id { ask = nil }
        case .prompted(let text, let point):
            sheet = text.isEmpty ? sheet : text
            if let point { cue = point }
        case .askingHuman(let id, let question):
            questions.append(Question(id: id, text: question))
        case .humanAnswered(let id, let answer):
            questions.removeAll { $0.id == id }
            if let answer { passed.append(answer) }
        case .told(let text):
            passed.append(text)
        case .screen(let shown, let what):
            // How long it took and how it was looked at belong in the run's record, not in front of its human.
            let plain = what.replacingOccurrences(of: #", [0-9.]+ s, seen by [a-z ]+$"#, with: "", options: .regularExpression)
            screenSays = plain.hasPrefix("for section") ? (shown ? "On the screen " : "The screen did not change ") + plain : "The page " + plain
        case .watched(let what):
            watchSays = what
        case .earHeard:
            break // Stand stops and answers: that is what there is to see
        case .error(let text):
            message = text
        case .closed(let reason, let folder):
            avatarAudio.flush()
            clock?.invalidate()
            clock = nil
            audio?.stop()
            audio = nil
            if let folder, let summary = session?.summary {
                lastRun = folder
                let cost = summary["estimatedCostUsd"] as? Double ?? 0
                lastRunSummary = String(format: "Last run: %d:%02d, about $%.2f", elapsed / 60, elapsed % 60, cost)
            }
            if phase != .stopping { message = "The session ended: \(reason)" }
            addUpSpend()
            session = nil
            attempt = nil
            urlMeeting = false
            standSpeaking = false
            roomSpeaking = false
            lookingUp = false
            brainBusy = nil
            ask = nil
            questions = []
            reply = ""
            sheet = nil
            cue = nil
            screenSays = nil
            watchSays = nil
            // The window with the talk's pages stays up: its human may still be sharing it, and closes it.
            phase = .idle
        }
    }
}

extension SessionController {
    /// --probe launch: no permissions, audio devices, network or employee.
    static func checkLaunch() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: false)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = root.appendingPathComponent("brain.json")
        precondition(BrainSettings.file(root: root) == file, "Unset STAND_BRAIN")
        let config = Data(#"{"allowLaunchURL":true,"connectionMode":"synthetics","syntheticsHome":"/fixture","syntheticsKeyFile":"/fixture/key"}"#.utf8)
        try config.write(to: file)
        let c = SessionController(live: false, fixtureRoot: root)
        let attend = [URL(string: "stand://attend")!]
        let end = [URL(string: "stand://end")!]
        var mic: CheckedContinuation<Bool, Never>?
        var opened: CheckedContinuation<Void, Never>?
        var closes = 0
        c.permission = { await withCheckedContinuation { mic = $0 } }
        let realOpen = c.openMeeting
        c.openMeeting = { _, settings in
            precondition(settings.launchedByURL && settings.attending && settings.brief == "fresh")
            await withCheckedContinuation { opened = $0 }
            return { closes += 1 }
        }
        func until(_ done: () -> Bool) async throws {
            for _ in 0..<200 {
                if done() { return }
                try await Task.sleep(nanoseconds: 5_000_000)
            }
            throw StandError("Launch state timed out")
        }
        c.talk = "prepared.md"
        c.brief = "stale"
        c.handle(attend)
        precondition(c.phase == .idle)
        try Project.saveBrief("fresh", root: root)
        c.briefSave = DispatchWorkItem {}
        c.handle(attend)
        precondition(c.phase == .idle && c.brief == "stale")
        c.briefSave = nil
        c.briefSaveFailed = true
        c.handle(attend)
        precondition(c.phase == .idle && c.brief == "stale")
        c.briefSaveFailed = false
        let fakeOpen = c.openMeeting
        c.openMeeting = realOpen
        c.handle(attend)
        try await until { mic != nil }
        try Data("{}".utf8).write(to: file)
        mic!.resume(returning: true)
        mic = nil
        try await until { c.phase == .idle }
        precondition(c.message == "Stand URL launch is not enabled for an employee.")
        try config.write(to: file)
        c.openMeeting = fakeOpen
        for early in [true, false] {
            c.handle(attend)
            c.handle(attend)
            try await until { mic != nil }
            precondition(c.phase == .connecting && c.attending && c.brief == "fresh")
            if !early {
                mic!.resume(returning: true)
                mic = nil
                try await until { opened != nil }
            }
            try Data("{}".utf8).write(to: file)
            c.handle(end)
            precondition(c.phase == .connecting)
            try config.write(to: file)
            c.handle(end)
            c.handle(end)
            c.handle(attend)
            precondition(c.phase == .stopping)
            mic?.resume(returning: true)
            mic = nil
            opened?.resume()
            opened = nil
            try await until { c.phase == .idle }
            precondition(opened == nil && closes == (early ? 0 : 1))
            precondition(!c.attending && c.talk == "prepared.md")
        }
        let one = "stand-" + UUID().uuidString.lowercased()
        let two = "stand-" + UUID().uuidString.lowercased()
        let directory = URL(fileURLWithPath: "/private/tmp").appendingPathComponent(UUID().uuidString)
        func send(_ action: String, _ id: String) -> String {
            c.receive(SessionRequest(Data(#"{"action":"\#(action)","home":"/fixture","meeting":"\#(id)"}"#.utf8))!, directory: directory)
        }
        defer { try? FileManager.default.removeItem(at: directory) }
        c.listener = SessionListener(directory: directory) { [weak c] request in
            c!.receive(request, directory: directory)
        }
        precondition(c.listener != nil)
        precondition(SessionListener(directory: directory) { _ in "unexpected" } == nil)
        let path = directory.appendingPathComponent("control.sock").path
        var info = stat()
        precondition(lstat(path, &info) == 0 && info.st_mode == S_IFSOCK | 0o600)
        let reply = try await Task.detached {
            let client = socket(AF_UNIX, SOCK_STREAM, 0)
            guard client >= 0 else { throw StandError("socket failed") }
            defer { close(client) }
            var address = sockaddr_un()
            address.sun_family = sa_family_t(AF_UNIX)
            address.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
            withUnsafeMutableBytes(of: &address.sun_path) { $0.copyBytes(from: Array(path.utf8) + [UInt8(0)]) }
            let connected = withUnsafePointer(to: &address) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(client, $0, socklen_t($0.pointee.sa_len)) }
            }
            let body = #"{"action":"attend","home":"/fixture","meeting":"\#(one)"}"#
            var descriptor = pollfd(fd: client, events: Int16(POLLIN), revents: 0)
            guard connected == 0, body.withCString({ write(client, $0, body.utf8.count) }) == body.utf8.count,
                  shutdown(client, SHUT_WR) == 0, poll(&descriptor, 1, 2000) > 0 else {
                throw StandError("IPC request failed")
            }
            var buffer = [UInt8](repeating: 0, count: 64)
            let count = read(client, &buffer, 64)
            return String(decoding: buffer.prefix(max(count, 0)), as: UTF8.self)
        }.value
        precondition(reply == "accepted\n")
        precondition(send("attend", one) == "reused")
        precondition(send("attend", "stand-" + UUID().uuidString.lowercased()) == "busy")
        try await until { mic != nil }
        precondition(send("end", "stand-" + UUID().uuidString.lowercased()) == "mismatch")
        precondition(c.phase == .connecting && send("end", one) == "accepted")
        precondition(c.phase == .stopping)
        mic!.resume(returning: true)
        mic = nil
        try await until { c.phase == .idle }
        precondition(send("attend", one) == "reused")
        c.openMeeting = { session, settings in
            precondition(settings.request?.meeting == two)
            return try await fakeOpen(session, settings)
        }
        precondition(send("attend", two) == "accepted")
        try await until { mic != nil }
        mic!.resume(returning: true)
        mic = nil
        try await until { opened != nil }
        precondition(send("end", one) == "mismatch" && c.phase == .connecting)
        c.stop()
        opened!.resume()
        opened = nil
        try await until { c.phase == .idle }
        precondition(closes == 2)
        c.start()
        precondition(send("end", two) == "mismatch" && c.phase == .connecting)
        try await until { mic != nil }
        precondition(!c.attending)
        mic!.resume(returning: false)
        try await until { c.phase == .idle }
        print("PASS  URL brief, Attend, repeated requests and cancellation before audio")
    }
}
