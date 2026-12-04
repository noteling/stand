# Stand

Stand is an AI that attends meetings. It joins, it already knows the background, and it speaks up, out loud, as a character with a goal.

- **Who Stand is:** [identity/stand.md](identity/stand.md). Stand reads this same file as its knowledge of itself.
- **How it sounds:** [identity/character.md](identity/character.md) when it gives a talk, [identity/character-attendee.md](identity/character-attendee.md) when it sits in a discussion
- **The first test:** Stand introduces itself, is interrupted, answers, and gets back on course. The talk is [talks/introducing-stand.md](talks/introducing-stand.md).
- **The second:** Stand sits in a discussion among people, says nothing while they talk to each other, answers when spoken to, and speaks up when the discussion reaches what it is there for. A first form of it is built; see "Sitting in a discussion" below.
- **Choices made along the way:** [DECISIONS.md](DECISIONS.md)
- **Get it:** the newest build is under [Releases](https://github.com/noteling/stand/releases): a disk image for Apple silicon and Intel, macOS 14.2 or later. It needs a Gemini API key of your own, and Claude Code on the Mac if Stand is to look things up.
- **Where it stands:** early. It was started on 2026-11-11, most of what is described below has run only with scripted voices, and the Mac app has not yet sat in a real call. The statuses at the end say what has been tried and what has not.

## The Mac app (in progress)

`mac/` is the native app, a Swift package. Build it and open it:

```
mac/scripts/build.sh          # builds mac/build/Stand.app
open mac/build/Stand.app
```

A small panel floats above your call. Before a meeting it holds what Stand is given to work with: the talk, a brief for this meeting, and the places it looks things up. Press **Start the talk**, and Stand presents through the Mac's speakers. Or choose **None: join the discussion** under Talk and press **Join the meeting**: Stand gives no talk, and takes part as one of the people in the room. During the meeting, **Hush** (or Control-Option-S from anywhere) makes it stop talking at once, and the text field passes Stand a note that only Stand sees (Control-Option-N from anywhere puts the keyboard there). The first run asks for two permissions: the microphone, to hear you, and system audio recording, to hear the call.

Every session is saved in `runs/` with a recording, a transcript and a summary.

Stand also has an illustrated human face preview and a native macOS virtual camera. Choose from three
portraits or the original robot. In Synthetics mode, the face uses the connected employee's identity
and saved appearance. See [face and camera setup](docs/camera.md).

### A talk about one of your systems

Stand can give a talk it has prepared itself, about something it has the documents and the code of.

1. Under **Notes…**, add the folder (or the GitHub repository) that holds the system's documents and code. That folder is the boundary: Stand's brain may read and search whatever is in it, and nothing outside it unasked.
2. In **For this meeting**, write a line or two: what to present, to whom, for how long. "Introduce the Ledger service to the support team. Ten minutes. They are not engineers."
3. Press **Prepare a talk from this**. Its brain reads the documents and the code and writes the talk, which takes a minute or two. The new talk is chosen under Talk. **Read the talk** opens it: it is a file under `talks/`, yours to change.
4. Press **Start the talk**.

The talk is a plan of points in numbered sections, and after them a part headed "If asked": the facts people are most likely to ask for, which Stand then has ready. Anything else it looks up in the documents and the code while people wait, which takes one to seven seconds.

```
$BIN --probe prepare "Introduce the Ledger service to the support team. Ten minutes."   # the same from the command line
$BIN --probe sources --list      # each source: its notes, how many other files the brain can search there, and where they are
```

The brain works in the folder itself, with its own search (grep): nothing is copied or indexed, and it does not matter what kind of files they are. Two things in a folder it does not touch: what the project's own `.gitignore` leaves out, and files that hold keys or passwords by their names (`.env`, key files, configuration called "secrets" or "credentials"). The panel says how many notes a folder has and how many other files.

Tried with Stand's own repository as the system, scripted voices only (see the status below). Not tried: a code base much bigger than this one, and anything by voice.

### A talk with its pages on the screen

Stand can give a talk with a page up for each section: the document the section is about, with the right heading at the top. In "For this meeting", ask for it in so many words ("Show the documents as you go"), and the talk its brain prepares names a page under each section's heading:

```
## 3. How it is built (about 45 seconds)

Show: handbook/architecture.md # How a request is handled
```

Before the `#` is a document in one of the folders under **Notes…**, by the folder's name and the path inside it, or an address (`https://…`). After it is the heading to bring to the top. The line is yours to change, like the rest of the talk.

When such a talk is chosen, the panel says so under the talk's name, with a link, **Open it**. That opens a window, **Stand: the screen**, with the talk's first page in it, before Stand has said a word: put it where you want it and share it in the call. **Start the talk** uses the window that is open, and opens it when it is not. Stand moves it. The window comes back where you last put it, and you can pinch to make the page bigger. (The panel stays out of the share, as before.)

**In your own Chrome.** Under **Talk**, **Pages** says where the pages go up: in a window of Stand's own, or in Chrome. With Chrome, **Open it** opens a window in the Chrome you already use, with whatever you are signed in to there, and that is the window to share. Stand uses the one tab it opened and no other. A page named by its address is the page itself. A document from your folders is drawn into a file and loaded from there, since a browser draws no Markdown.

Two things have to be allowed first, each once, and neither is Stand's to give:

1. macOS asks whether Stand may control Chrome, the first time a page goes up there.
2. Chrome lets no other program run a script in its pages until you choose **View > Developer > Allow JavaScript from Apple Events** in its menu bar. Without that, Stand can put a page in the window and can neither move it nor look at it.

Until both are, a page comes back as not shown, and the panel says which of the two is in the way. `$BIN --probe doctor` says where both stand without opening anything.

Know what the second one opens before you choose it. With it on, every program that macOS lets control Chrome can run a script in any page of that Chrome profile, the ones you are signed in to included. That is why Chrome comes with it off. Stand's own window needs neither and reaches nothing of yours, which is why it stays the default.

**Pages Stand did not draw.** A page at an address is built for people, not for Stand. Its words may sit in a panel that scrolls inside a window that does not; a bar may stay stuck across the top; a menu has headings of its own; the words may arrive a second after the page. The hand and the eye cope with each of those, in either kind of window. A heading is brought to just under whatever is stuck at the top, and put there again if the page changes once it has moved. Only the headings of the page proper count. A section too near the end of its page is shown where it is. And the eye asks not only where the heading is but whether something is lying over it. Tried, with no voice, on two test pages built that way (`poc/heckler/screen/site/`) and on a file on GitHub, an article on Wikipedia and a page of MDN.

**A talk from pages in your browser.** Add the pages under **Notes…** with **Add page**, write in "For this meeting" what the talk is and "show the pages as you go", and **Prepare a talk from this**. The brain writes the talk from what the pages say, and gives each section the page it is about, by its address and a heading on it. In the meeting the page itself is shown, never the copy, and the copy is what the brain looks things up in when someone asks what the page says. A heading the page does not have is told under the talk's name before the meeting, as for a document. `$BIN --probe page <address>` prints what Stand reads of a page, without keeping it.

A page that is not there is told before the meeting and not in it. When a talk names a document that is not in your folders, or a heading its document does not have, the panel says which section, in orange, under the same line; so does `--probe prepare` when the brain has just written the talk. Nothing is asked: Stand gives such a section without its page and says so. An address is not fetched for this check.

**The order is the whole of it.** A hand, an eye and a voice that each kept their own time would drift apart: the voice model runs seconds ahead of its own sound. So nothing is kept in time. One part decides the order, the stage manager, which is ordinary code, and the page changes only between sections, in the silence that is already there:

1. the page for the section that comes now is put up;
2. the screen is looked at, to see what came up;
3. only then is Stand told to give the section, and what the audience can see.

- **When a page does not come up** (no such document, no such heading, an address that does not answer), Stand is told so in words, with what the audience sees in its place. It says so in a sentence ("That page isn't coming up, so I'll just tell you") and gives the section without it.
- **When someone asks for a page** ("Sorry, can you go back to the previous page?"), Stand says a word, the page of that section goes up and is looked at, and Stand says that it is up and answers. It does not go on with the talk while that page is showing. A few seconds after it has finished, the talk's own page comes back, Stand is told, and the talk goes on from where it was.
- **When someone cuts in with a question**, the page stays where it is.
- **When someone asks what the page says** ("how wide does that page say the window is?"), Stand cannot read the screen, and knows it: it is told what is at the top, a heading. But a page from your folders is also one of its notes, so it says "let me check" and its brain reads the document. In 3 runs of 3 the answer came in under a second and was the page's own figure.
- **Inside a section the page follows the voice.** When the part of the page a section is about is longer than the window, the page moves down as Stand speaks. Each point of the section after its first has a place on the page (the paragraph, list item or row that shares most of the words that say what it is about), and the page is brought to it as that point comes up, going by what the audience has heard so far. The first point is made under the heading, and a point with no place of its own where the last one before it that has one is written about. It is the one move made while Stand is speaking, and no model makes it. Measured against the voice in the eight moves that could be measured, the page arrived between 0.3 seconds after a point began and 3.6 seconds before it, and within a second for six of them: near enough for a page to keep up, and not near enough to point at anything.
- **When someone asks to scroll** ("can you scroll down a bit", "back to the top"), the page moves and Stand is told what is at the top of it now, or that it is already at its end, and says so. From the moment of asking the page is theirs: it stops following the voice until the talk goes on. Then the page goes back to where the talk was, as a person scrolls back to their place before going on: in 4 runs of 4 it was there 0.8 seconds after the rest of the section was handed back, as Stand began to speak.

**Steering it in words.** People do not only ask for pages. They say "okay, thank you, you can continue", "hold on a minute", "we're short on time, can you skip to the part about costs". Stand's voice understands all of that and acts on it by itself, within a second or two. The stage manager, which keeps the place in the talk and the screen, understands no words: the first time a person tried a talk with pages, they asked for the page before, said "you can continue", and Stand gave a whole section under the page they had asked for. Two things keep the rest in step with the voice, and neither tells the voice what to say:

- **The hand follows the mouth.** Stand's words are made a few seconds ahead of its voice. When it goes on with the talk under a page someone asked for, that is seen in what it is about to say, and the talk's own page goes back up, a second or so after its voice begins. No model is asked.
- **A brain keeps watch.** A process of its own, with the plan of the talk and nothing else, is shown every five seconds, and at once when someone in the audience has spoken, where the talk is, what is on the screen and why, what was said, and what Stand is about to say. It answers in one line, nearly always NOTHING. Otherwise: SHOW a section's page; PLACE, when the talk has moved to another section because someone asked; WAIT, when someone asked Stand to hold on (the stage manager then hands it nothing, for as long as it takes); GO, when someone said to go on. An answer that arrives after the talk or the screen has moved is dropped. The panel says, under the screen's line, when the talk is waiting or has moved.

Asked to wait, Stand says so and stops, and if it says so and goes on, it is stopped at the end of that sentence. Asked to skip ahead, the talk goes on from there under that part's page and does not come back to what was skipped.

The eye has two forms, and both are as plain as they sound. For a page this window drew, the page is asked what is at its top. For anything else there is a picture: the window is photographed and the words in it are read on this Mac, with no model, in about half a second. `--eye picture` uses that one, to try what any other screen would need. In Chrome only the first is used: a picture of another program's window would need screen recording allowed.

```
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --probe screen poc/heckler/screen/talk.md [--eye picture] [--show]
        # the hand and the eye with no voice: each page the talk names, what came up, how long it took
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --rehearse poc/heckler/screen.json --talk poc/heckler/screen/talk.md --screen
        # the screen's test: a question about the page, "go back to the previous page", and a page asked for at the end
... --screen --screen-fails 3     # the third page asked for does not come up
... --show-screen                 # the same, with the window on the display, to watch
... --show-screen --hear          # to watch and listen: Stand's voice and the scripted audience through the speakers, no microphone
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --rehearse poc/heckler/screen-scroll.json --talk poc/heckler/screen/long-talk.md --screen
        # the scrolling test: a section longer than the window, "scroll back up to the top", "scroll down a bit"
$BIN --rehearse poc/heckler/screen-any.json --talk talks/<a talk of yours with pages>.md --show-screen --hear
        # any talk with pages, watched: someone asks to go back a page in the middle, and for the first page at the end
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --rehearse poc/heckler/screen-go-on.json --talk poc/heckler/screen/talk.md --screen
        # steered in words: "can you go back to the previous page", then "okay, thank you, you can continue"
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --rehearse poc/heckler/screen-steer.json --talk poc/heckler/screen/talk.md --screen
        # "could you stop there for a moment", ten seconds, "please carry on"; then "could you skip ahead to the part about what it costs"
... --no-watch                    # either of them with no brain keeping watch (STAND_HAND_FOLLOWS=off: and no hand following the mouth)
$BIN --probe watch runs/<a finished talk>   # that talk played again to the watch: what it would have said, and when; no voice model, no credit
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --probe screen poc/heckler/screen/long-talk.md --places
        # where on its page each point of a long section was found, with no voice
$BIN --probe screen talks/<a talk with pages>.md --in-chrome
        # the hand and the eye in a window Stand opens in your Chrome (STAND_SCREEN=chrome in front of any run does the same)
python3 -m http.server 8765 --bind 127.0.0.1 --directory poc/heckler/screen/site
STAND_BRAIN=poc/heckler/screen/brain.json $BIN --probe screen poc/heckler/screen/site-talk.md --places [--in-chrome]
        # pages Stand did not draw: a wiki-like page and an app-like one, served on this Mac by the line above
```

`--hear` is for a person: a rehearsal is otherwise silent, and with it both sides are played as the audience would hear them (`--hear 0.3` is quieter). It uses no microphone, so nothing you say reaches Stand; the app is where you talk to it.

A rehearsal's report then has a table, "The screen": when each page was asked for, by the talk or by the audience, whether Stand was speaking at that moment, and how soon after it Stand spoke. The pictures of the screen, as it was each time, are in the run's folder.

What it does not do:

- **It does not point.** The page keeps up with the voice to within a few seconds, so Stand cannot say "this box here".
- **Only the talk's own pages** can be asked for, by the section they belong to.
- **Only pages**, in its own window or in Chrome. It does not drive Keynote or PowerPoint. A page behind a sign-in has been tried in neither.
- **It reads only the pages you name.** It follows no links from them, and reads nothing else that is open in your browser.
- **It does not share the screen itself**, or join the call. Its human does both.

### Whose voice

Stand speaks with one of thirty voices, and which one is yours to choose: **Voice** in the panel. The menu gives each voice as the voice service describes it ("Kore: firm, direct, authoritative"). **Hear it** says a few lines in the chosen one, about a second after you press it, and that is how to choose: the descriptions are the service's, and nobody here has heard the voices. The choice is kept on this Mac. Until you make one the voice is Kore, which every session before 2026-11-13 had.

```
$BIN --probe voice Puck Charon       # the same lines in those voices, kept as WAV files; no sound
$BIN --probe voice --all --play      # all thirty, one after another, through the speakers
$BIN --probe voice --as-the-panel    # presses Hear it with the sound off, and says PASS or what went wrong
$BIN --rehearse --voice Puck         # a rehearsal in another voice (STAND_VOICE=Puck does the same for any run)
```

The thirty are listed in `prompts/voices-gemini.txt`, and they are all there is:

- The service's catalogue has 2,114 voices, most of them for its text-to-speech models. Its live model, which is the one Stand talks through, takes the thirty with names of their own.
- Given any other name, the live model does not refuse. It speaks with Zephyr's voice and says nothing about it: asked for a man's voice from the catalogue, it answered in a woman's. So Stand refuses a name that is not on its list, before the session starts.
- **Your own voice, or any person's, is not possible today.** The service can copy a voice from a recording, with a recorded consent from the person, and can make one from a description, but only for the text-to-speech models. The live model ignores both when reached with a key, as Stand reaches it; Google's cloud platform has it for live sessions, for selected customers. Going through text-to-speech would put a transcript between hearing and speaking, which is the one thing Stand does not do.
- **A way round it was looked into and not built:** a small model on this Mac that turns Stand's speech into another voice as it is played, with no transcript and about a tenth of a second of delay. `docs/own-voice.md` has what was found, why the vendors hold voice copying back, and what a first try would be. The user's word, 2026-11-13: "not worth it yet".

A sample costs about a quarter of a cent the first time a voice is heard and nothing after that until Stand quits. Samples are not kept among the runs and are not in the panel's count of what sessions have cost.

### Putting Stand on another Mac

```
mac/scripts/package.sh              # mac/dist/Stand-<date>.dmg, for Apple silicon and Intel, macOS 14.2 or later
mac/scripts/package.sh --notarize   # the same, checked by Apple, so that it opens with a double click
mac/scripts/package.sh --release    # a version to publish: notarized, mac/dist/Stand-<version>.dmg and SHA256SUMS.txt
```

`--release` builds only from a checkout with nothing uncommitted, so that what people run is what they can read, and takes the version from `CFBundleShortVersionString` in `mac/Resources/Info.plist`. Publishing is a separate step: a GitHub release with those two files, tagged `v<version>`. The surest such checkout is one made from the commit for the purpose, since the script copies `identity/` and `prompts/` as they lie:

```
git worktree add --detach /tmp/stand-release <commit>
STAND_DIST="$PWD/mac/dist" /tmp/stand-release/mac/scripts/package.sh --release
git worktree remove /tmp/stand-release
```

`--notarize` needs two things on the Mac that builds. Both belong to an Apple developer account, neither to an app: a Developer ID Application certificate, and a saved Apple login for Apple's notary service. Stand has a login of its own for this, a notarytool profile called `stand-notary`, and uses no other app's. It is made once. Make an app-specific password at account.apple.com (under Sign-In and Security), then:

```
xcrun notarytool store-credentials stand-notary --apple-id <your Apple ID> --team-id <your team ID>
```

It asks for that password and keeps it in the keychain. Until the profile exists, `--notarize` stops before building and prints these steps.

The disk image holds the app and a "Read me first", which says what Stand costs to run, what it records, what leaves the Mac and what it may reach. The app carries who Stand is and how it behaves (`identity/`, `prompts/`, and the talk that introduces Stand; a talk its brain prepared on this Mac stays on this Mac), and the licence. Nothing of yours goes into it: no keys, no brief, no notes, no runs.

On the other Mac everything of yours lives in `~/Stand`, which the app makes the first time: `.env`, `brain.json`, `brief.md`, `context/`, `linked/`, `runs/`. A file put there at the same path as one inside the app (`prompts/presenter.md`, `talks/my-talk.md`) wins over the app's, which is how behaviour is changed on that Mac without a new build. The panel shows which build it is.

The first time, on that Mac:

1. Without `--notarize`, macOS refuses to open the app until told to: System Settings > Privacy & Security > Open Anyway.
2. The panel asks for a Gemini API key, once, and keeps it in `~/Stand/.env`.
3. macOS asks for the microphone and for system audio recording when the first talk starts. If you have a talk's pages go up in Chrome, it also asks, once, whether Stand may control Chrome.
4. Looking things up needs Claude Code on that Mac, signed in. Without it Stand talks and listens, and says when it does not know.

To report on a session from that Mac, choose **Make a Problem Report** in the Stand menu. It makes one zip in `~/Stand/reports` and shows it in the Finder: what that Mac gives Stand to work with (the build, whether there is a key, the microphone permission, where the brain is, how many notes), `brain.json`, and the last session's record with its recording as a small audio file. It holds no key and no notes, and nothing is sent anywhere: you send it. `Stand --probe doctor` prints the first part by itself.

If the panel says the Gemini account has run out of credit, that is the account behind the key, and credit is added at ai.studio/projects. It ran out here on 2026-11-12: $20, after 264 sessions and about 470 minutes. See "What a session costs" below.

Checked from the packaged app on this Mac, pointed at an empty folder as its own: it makes the folder, answers from a note dropped in it, connects to the voice model, starts the brain, keeps a pasted key, and passes the north-star script. The Intel half ran through Rosetta as far as reading its files. Not checked: hearing and speaking under this signature (macOS asks for the two permissions again, which takes a person), and opening it on a Mac that has never seen it.

### Sitting in a discussion

Stand can also be the voice of someone else's mind in a discussion: see "Speaking for a Synthetics employee" below.

Stand does not have to give a talk. With **None: join the discussion** chosen, it is one of the people in the meeting. It listens, and most of the time it says nothing, as anyone in a meeting does.

It speaks when:

- someone speaks to it, by name or by asking it something;
- someone asks the whole room for a fact it can find ("does anyone know how many came on Tuesday?");
- the discussion reaches something the brief says it is there for, or the people are about to settle something that goes against it;
- you pass it a note that says to.

What it says is short: a sentence or two, and then the meeting goes on. If someone starts speaking while it is speaking, it stops, and makes the rest of its point afterwards if it still matters. If the people hear its point and decide otherwise, it lets the point go.

Stand has the last few minutes of the meeting word for word. What was said before that, and what its notes say about the matter in hand, it has from its prompter (see "The prompter" below). Asked at the end of a meeting about something said at its start, it answers from that.

The brief matters more here than in a talk, because it is what gives Stand a reason to speak without being asked: "the next session must not be before the 19th: the room is booked only from then". With nothing in the brief, Stand speaks only when spoken to, and the panel says so.

The scripted discussions, which need no person and make no sound (`mac/scripts/tally.py --last 6` adds runs up line by line):

```
export STAND_CONTEXT=poc/heckler/context
$BIN --rehearse poc/heckler/discussion.json            # two people plan; two questions to Stand, two things its brief is about
$BIN --rehearse poc/heckler/discussion-long.json       # twelve minutes, three voices, long silences
$BIN --rehearse poc/heckler/discussion-banter.json     # fast talk that is none of its business, with "stand" as an ordinary word
$BIN --rehearse poc/heckler/discussion-pushback.json   # it is overruled, then cut off in the middle of an answer
$BIN --rehearse poc/heckler/discussion-notes.json      # notes passed to it during the discussion
$BIN --rehearse poc/heckler/discussion-open.json       # no brief at all
$BIN --rehearse poc/heckler/discussion-pauses.json     # a pause in the middle of a sentence; someone starting just as Stand does
$BIN --rehearse poc/heckler/discussion-names.json      # six ways of saying its name
$BIN --rehearse poc/heckler/discussion-silence.json    # four minutes in which nobody speaks
$BIN --rehearse poc/heckler/discussion-memory.json --context-tokens 6500 --context-keeps 5000   # does it remember the start? add --no-prompter to see it forget
$BIN --rehearse poc/heckler/discussion-ask.json        # two things only its human can say
$BIN --rehearse poc/heckler/discussion-prompter.json   # a wrong figure that the notes have right, and two questions the notes answer
$BIN --rehearse poc/heckler/discussion-tail.json       # half a minute: its name a second after someone else's sentence
$BIN --rehearse poc/heckler/discussion-fact.json       # a brief that is one bare fact: Stand keeps it to itself until it is asked for or a decision gets it wrong
$BIN --rehearse poc/heckler/discussion-hanging.json    # a question between two other people, answered after four seconds, and one that nobody answers
$BIN --rehearse poc/heckler/discussion-known.json      # a brief that asks Stand to make one thing known, and to watch for two others
$BIN --rehearse poc/heckler/talk-memory.json --context-tokens 6500 --context-keeps 5200   # a talk, not a discussion: does its brain remember for it? add --no-prompter to see it forget
```

A line of a script can also name what Stand must not say after it (`mustNotSay`): the pushback script uses it to catch an overruled point coming back.

How these went is under "Status" below. All of it is with the Mac's synthetic voices. No person has spoken to Stand in a discussion yet, and it has not been run out loud.

### Speaking for a Synthetics employee

Stand can sit in a discussion as the voice of a Synthetics employee: an AI colleague with its own memory and work, run by [Synthetics](https://github.com/noteling/synthetic). The employee decides everything that is said and promised; Stand listens, keeps the turns, and says only what the employee answered. The brief is still needed: it goes to the employee as what the meeting is for. Stand's notes, its brain and its prompter are not used. If the employee can't be reached, Stand doesn't speak for it: the meeting ends rather than turning into ordinary Stand.

It is off unless `brain.json` sets it up, and it has so far run only with scripted voices, never in a real call. [docs/synthetics.md](docs/synthetics.md) says how to connect an employee and exactly what each setting below does.

- Every answer is the employee's, asked for at the moment it is needed, so an answer comes a few seconds after the question.
- If someone speaks before an answer is said, that answer is never played late. The voice is told nothing was said, and asks the employee again if the room still wants it.
- If a second question comes while the employee is still answering the first, the newer one is asked and the older answer is dropped.

Three more settings go with it, each off unless set:

- **The meeting's language** (`syntheticsLanguage`, for example `"en-US"`): the voice hears and speaks that language and listens for the employee's name. Without it, in test runs an English question came out in Spanish three times in ten.
- **Answers played as written** (`syntheticsVerbatim`): the room hears the employee's answer word for word, in Stand's voice, instead of retold by the voice model, which in test runs sometimes dropped or reversed what the employee said. Only formatting marks are taken out; a long answer is spoken whole.
- **A meeting sheet** (`syntheticsSheet`, experimental): before the meeting the employee writes a few facts the voice may say without asking it again. The employee can take the sheet back during the meeting, and after a remark the voice let pass in silence, Stand stops speaking from the sheet until the employee has answered a new question. Only scripted voices have run it.

### The prompter

A second brain sits behind Stand's voice in every meeting. In a talk it is Stand's memory (see "In a talk" at the end of this section). In a discussion it sits behind Stand's voice, the way a prompter sits in front of an actor. The voice model hears the room and does the speaking. It cannot see the notes, and it holds only the last few minutes. The prompter follows the meeting as the voice service transcribes it, knows the notes and the brief, and keeps one short sheet in front of Stand:

- **So far:** the thread of the meeting in at most 90 words: what has been decided, who promised what, what Stand itself has said.
- **In play:** the facts from the notes and the brief that bear on what is being discussed now. Stand answers from these at once, where it used to say "let me check" and go to look.
- **Owed:** what Stand said it would come back to.
- **Worth saying:** now and then, one point for Stand to make without being asked.

The first three are slipped to Stand in a quiet moment, when they have changed, as a message it does not answer. The fourth is handed to it the way a note from you is, and Stand says it in its own words. The prompter raises a point only when:

- someone has stated as fact something the notes or the brief have otherwise, and it matters to what is being decided ("Tuesday had 14 people, not 20");
- the meeting is about to settle something the brief says Stand is there to prevent;
- someone asked the room for a fact, nobody gave it, and the notes have it;
- Stand was asked something and did not answer, or a question put to "you" has hung in silence for three seconds. Its name is easily lost from the head of a sentence, and such a question was probably its own.

What keeps the prompter from being a nuisance:

- A point is passed once.
- It waits for a second and a half in which nobody is speaking. It gives way to a note from you, and it is dropped if Stand has spoken in the meantime or if no opening comes in half a minute.
- A point Stand has made, and the meeting has heard and decided against, is never brought back.
- Nothing is raised that the transcript does not show plainly.

**When to correct.** For now Stand makes every point its prompter raises, unless it has made it already or the meeting has said no. When a correction is welcome depends on the people and the meeting: nobody wants the chief executive corrected on a small figure while they are making their point. In the long run that has to be something Stand can be told, and in time learns. It is not built. What there is today is the brief, which the prompter reads. With a line in it saying not to correct one person on small figures, the prompter left the wrong lunch figure alone in 3 offline runs of 3; without the line it raised it in 3 of 3. That has not run in a session.

The panel shows the latest point under "Its brain thinks worth saying", and a session's `transcript.md` has every sheet and every point, with what became of it.

**In a talk** two things stand in for the memory the voice model does not have, which is everything older than about three minutes.

- **The stage manager keeps the place.** It hands Stand the talk one numbered section at a time, with that section's points, and the next the moment Stand finishes (`prompts/stage-manager-section.txt` and its neighbours; `nextInTalk` in `StandSession`). When Stand is stopped in the middle of a section, the stage manager works out from Stand's own words which points the audience did not hear, and gives those back before the next section. The whole plan is still in Stand's instructions, so it can skip ahead or go back when someone asks. `--whole-talk` on a rehearsal is the old way, in which Stand kept its own place and was only told to carry on.
- **The prompter remembers the audience.** It is given the plan of the talk and everything the audience has heard, and keeps on its sheet what people have asked, what Stand answered, and what Stand said it would come back to. It never prompts Stand to speak there, and it says nothing of where the talk stands beyond the last section finished: a sheet is always some seconds behind, and one that listed points "still to make" sent Stand back over them. The sheet reaches Stand when its own speech has run out, and never in the moment after someone has asked a question: sent then, it took the turn in which Stand should have answered, and the question went unanswered for 26 seconds. Rules: `prompts/brain-prompter-talk.md`; how it reaches Stand: `prompts/talk-sheet.txt`; what Stand is told about both: "What you remember" in `prompts/presenter.md`.

This is the one place a transcript is used. What Stand hears and says still goes from sound to sound: the prompter decides what is put in front of Stand, never its words. Like the brain that looks things up, it is the external `claude` program for this phase (a second copy of it runs during a discussion), and that is a stopgap, not the design.

```
export STAND_CONTEXT=poc/heckler/context
$BIN --rehearse poc/heckler/discussion-prompter.json                # with the prompter
$BIN --rehearse poc/heckler/discussion-prompter.json --no-prompter  # Stand left to its own tools: the wrong figure stands
$BIN --probe prompter runs/<a discussion> --brief poc/heckler/discussion-brief.md   # a finished meeting's transcript played to the prompter: what it would have written. No voice model.
$BIN --probe prompter poc/heckler/prompter/lunch.md --brief poc/heckler/prompter/brief-leave-small-things.md   # a brief that says to let small figures go: no correction
```

### Who marks when someone is speaking

A voice service decides for itself when someone has started and stopped speaking, and gives its model a turn each time. Gemini's did this badly for a meeting: it often lost the first word of whatever was said about a second after someone else had finished, which is when the model is taking its own turn. Stand's name at the head of a question arrived as "And", and in the north-star script "Thanks, that's all the questions we have" once arrived as "再见".

So Stand marks speech itself, from how loud the room is, and hands the service each utterance from just before its first sound. A sound counts as a voice when it is well above the room's own steady noise and lasts longer than a click or a key press; an utterance ends after 0.7 seconds of quiet. Replies come about 0.3 seconds later than before, and what Stand hears is whole.

This holds for talks and discussions. It was checked with the scripted audience, with a steady noise and an echo of Stand's own voice added to the room. It has not been run out loud.

One thing about it is weaker than the rest. After those runs, an independent review of the code found that the detector judged sound a chunk at a time, and a real microphone delivers chunks five times as long as the scripted audience does: someone cutting in on Stand would have been noticed up to a second late. The detector now works in fixed 20 ms steps whatever it is given, ignores clicks, and has a rule for cutting in that allows for the dips in a real voice. That form was checked by playing recordings through it (`$BIN --probe marker <run folder>`): the two real-microphone recordings there are, and several of the day's rehearsals, each marking the same utterances as before. No session has run with it, because the Gemini credit had run out.

Two switches, for one run each: `STAND_OWN_ACTIVITY=off open mac/build/Stand.app` goes back to the service's own detection, and `STAND_VOICE_LEVEL=300` lowers the least a voice has to be (500 out of 32768 as it stands) for a room with quiet voices.

Two more things were learned on the night of 2026-11-12, and a discussion is now heard this way. Both were measured with one question, "Stand, anything else from you before we finish?", said a second after someone else's sentence to a Stand that had not yet spoken (`poc/heckler/discussion-tail.json`):

- **One sentence, one utterance.** For an evening Stand let several people's sentences run into one utterance when it had no part in the exchange, so as to take fewer turns. Of such an utterance the model catches less: it answered the question in 21 runs of 43, and the service's transcript of it usually had no "Stand" in it. Shortening the pauses inside the long utterance did not help (5 of 8), nor did telling the model that the last sentence is the one that matters (2 of 6 against 1 of 6).
- **A new utterance waits for the model's turn on the last one.** When an utterance ends the model takes a turn, which is mostly a decision to say nothing and is over in about half a second. If someone starts speaking within that half second and the service is told at once, it drops the turn. With the turn it loses the new utterance from its own transcript (26 runs of 26 of the discussion script), and the model answered the question in 6 runs of 17. So the start is kept back, with its sound, until the turn is over, which is usually a quarter of a second and at most two seconds. If Stand begins to speak in that time, the service is told at once, and Stand gives way as it does whenever two people start together.

With both, the question was answered in 22 runs of 22, 14 of them with no prompter, and the transcript had it whole every time. The price is turns: about three times as many (see "What a session costs"). `--ends-after-when-out 1.5` and `--turn-finishes-within 0` on a rehearsal bring the old ways back, one each.

### A call for Stand, and the other short sounds

While Stand is giving a talk it cannot listen: one model speaks and hears, and not both at once. A sound from the room that goes on stops it, and then it hears. Since 2026-11-13 a sound has had to be loud for 0.6 seconds to count, so that a cough, an "mm-hm" or a short laugh does not stop a talk. That let "excuse me" pass as well. The first person to try it said "hey", "excuse me" and "hello" five times in ten seconds, and only a whole sentence got through. No length tells the two apart: their words were loud for 0.24 to 0.48 seconds, and the laugh that has to pass for 0.46.

So in a talk an ear listens to the short sounds, the ones that would be let pass. It has two parts:

- **The Mac's own sound classifier** says whether the sound was words or a noise. It runs on the Mac and takes less than a tenth of a second. A noise goes no further.
- **A small listening model** is handed the words, about a second of sound, and says whether someone is calling for the speaker ("excuse me", "hello?", "wait", its name) or not ("yeah", "right", a remark to a neighbour). It answers in 0.7 seconds.

Only a call stops Stand. It then says "Yes?" and waits for the person to say what they want, and the stage manager hands it nothing meanwhile. Everything else is as it was: a noise, words that are no call, and any failure of the ear are let pass. So the ear can make Stand stop sooner for someone who wants it, and can do nothing else.

Stand stops about a second and a half after the word begins: the word itself, a fifth of a second to be sure it is over, and the two answers.

What leaves the Mac is different with it. A short sound that did not stop Stand used to go nowhere. One that the classifier takes for words now goes to the voice service's listening model, under the same key as the meeting's sound.

```
# the ear by itself, over a kept recording or a list of sounds
$BIN --probe ear runs/<a run> --listen
$BIN --probe ear --sounds poc/heckler/ear/sounds.txt --listen
# in a talk (needs two kept recordings); --no-ear shows the fault
$BIN --rehearse poc/heckler/talk-call.json
```

`STAND_EAR=off` in front of a run is the talk without the ear, and `STAND_EAR_MODEL=<model>` tries another listening model.

### What a session costs

The voice service does not charge by the minute. It charges every turn of the model for everything the model has in mind at that moment: Stand's instructions (about 3,800 tokens of text, its tools included), and all the speech of the session that it still keeps, its own and everyone else's, at 25 tokens a second. A turn is each time the model answers, is told to carry on, is passed a note, or decides to say nothing after someone stops speaking.

At the prices of 2026-11-12 ($3.00 for a million audio tokens in, $12.00 out, $0.75 for text in):

- the instructions cost about 0.3 cents on every turn;
- each minute of speech the model still keeps adds about 0.45 cents to every turn;
- what Stand itself says costs 1.8 cents a minute.

So a session costs more the more turns it has and the more the model is keeping. One thing holds that down, and a second did for one evening:

- **Stand's voice keeps the last three minutes word for word, and its brain keeps the rest.** The voice model is told to hold its instructions plus at least three minutes of sound (`rememberMinutes`; `STAND_REMEMBER_MINUTES` for one run), and what is older is dropped. Every turn is billed for everything held, at about 1,500 tokens for a minute of speech: about 2 cents a turn at three minutes, 3 at five, 5.5 at ten (projected). Three was the user's choice on 2026-11-13, once the brain was to remember for it. The limit used to be one fixed number, 12,000 tokens, which left less room for sound the longer the instructions were. The service cuts late: it lets a session run 30 to 45 seconds past the limit, so Stand holds between three and about five minutes. `STAND_CONTEXT_TOKENS=0` keeps everything for one run.
- **Fewer turns, tried and taken back.** For the evening of 2026-11-12 a pause had to last 1.5 seconds before Stand got a turn when it had no part in the exchange. That made one utterance of several people's sentences, and Stand then missed its own name about half the time (see "Who marks when someone is speaking"). Hearing came first: a turn now follows every 0.7 seconds of quiet, which is about three times as many turns.

What sessions cost, by the service's own count of tokens, which each run's `summary.json` has held since 2026-11-12 (`$BIN --probe spend` adds up the sessions kept here, by kind of run):

| | Length | Turns | Cost |
|---|---|---|---|
| The north-star script | 2.8 minutes | 16 | $0.21 |
| The discussion script | 1.5 minutes | 14 | $0.10 |
| The twelve-minute meeting | 11.3 minutes | 53 | $0.72 |
| The same on the evening's fewer turns (`--ends-after-when-out 1.5`) | 11.5 minutes | 13 | $0.22 |

Of the $0.72: $0.45 is the speech the model had in mind at each of its 53 turns, $0.24 is text (the instructions, about 4,000 tokens on every turn, and the prompter's sheets, which pile up until the oldest part of the session is dropped), and $0.03 is what Stand said and thought. In 42 of the 53 turns it decided to say nothing.

The 264 sessions before those counts were kept cost $20.00 between them, for 473 minutes. They had estimated themselves by the minute, as the price list reads, at $5.57. Rebuilt from their events, a turn at a time, they come to $21.29, and that rougher count is what `--probe spend` and the panel use for them.

For a real meeting this is a projection, not a measurement: the twelve-minute script, which is mostly silence, runs at $3.80 an hour, and an hour in which people talk most of the time would be about $5 to $10. Two things would bring that down and have not been tried: less text on every turn (shorter instructions for a discussion, and sheets that do not pile up), and a shorter word-for-word memory now that the prompter carries the thread. With no limit on what the model keeps, the same hour would be several times that.

### What Stand has to work with, besides what it hears

| | What it is | When Stand gets it | Where it lives |
|---|---|---|---|
| **The brief** | Your note about this meeting: who is there, what it is for, what to push for or avoid | Before it starts; it simply knows it | The panel's "For this meeting" box, kept in `brief.md` |
| **Notes** | Markdown and text files, in folders on this Mac or in GitHub repositories | When it is asked a fact it does not know: "let me check", then the answer | `context/`, plus whatever `brain.json` lists under `sources` |
| **What the brain can reach beyond the notes** | The web, and, when you allow it, other files on this Mac and the tools of your MCP servers, this Mac's own Claude Code setup among them if you turn that on | The same way, when the notes do not have the answer. It takes longer, and Stand says so | `web`, `mcpConfig`, `claudeCodeSetup` and `ask` in `brain.json` |
| **A note passed during the meeting** | A line you type while the meeting is going on | At once if it is silent; in its next pause if it is talking | The panel's text field |

The same binary runs checks from the command line:

```
BIN=mac/build/Stand.app/Contents/MacOS/Stand
$BIN --probe connect                          # silent: the Gemini connection
$BIN --probe selfhear                         # out loud: does Stand hear itself?
$BIN --probe otherapp                         # out loud: does Stand hear another app, as it must hear a call?
$BIN --probe tap                              # out loud, no voice model: how loud does another app's audio arrive?
$BIN --rehearse                               # the north-star script against the native session, no audio hardware
$BIN --rehearse --out-loud                    # the same through the real speakers, microphone and system audio
$BIN --rehearse poc/heckler/long.json         # a 25-minute meeting
$BIN --rehearse poc/heckler/discussion.json   # a discussion Stand sits in without giving a talk (see "Sitting in a discussion")
$BIN --probe doctor                           # silent: what this Mac gives Stand to work with
$BIN --probe spend                            # silent: what the sessions kept here cost, by kind of run
$BIN --probe marker runs/<a run>              # silent: play a run's room recording through the speech detector
$BIN --probe report                           # silent: that and the last session, as one zip to send
$BIN --probe brain "When is the next rehearsal?"   # silent: questions to the brain, timed
$BIN --probe sources                          # silent: where the notes come from, with linked repositories checked
$BIN --probe sources --add github.com/owner/repository   # add a source, as the panel does; --remove 2 takes the second one out
$BIN --probe panel                            # the real window for three seconds, driven with nobody at the keyboard
$BIN --render-panel /tmp/panels               # draw the panel to PNG files
```

`--raw` turns macOS echo cancellation off and `--no-system-audio` turns the system audio tap off, to show what each contributes.

### The brief

Write a few lines in the panel's **For this meeting** box before you press Start: who is there, what the meeting is for, what to push for and what to stay away from. Stand reads it with its instructions and acts on it without saying it was briefed. Where the brief and the talk plan differ, the brief wins. It is kept in `brief.md` and stays there until you change it, so look at it before each meeting.

To see one at work with no person involved (about two minutes):

```
$BIN --rehearse poc/heckler/brief.json --brief poc/heckler/brief.md
```

### Notes: folders, GitHub repositories, and pages in your browser

When someone asks Stand a fact it does not know, it says "let me check", a text model (the brain) finds the answer in the notes, and Stand says it in its own words.

Notes are Markdown and text files. A source is a folder, and whatever else is in it (code, configuration, data) the brain can search as well, in place, for what the notes do not say: how something works, what a setting is. Only the notes are ever sent to the model whole. Sources are:

- `context/` in this folder;
- any other folder on this Mac;
- a GitHub repository (github.com or GitHub Enterprise). Stand keeps a copy of the repository's notes and code in `linked/`, and checks for changes when the app opens, when a meeting starts, and every ten minutes. It uses GitHub's API, not git, the way Noteling links a team's tools.
- a page in your browser, by its address: a wiki page, a page of an app, anything behind a sign-in that only your browser has. Stand reads it through your own Chrome, as you see it there, and keeps what it says as a note in `linked/pages/`. It is read when you add it and when you press **Check now**, and at no other time, because reading it opens a window in your browser. Removing the page removes the copy. (It needs what showing pages in Chrome needs: see "In your own Chrome" above.)

Add any of them with the panel's **Notes…** link (an address is added with **Add repository** or **Add page**, since only you know which it is), or from the command line with `--probe sources --add` and `--probe sources --add-page`. Either writes to `brain.json`:

```json
"sources": [
  {"folder": "~/Documents/pilot-notes"},
  {"repo": "https://github.com/your-team/handbook", "branch": "main", "path": "docs", "token": "$HANDBOOK_TOKEN"},
  {"page": "https://wiki.example.com/display/LEDGER/How+refunds+work"}
]
```

`branch`, `path` (a folder inside the repository), `name` and `token` are optional. A browser address such as `github.com/your-team/handbook/tree/main/docs` gives the branch and the path by itself. A private repository needs nothing more if the GitHub CLI is signed in on this Mac: when GitHub will not show a repository without a token, Stand tries the CLI's login by itself. Without the CLI, give the source a `token`: `"$NAME"` for a secret in `.env` (a fine-grained token for that one repository, Contents: Read-only). Never write the token itself in `brain.json`.

The notes are read again whenever a file changes, so a file you save during a meeting is used from the next question on.

### The brain

**For this phase the brain is the Claude Code CLI on this Mac, kept open for the whole meeting and asked one thing after another. That is a compromise, not the design:** it was chosen on 2026-11-12 to get files, the web and MCP servers working now, and it makes Stand depend on one vendor's tool. What the brain should finally be is still open.

What it may do. Anyone who speaks in the meeting can ask Stand things, so what the brain can reach, the meeting can reach. A new copy of Stand therefore starts out cautious:

- **It reads and searches the folders you gave it under Notes**, whatever is in them, with its own tools. Each folder is a boundary: what is in it is in reach, in place, with nothing copied.
- **It searches the web**, when `web` is on and the notes do not have the answer. It never searches the web about Stand, the people in the meeting or their own projects.
- **Before anything else it asks you**: reading a web page, a file outside those folders, a tool of an MCP server named by `mcpConfig`. A line appears in the panel with **Allow** and **No** for 20 seconds, and no answer is a no. Refused, Stand says it cannot do that just now, and nothing about having been refused.
- **Your Claude Code setup stays out** until `claudeCodeSetup` is turned on. With it on, the MCP servers that setup has (mail, a calendar, whatever you have connected) are the brain's to use.
- **Asking as little as possible is one setting away.** It is this project's own rule for the phase it is in, "useful and a little creepy, before safe and annoying", and the Mac it is built on runs that way. With `"ask": "irreversible"` the brain reads any file a question names, reads web pages and uses its tools without asking, and asks only before a tool whose name says it cannot be undone: send, delete, cancel, pay, publish and the like (`prompts/ask-before.txt` has the words). `"ask": "never"` removes even that question. Turn these on knowing who will be in the room: in the scripted tests a question from the audience was answered through a connected tool with nobody asked.
- **Two things it refuses without asking**, because a key spoken into a meeting cannot be taken back: a file that looks like it holds secrets (`.env`, keys, shell profiles and so on), wherever it is, and searching inside files outside its folders, since a search reads hidden files too. To make a folder searchable, add it under Notes. Inside its folders the files that hold secrets by their names are kept from it by Claude Code's own rules, which its search obeys; a key written inside an ordinary file is not caught that way, and it is told never to give one out.
- It has no tool that runs a command or changes a file.

What it reaches for shows in the panel's status line while it happens, and is in the run's transcript afterwards.

An answer from the notes takes about a second. If the brain has not answered after 5 seconds, Stand says it is taking a moment and carries on with the meeting; the answer reaches it when it comes, the way a note from you does, and Stand then tells the person who asked. After 60 seconds it gives up and says it could not find it.

`brain.json` says how the brain is reached and what it may reach. In the repository it is yours and is not checked in: until there is one, the settings are those in `mac/Resources/brain.default.json`, which is the file to copy to the top of the project as `brain.json` when you want to change one. The first setting names are Noteling's:

| Setting | What it does |
|---|---|
| `connectionMode` | `claudeCode` (the kept-open Claude Code CLI, using its own login), `api` (one request to the Messages API for each question: notes only, no web, no tools), or `auto`: the API when `ANTHROPIC_API_KEY` or `apiBaseURL` is set, the CLI otherwise |
| `apiBaseURL`, `apiHeaders` | For `api`, your own gateway: `/v1/messages` is added to the base URL, and a header value written `$NAME` is read from `.env` |
| `model`, `effort` | `claude-sonnet-5-5` at `low` unless changed |
| `prepareModel`, `prepareEffort` | for preparing a talk before a meeting: `claude-opus-5-5` at `high` unless changed. Nobody is waiting then, and what it writes is said in front of people |
| `contextFolder` | The project's own notes folder; `context` unless changed |
| `sources` | More folders and GitHub repositories, as above |
| `docsStuffLimitChars` | Notes up to this size (400,000 characters unless changed) are put in the brain's prompt. Bigger, and it reads files with its tools, which is slower |
| `web` | `true` unless changed: the brain may search the web |
| `mcpConfig` | A file of MCP servers for the brain, in Claude Code's own format (`{"mcpServers": {…}}`). `${STAND_ROOT}` in it stands for this folder |
| `claudeCodeSetup` | `false` unless changed: the brain has only what `brain.json` gives it. `true` brings this Mac's whole Claude Code setup into the brain, with the MCP servers it has and its settings |
| `ask` | `always` unless changed: see above. `irreversible` or `never` |
| `allowWithoutAsking` | Tools that never ask, even with such a word in their name, by Claude Code's names for them: `mcp__orders__cancel_order` |

How long the brain takes, measured on 2026-11-12 with `claude-sonnet-5-5` at low effort:

| | A process for each question, as it was until today | One process kept open, as it is now |
|---|---|---|
| A few small notes | 1.4 to 2.1 s | 0.8 to 0.9 s |
| 305,000 characters of notes, read with file tools | 2.8 to 6.4 s | 2.2 to 4.3 s |
| A tool from an MCP server, once allowed | | about 2 s |
| A web search | | 6 to 9 s |

Sending 305,000 characters of notes whole took 1.9 to 2.2 seconds with a process for each question, which is why notes up to 400,000 characters go in the prompt. `claude-opus-5-5` was slower that morning (2.8 to 4.8 seconds on small notes) and `claude-haiku-5-5` faster (1.3 to 1.5) but wrong once in three on the larger notes.

Not run: the Messages API connection, direct or through a gateway, which is written and compiles. No real private repository has been fetched. Claude Code's skills are not given to the brain.

To see lookups with no person involved (about two minutes each):

```
# one folder of notes
STAND_CONTEXT=poc/heckler/context $BIN --rehearse poc/heckler/lookup.json --talk poc/heckler/short-talk.md
# two folders and a public GitHub repository
STAND_BRAIN=poc/heckler/sources-brain.json $BIN --rehearse poc/heckler/lookup-sources.json --talk poc/heckler/short-talk.md
# the notes, a tool from a test MCP server, and the web
STAND_BRAIN=poc/heckler/operator-brain.json $BIN --rehearse poc/heckler/lookup-operator.json --talk poc/heckler/short-talk.md
# the brain set to ask before everything, with nobody saying yes
STAND_BRAIN=poc/heckler/operator-brain-ask.json $BIN --rehearse poc/heckler/lookup-operator-no.json --talk poc/heckler/short-talk.md
# the brain alone, several questions to one process: looking does not ask, cancelling does (--allow says yes)
STAND_BRAIN=poc/heckler/operator-brain.json $BIN --probe brain "Where has the Juniper order got to?" "Cancel the Harbour order." --allow
```

A rehearsal leaves this Mac's own Claude Code setup out of the brain, so that scripted questions do not go looking in your mail and calendar. `--own-setup` brings it in.

`STAND_BRAIN` reads the brain's settings from another file for one run. `STAND_CONTEXT` makes one folder the only notes for one run.

### Passing Stand a note during a meeting

Type in the panel's text field and press Return. Only Stand gets the note; the audience hears nothing of it. Escape gives up, and either way the keyboard goes back to the app you were in.

- A note that asks for something to be said or done ("tell them we have five minutes left", "wrap up") is acted on. A note that only tells Stand something ("the budget is forty thousand") is kept in mind, and Stand says nothing.
- If Stand is silent, it gets the note at once.
- If Stand is talking, it gets the note in its next pause, as a person would glance at one between sentences, and carries on from where it paused.
- If someone is asking Stand a question, it gets the note at once and answers when they have finished.
- In a discussion, where the people speaking are mostly not speaking to Stand, a note waits for them to pause, and is not cut into what Stand itself is saying.

The window is left out of screen sharing unless you turn that off in the Stand menu, because the brief and the notes are private. That has not been checked against a call's screen sharing yet.

To see notes passed with no person involved:

```
$BIN --rehearse poc/heckler/notes-passed.json                                        # one of each kind, two minutes
$BIN --rehearse poc/heckler/notes-mid-talk.json                                      # eight notes during the talk
$BIN --rehearse poc/heckler/notes-idle.json --talk poc/heckler/short-talk.md         # to say now, or only to know
$BIN --rehearse poc/heckler/notes-while-asked.json --talk poc/heckler/short-talk.md  # passed while someone is asking
```

### Stand asking you

The other direction. When someone asks Stand for something only you can say (what you think, what you will agree to, whether you can do Thursday), or a fact that matters could not be found, Stand does not guess and does not just say it doesn't know:

1. It says so out loud: "I'd have to check that with Morgan. I'll come back to you." The meeting goes on.
2. Its question appears in the panel, in a yellow box, worded for you: "Can you do the Thursday instead of the Wednesday for the workshop?" Control-Option-N puts the keyboard in the answer field.
3. You type an answer and press Return. Stand passes it on at the next pause, as coming from you: "Morgan says Thursday works, but only after two."
4. **No answer** tells Stand you have none, and it says it could not get one.

It asks you nothing it already knows from the brief or from a note, looks facts up in the notes as before, and does not trouble you with small things nobody needs.

Whether it says honestly that it is checking with you, or stalls without saying why, is a matter of wording: `prompts/voice-ask-your-human.md`.

```
STAND_CONTEXT=poc/heckler/context $BIN --rehearse poc/heckler/discussion-ask.json   # one question answered after nine seconds, one with no answer
```

In the last five runs of that script (2026-11-12, scripted voices and a scripted human) every line went as expected: both questions reached the human, Stand said it would check, passed the answer on when it came, said it had none for the other, still looked up a fact from the notes, and did not ask about the weather. The first three runs showed two faults, since fixed: an answer handed to Stand while other people were talking was never said, and once it put the question to its human without a word to the meeting.

## The proof of concept

`poc/` is a throwaway rig for the first test. A voice model gives the talk, hears the room, and speaks back directly, with no transcript in between. The rig is a web page (microphone and speaker) plus a small local server. The desktop app comes after this test passes.

### Set up

1. Copy `.env.example` to `.env` and fill in `GEMINI_API_KEY` (from Google AI Studio), `OPENAI_API_KEY`, or both.
2. Install: `cd poc && npm install`

### Talk to it

```
cd poc
npm start
```

Open http://localhost:5177 in Chrome, choose a voice model, press **Start the talk**, and interrupt it out loud. Use headphones if it keeps cutting itself off.

Stop the server with Ctrl+C in its terminal, or with `npm run stop` from any terminal. Ctrl+Z only pauses it, and the paused server keeps the port.

### Run the scripted audience

```
npm run heckler -- --provider gemini
```

This plays the north-star script at Stand with no person involved: three interruptions, one "mm-hm" it should talk through, then closing questions. It takes about ten minutes and ends with a `report.md`.

### Check the rig without a key

```
npm run heckler -- --provider mock    # the audience script against a fake Stand
npm run smoke                         # the page in headless Chrome
```

### What a run leaves behind

Every session is saved in `poc/runs/<time>-<model>-<kind>/`:

| File | What it is |
|---|---|
| `recording.wav` | Stand and the room on one timeline |
| `transcript.md` | What was said, with interruptions and nudges marked |
| `report.md` | Scripted runs only: how fast Stand stopped and replied, plus the pass test |
| `summary.json` | Length, counts and a rough cost |
| `instructions.md` | The exact instructions Stand ran on |

### Where behaviour lives

| To change | Edit |
|---|---|
| What Stand knows about itself | `identity/stand.md` |
| How it sounds | `identity/character.md` |
| The talk | `talks/introducing-stand.md` |
| How it presents and handles interruptions | `prompts/presenter.md` |
| When it looks something up, and what it says meanwhile | `prompts/voice-look-it-up.md`, `prompts/tool-look-it-up.txt` |
| How the brain answers, and what it is told it may use | `prompts/brain-operator.md`, `prompts/brain-abilities.txt` (`prompts/brain.md` for the Messages API) |
| What Stand says when an answer is slow, and how a late answer reaches it | `prompts/lookup-still-looking.txt`, `prompts/lookup-late-answer.txt`, `prompts/note-from-brain.txt` |
| How it treats the brief | `prompts/voice-brief.md` |
| How it treats a note passed during the meeting | `prompts/stage-manager-note*.txt`, `prompts/tool-nothing-to-say.txt` |
| What the stage manager tells it | `prompts/stage-manager-*.txt` |
| What the scripted audience says, and when | `poc/heckler/north-star.json` |

### Other checks

```
npm run heckler -- --provider gemini --script heckler/noise.json     # one minute: what stops Stand
npm run heckler -- --provider gemini --script heckler/junk.json      # one minute: recovery from an echo and a howl
STAND_TALK=poc/heckler/short-talk.md npm run heckler -- --provider gemini --script heckler/ending.json   # one minute: the end of a talk
node src/listen.js runs/<run>/stand.wav --from 30 --to 32            # ask a model what a stretch of audio says
```

### Status (2026-12-01, a third version: 0.3.0)

Version 0.3.0 is everything since 0.2.0: ten pull requests, built from 2026-11-19 to 2026-11-30. Nearly all of it is for one new, optional use, Stand as the voice of a Synthetics employee (see "Speaking for a Synthetics employee").

- **For every meeting:** the voice service ends a connection on a schedule and Stand resumes it. The first time that happened in a live meeting (2026-11-30), the service refused the resume while the old connection was still open, and the meeting closed. Stand now closes the old connection and tries again, up to three times, and keeps each refusal in the run's record. Checked against a scripted server only; no live meeting has resumed with it yet.
- **For an employee's voice:** the employee answers everything; the meeting's language; answers played as written; the meeting sheet, its withdrawal and its pause; a newer question replacing an older one; and asking again when the room spoke over an answer. All of it is off unless `brain.json` turns it on.
- **Unchanged for everyone else:** without an employee, a talk or a discussion gives the voice the same instructions as 0.2.0, byte for byte, in all 128 combinations of settings that `mac/scripts/check-synthetics-compat.py --base v0.2.0` tries.
- **Not checked:** the Mac app has not sat in a real call. An employee's voice has run only with scripted voices, and so has the sheet. Two things a voice might do have not happened in any run yet: asking again at once, in the middle of its own turn, and the sheet coming back after a pause. A question still waiting for its answer when the connection is resumed is dropped, not said; this has not been seen in a run (stand#14). Hearing and speaking under the signature a download carries are not checked, as for 0.2.0.

### Status (2026-11-16, a second version to download)

The user: "Build a new dmg version, and push whatever we have into remote git as well." Version 0.2.0 is everything since 0.1.0, which is the four statuses under this one: pages on the screen, a talk steered in words, an ear for short sounds, pages in your own Chrome.

- **A new copy starts as 0.1.0 did.** Pages go up in a window of Stand's own unless Chrome is chosen, so nothing more is asked at the start. The ear is on. The watch and the prompter run only where Claude Code is.
- **Said in full now:** with Claude Code on the Mac, what is said in the meeting goes to Anthropic as text. The disk image's "Read me first" and the note in a new copy's folder had named only what Stand looks up and the notes it looks in. It has been so since the prompter was built, and the watch does the same.
- **Checked before the commit,** on an app packaged the same way and not sent to Apple, run in an empty folder of its own:
  - It holds the talk that introduces Stand and no other, nothing with this Mac's paths in it, and both of its entitlements. Its doctor reached Chrome with an Apple Event from under the hardened runtime.
  - The hand and the eye: 6 pages of 6, by asking the page and by reading pictures of the window.
  - The screen's scripted talk: 5 sections of 5, 7 pages up and none failed, both requests for a page right, the question about the page looked up in 0.7 seconds, the watch asked 20 times and silent. 20 cents.
  - The ear's list of sounds, from the packaged app and from the repo's build in the same hour: 194 right of 198, and 207 of 212.
- **Tried for the first time: a talk with pages on a Mac with no Claude Code** (ten scripted talks, the brain's program made unfindable). Every section and every page of the talk in all ten, and both requests for a page in nine. Two things came out of it:
  - Asked what a page says, Stand answered "I don't know. The page doesn't mention" it, and the page does. Its instructions for that case now say never to say that a page does not say something: "I don't know", and nothing about the page, in the nine runs since.
  - In one run of the ten the voice model wrote its tool calls into its own transcript as text and made none of them, so a page that was asked for never came. It is in none of the 890 sessions kept before. Nothing catches it yet.
- **Seen in the ear's list that morning:** five remarks taken for a call in 410 judgments ("Come here", "Look at this"), where the evening before had one in 421. The listening model's answers move from one day to the next.
- **Checked on the image that was built** (0.2.0, from commit `c7eb0ae`, in a checkout made from that commit and nothing else): Apple accepted the app and the disk image, and Gatekeeper calls both "Notarized Developer ID". The app taken out of the image holds the one talk and both entitlements, and run in an empty folder of its own it sets the folder up, puts the test pages up (6 of 6 read from pictures, and the long page followed down and scrolled as in the repo's build), and passes the north-star script: 8 sections of 8, every question answered within 2.4 seconds, the watch asked 34 times and silent, 25 cents. The Intel half starts through Rosetta.
- **Where it is:** `mac/dist/Stand-0.2.0.dmg` on the Mac that built it. It goes up on GitHub as a draft release when the user says so, and the pull request that carries all of this is theirs to merge: they asked for the image and the push.
- **Not checked, and not checkable without a person:** hearing and speaking under the signature a download carries, as for 0.1.0, and Chrome under that signature, where macOS asks once whether Stand may control it.
- **Cost:** $2.24 for twelve scripted talks, and about 4 cents for the lists.

### Status (2026-11-15, evening: pages in your own Chrome)

The user, after two tries by voice, of the window a talk's pages are shown in: "is like a 'weird page', can it be literally chrome?" Their own Chrome and not one of Stand's, because at a company the pages to present are internal ones behind a sign-in.

- **Built:** a talk's pages can go up in a window Stand opens in the person's own Chrome, chosen under **Pages** in the panel. The hand and the eye are one piece of code for both kinds of window, and were made to cope with pages Stand did not draw.
- **Checked, with no voice:** in Stand's own window the three talks of drawn pages come out line for line as before the change. In a second copy of Chrome 157 with a scratch profile, the long talk gave the same places and the same answers to scrolling as the own window, the test site came up 6 pages of 6 in 3 runs of 3, and three real public pages 6 of 6. The app's own way of opening the screen passes both ways. In the user's own Chrome, where the setting is off, the window opens, the page loads, and Stand says what to choose in Chrome's menu.
- **Found on the way:** a gentle scroll in a window that is off the display stalls and comes back under the next move (such a window now moves its page at once). GitHub's file page grows a bar a moment after a scroll, and the heading was behind it (a heading is now put in place again until that moves nothing). An event sent to Chrome by name went to the wrong one of two running copies. A run that ended before its window was closed left a test tab in the user's Chrome.
- **With a scripted voice**, once credit was back that evening (eight runs, $1.35): in Stand's own window the screen's tests went as before and the talk over the two test pages gave 6 sections of 6 with 8 pages up; with the pages in the second copy of Chrome, the scrolling test, "you can continue" (the talk's own page back 1.25 seconds after Stand's first sound) and the talk prepared from the two pages all went as in the own window, the last of them also in the rebuilt app. Nobody has seen or heard any of it.
- **Not known:** the user's Chrome with the setting on; a page behind a sign-in; a company's Chrome; Confluence itself.
- **Then built, the same evening, at the user's word:** a talk prepared from pages in the browser. A page is a third kind of source: read through the person's own Chrome when they add it, kept as a note, and shown in the talk as itself. Tried with no voice: the brain wrote a talk from the two test pages, named them by address with headings they have, and its pages came up in both kinds of window. On the way: the opening of a talk no longer follows the voice down its page (its second sentence had sent the page to the last section); a page whose own words have not arrived is not looked at yet (it came up as the menu's heading of the same name while the page still said "Loading"); and a part of a page with no box of its own is not taken for hidden (all of MDN's page is in one).
- **Not built, and my choice at the user's "your choice":** driving a browser through Accessibility. It cannot run the scripts that move and look at a page, so it would be a second hand and eye with weaker moves, and it would still not turn a slide in a slide program.
- **Cost:** $1.35.

### Status (2026-11-15, an ear for short sounds)

Later the same day the person tried the rebuilt app and said it works better, with one thing: "i did like 'excuse me' or 'hello' many times and only the last one able to catch that 'i am talking to interrupt' and stop". The recording had six tries in ten seconds, the first five loud for 0.24 to 0.48 seconds each, under the 0.6 that a sound needs to stop a talk. Stand stopped 9.9 seconds after the first. We talked it through before anything was built. The rule is the one made for their laugh two days before, and no number separates the two. They chose an ear that works while the mouth talks, on two conditions (a remark between two other people should not stop Stand for now, and not every word has to) and with one caution: "i don't want to make the situation worse".

- **Built:** an ear for the short sounds in a talk (see "A call for Stand, and the other short sounds" above); what Stand does when it is called for; `--probe ear`, a list of 212 sounds that each say what they should be taken for, and a scripted talk with calls and other short sounds in it.
- **Measured, with no session:** over the person's own run each of the five tries came out a call, and Stand would have stopped 1.2 to 1.6 seconds after the word began. Over the recording of the 13th nothing did. Of 421 judgments over the list, 414 were right: one remark was taken for a call, and six calls were not heard.
- **Measured in 17 scripted talks:** the ear heard every call that reached it, 43 of 43, and Stand was cut off 1.4 seconds after the sound began at the median (1.1 to 2.6). "Yeah", "right" and a real laugh never stopped it. "You go ahead", said to someone else, did once in 15, before the ear's rules said that words which give way are never a call. Without the ear every short line passed.
- **Found and changed on the way:** stopped by "hello", Stand said "Hello" and went straight on with the talk. It is now told at the cut that someone spoke to it in a word or two, it says "Yes?", and the stage manager waits four seconds for the person, where it had handed Stand the rest of the talk a third of a second later. And a bare "wait" made the watch hold the talk, which then stood still after the person's question had been answered; the watch now ends such a wait itself.
- **Unchanged, checked again:** the north-star talk (8 sections of 8), the laughter test twice, the two steering tests.
- **Not known:** how any of it sounds. A real call, a cough, another language. Whether a second and a half before Stand stops, and as long again before "Yes?", feels like being heard.
- **Cost:** $5.36 over 26 sessions, and under a dollar more for the listening model, which Stand's own count does not see. And $8.62 for a check that should not have been run as it was: two rehearsals with Stand's own voice fed back into the microphone, in which Stand stopped itself some 450 times before the second was stopped by hand. The fed-back voice was far louder than any real microphone has returned, so they showed only that the ordinary rule fails first there. By Stand's count $79.85 of the $80 put in is spent.

### Status (2026-11-15, a talk steered in words)

The first time a person tried a talk with pages by voice, for two minutes, they asked for the page before, asked something, and said "Okay, thank you. You can continue." Stand went on with the talk and the page they had asked for stayed up for the rest of the section. They did not want a patch for it: "the brain is not driving is a fundamental issue, patch can fall into rabbit hole". What we settled on, in a long talk about what should drive what: the plan is frozen and its owner is deaf. The stage manager owns the place and the screen and understands no words; the voice understands them and acts by itself. What was built is their two ideas, a brain on a rhythm that corrects and parts that react to each other "like octopus" (see "Steering it in words" above).

- **Built:** a brain that keeps watch over a talk and answers in one line (NOTHING, SHOW, PLACE, WAIT, GO); a hand that puts the talk's own page back when Stand goes on by itself under another; a talk that waits when someone asks it to, and moves when someone asks it to skip ahead; `--probe watch`, which plays a finished talk to the watch again at no cost on the voice side.
- **Measured, with scripted voices, 34 runs (31 in the debug build, 3 in the rebuilt app):**
  - "You can continue": Stand goes on by itself every time (9 runs of 9). The talk's own page was back 1.1 to 1.7 seconds after its first sound, in 8 runs of 8. (The figure first written here, 0.6 to 1.4, was measured from the wrong two moments.) Without the new parts it stayed away for the rest of the section.
  - "Could you stop there for a moment": the talk waited the ten seconds until "please carry on" in 17 runs of 17. Without the watch it ran on through three sections.
  - "Could you skip ahead to the part about what it costs": the talk went on from that part, under its page, in 15 runs of 15, and never came back to what was skipped. Once, on a prepared talk, four seconds of silence came before the part began.
  - The watch answered in 0.7 seconds at the median over 715 asks, and in the seven runs with no steering in them it was asked 166 times and did nothing.
- **Found and changed on the way:** moved to a part "which Stand is giving", the stage manager took that part for finished when Stand stopped after one sentence of it. What is left is now handed back. And asked to wait, Stand once said it would and went straight on; its role now says what to do, and if it goes on it is stopped at the end of the sentence.
- **Not known:** how any of it looks or sounds. Whether the watch ever moves a page that should have stayed, in a long talk with real people. Whether a second and a half of the other page after "continue" is too long. It could be about half a second: the watch says GO a third of a second after Stand's first sound, and nothing is done with that yet. It could come first, if Stand's first sound were held back about a second. Nothing has been tried by voice since the app was rebuilt.
- **Cost:** $5.32 over the 34 runs.

### Status (2026-11-14, pages on the screen)

The user's fear about giving Stand hands and eyes: "the hand brain and voice out of sync, in terms of latency plus all the mismatch, will turn the whole thing like a yips patient". They shrank the problem to one loop (the material is there; show the right page, know what is showing, talk about it, and do not act stupid when the page fails), and added that the audience may ask to go back a page.

- **Built:** a talk can name a page for each section, and is given with those pages in a window of Stand's own (see "A talk with its pages on the screen" above). The brain writes the page lines when it prepares a talk and is asked to. The audience can ask for a page.
- **Measured, with scripted voices and the window off the display:** over 18 runs the talk asked for 95 pages, and none went up while Stand was speaking. Stand began to speak 0.5 to 3.8 seconds after a page had been looked at, within a second and a half for 92 of them. A page made to fail was announced in a sentence in 7 runs of 7. Asked to go back a page, or for a page by what is on it, Stand asked for the right one 36 times of 36.
- **Found and changed on the way:** asked to go back a page, Stand said "Sure, one moment" and went straight on with the talk, under the wrong page. It now waits for the page it asked for (0 of 7 runs since), and the talk's own page comes back before the talk goes on.
- **Tried on a real project:** the brain prepared a four-minute talk about another project of the user's, from its documents and code, with a page for each section; all five pages came up, read from a picture of the window, and the talk ran twice with every section given.
- **Not known:** how it looks and sounds to a person. Nobody has watched the window, shared it in a call, or tried a page behind a sign-in. A slide program and a browser are not driven at all.

About $3.50: 18 runs with the screen and one of the north-star script, which is unchanged.

**Later the same day, scrolling.** The user asked why the page did not scroll, and it had been my caution, not a limit: every move until then was made in a silence. Now the page follows the voice down inside a section, and the audience can ask for it to be scrolled.

- **Measured:** in 7 runs of the scrolling test and one more of the talk about the user's project, the page was sent down after the voice 16 times and arrived 15 times. Where it could be measured it arrived between 0.3 seconds after the voice reached a point and 3.6 seconds before it. Asked to scroll back to the top, Stand did, 6 times of 6; asked to scroll down, the page moved 4 times and was already at its end twice, which Stand said ("The page is already as far down as it goes").
- **Two faults on the way, both of the kind the user feared.** A request to scroll and a move with the voice reached the page at the same instant, the page went nowhere, and Stand said it was at the top. The page now belongs to whoever asked from the moment they ask. And a gentle scroll in a window that is not on the display once did not arrive: the look caught it, and such a scroll is now finished at once.
- **Checked again after it:** the north-star script (8 sections of 8), the screen's test twice, and the talk about the user's project (6 of 6), all as before.
- **Not known:** whether a page that moves while Stand speaks helps a listener or distracts them. That is for a person's eyes.

About $1.70 more: 7 runs of the scrolling test and 4 of the others.

**That evening, polishing, with the user away for two hours** ("you can build some polishing for the goal in the meanwhile, when I come back I will do the uat"). Nothing new in kind: the things a person would trip over in the first five minutes.

- **Before the meeting:** the panel says when the chosen talk shows pages, and **Open it** puts the window up with the first page, to place and share before Stand says a word. Starting the talk uses that window. A page that is not there (no such document, no such heading) is told there too, in orange, and by `--probe prepare`; nothing is asked.
- **The window:** it opens where it was last put, does not follow a link someone clicks, loads itself afresh once before calling a page a failure, and comes back at the next page if it was closed.
- **Asked what a page says,** Stand looks it up in the document, which is one of its notes: "Let me check that for you. It says the screen window is one thousand two hundred eighty points wide." 3 runs of 3, the brain's answer in under a second.
- **Where a point is on the page** is now found by the words that say something, weighed by how rare they are on that page. And a fault that only showed once that was done: an opening line ("say who you are… with a few pages on the screen") shared four real words with a row of a table far down the page, and the page left its title a second into the talk, in 2 runs of 2. The first point of a section now has no place of its own: it is made under the heading.
- **To watch one:** `--show-screen --hear` plays both sides of a rehearsal through the speakers, and `poc/heckler/screen-any.json` is a scripted audience for any talk with pages. Played at no volume only: nobody was there to listen.
- **Measured:** the pause between sections is 1.2 seconds at the median with pages and 0.9 without; after a page someone asked for, 3.9.
- **Checked at the end, four runs:** the scrolling test twice (3 sections of 3; the page moved with the voice 4 times, none failed; "back to the top" twice; "scroll down" once, and once truthfully "already at the end of the page"), the any-talk script with the third page made to fail (5 of 5; "That page isn't coming up, so I'll just tell you"; the previous page and the first page both right), and the screen's test read from pictures (5 of 5, seven pages).
- **Seen in that check, and changed:** after someone's scroll in the middle of a section, the page went back to the top of the section's part and caught up with the voice in two moves over eight seconds. Now, when the rest of a section is handed back, the page goes at once to the first point handed back. Four runs with the request moved into the middle of the section (the test now asks at 27 seconds of speech, not 38, where it had mostly landed at the section's end): the page was at the talk's place 0.8 seconds after the hand-back each time, and Stand began to speak 0.7 to 1.1 seconds after it.
- **Seen and left:** a page asked for during the last section stays up while Stand invites questions, which is what a person presenting would do.
- **Checked again:** the scrolling test seven more times, three at the old timing, three at the new and one with the app as built (3 sections of 3 each time; the page moved with the voice 18 times and none failed), the screen's test (5 of 5, no move in the opening, and the third look-up of what a page says), and the north-star script (8 of 8). Just before that change, the talk about the user's project with the any-talk script, through the built app and their own settings: 6 of 6, eight pages, both requests right, one move with the voice.
- **Still not known:** everything a person's eyes and ears would say. That is the next step, and it is the user's.

The credit ran out once on the way, with Stand's own count at $58.78 of the $60 put in: what the count does not see (voice samples, the listening model) had caught up with it. The user added $20 within minutes. In all for the evening $2.23 over fifteen runs.

### Status (2026-11-14, a first version to download)

The user proposed publishing a first disk image. Three things were settled first.

- **Apple checks it.** The user made the Apple login that notarizing takes (`stand-notary`), so a downloaded Stand opens with a double click.
- **A new copy starts out cautious.** Its brain uses the notes, the folders and a web search without asking, asks in the panel before anything else, and leaves the person's Claude Code setup out. Until today the default was this project's own rule, ask as little as possible, which the Mac it is built on still runs by. Other people can now get Stand, and anyone who speaks in a meeting can ask it things.
- **It says what it does.** The disk image's "Read me first", and the note in the person's own folder, say what Stand costs to run, that every session is recorded and kept, what leaves the Mac and to whom, and that a problem report holds a recording and is not for a public issue.

`mac/scripts/package.sh --release` makes the version: only from a commit, notarized, named `Stand-<version>.dmg`, with its checksum.

- **Checked, with no voice model:** with the test settings as they were, the brain looked an order up through a connected tool without asking and asked before cancelling one. With the new defaults it asked before the lookup too, and before reading a file outside its folders; with nobody saying yes it did neither, and still answered from the notes in under a second.
- **Checked on the image that was built** (0.1.0, from commit `eca21a0`): Apple accepted the app and the disk image, and Gatekeeper calls both "Notarized Developer ID". The app taken out of the image and run in an empty folder of its own sets the folder up with the cautious settings, answers from a note in 0.9 seconds, asks before reading a file outside its folders, and passes the north-star script: 8 sections of 8, every question answered within 1.8 seconds, 22 cents. The Intel half starts through Rosetta. The file on GitHub comes back down with the right checksum.
- **Not checked:** whether the downloaded app hears and speaks. No person has run Stand under the signature a download carries, and macOS asks for its two permissions again there. The first version goes up as a draft until someone has.

### Status (2026-11-14, in the open)

Stand is open source since today, at `github.com/noteling/stand`, under Apache 2.0. The user asked what keeping it closed was worth, and asked for an honest answer: "not open source will create friction for us". The answer was little.

- **Why open:** the idea is no secret (meeting agents that speak are on sale, and in open source, already), the code took three days, and a packaged app carries every prompt as a plain text file. What publishing gives an app that listens to meetings and reads internal code is that people can read what it does.
- **Kept out, because it is the person's own:** keys, the brief, `brain.json`, what is in `context/`, every talk Stand prepares, and every session with its recording (see "What is not in the repository" at the end). Before today, a talk prepared about a company's system would have gone into the first commit after it.
- **Changed for it:** a `.gitignore` line that brings a file back (`!…`) is now followed when a folder's notes are walked. That keeps Stand's own two talks among the notes where this repository is the system under test.
- **Checked:** a copy cloned from the first commit builds with `mac/scripts/build.sh debug` in 36 seconds, says what it has to work with, adds a folder of notes, and tells a person with no key where to put one; git ignores the settings it writes. On a made-up folder, Stand's walk keeps the same files git keeps. With this repository as the system, the brain has the same 96 notes as before, answered a question from the code in 4.8 seconds, and was refused `brain.json`. The JavaScript rig's check without a key (`npm ci`, then the scripted audience against a fake Stand) ran from the clone in 70 seconds.
- **Not checked:** a session with the voice model since these changes. Nothing on the live path was touched. Two tests cannot run from a clone, because the recording they play is not published.

### Status (2026-11-13, whose voice)

The user asked whether Stand's voice is configurable: "I mean like whose voice to use". It was not; it had been Kore since the first day.

- **Built:** **Voice** in the panel, a menu of the thirty voices the live model takes, with **Hear it** (see "Whose voice" above); `--probe voice`, `--voice` on a rehearsal, `STAND_VOICE` for any run.
- **Found:** the live model takes those thirty and no others, and does not say so. A name it does not know gets Zephyr's voice. A person's own voice is not on offer for the live model with a key such as Stand's.
- **Checked, without a sound being made:** the menu's layout; samples fetched in two voices, and a made-up name refused by Stand; the panel's player fed a sample at no volume (first sound after 1.0 s, all of it played); **Hear it** pressed on the panel's own controller at no volume (`--probe voice --as-the-panel`: the sample plays as it arrives, stops when another voice is chosen, and is kept for the next press); the packaged app finding the list inside itself; the north-star talk in Charon's voice (8 of 8 sections, every question answered, 2:07 of speech where Kore's runs had 2:09 to 2:34), a man's voice by pitch and by a listening model; the half-minute discussion test in the usual voice, 3 of 3.
- **Not known:** how any of the thirty sounds, to a person. Whether **Hear it** sounds right through the speakers. What the menu looks like open.

About 40 cents: 24 for the two rehearsals, the rest for some fifty one-sentence samples and a listening model.

### Status (2026-11-13, a room that reacts)

The user gave the introduction talk to a friend, the first time Stand has had more than one person in the room, and said afterwards: "even my laugh will cut it… it's kinda dumb in terms of it's not even reacting to the laugh". In 100 seconds Stand was stopped seven times: once by a question to it, twice by laughter, and four times by the two of them talking to each other.

- **Why a laugh stops it.** Stand's voice model cannot listen while it speaks. Being stopped is the only way it hears anything.
- **A short sound no longer stops it.** In a talk, a sound counts as someone speaking once 0.6 seconds of it has been loud. A cough, an "mm", a laugh of a second or two pass, and Stand keeps talking. The sound is kept meanwhile, so a real question arrives whole; Stand stops about a second after it begins, where it stopped after a fifth of a second.
- **A long laugh, or people talking to each other, still stops it.** What changed is how it comes back: from the words where it stopped, with no "back to where I was" unless it answered someone.
- **Tried on the user's own recording** (`talk-room.json` plays its laughter and talk into a talk), 9 runs: the short laugh never stopped Stand; after the long one it went on without a bridge every time; after the two people's talk it went on without a word in 5 runs and answered or put off the question it had overheard in 4; a real question was heard whole and answered every time.
- **Not got:** Stand does not laugh along or say a word about a laugh, whatever the wording.
- **Found afterwards: that is not deafness.** Asked what the sound was, the voice model names the laugh in 8 runs of 10 when it is given a plain listener's role, and in 1 of 10 as Stand, where it answers "I do not have a description of that sound". It tells a second speaker from the first in 9 of 10 against 0. Stand's own role does this: it says that what Stand knows is what is written, and never to guess beyond it. One added line ("What you hear is yours to say…") brought the laugh to 9 of 10. It is written down and not put in: it has only been tried on a direct question, and not against the scripts that catch Stand speaking when it should not. CLAUDE.md, "What the voice model itself hears", has the numbers and the probe.
- **Not known:** how it sounds. Scripted and replayed sound only.

### Status (2026-11-13, afternoon: a talk prepared from documents and code)

The short-term goal, set by the user that day: Stand introduces one of their company's internal systems in a real meeting, from a talk its brain prepared out of that system's documents and code, and answers questions by looking them up. Everything below was tried on Stand's own repository (84 documents, 89 files of code), with scripted voices only.

- **A folder is the boundary, and the brain greps it in place.** The user's design, which replaced a filtered copy I had built first. Questions only the code answers took 3 to 5 seconds, and questions the documents answer 1 to 2. Asked to search outside its folders, the brain was refused. A planted key in a hidden `.env` was not found by its search, not read when asked for by path, and not listed; neither were `keys.json` and `secrets.json`. A password written inside an ordinary configuration file was found (by file name only, as asked): names are what is checked, not contents.
- **The brain prepares the talk.** From three lines about the meeting it wrote a plan in one to two and a half minutes: fifteen sections, about 1,800 words of points, and seventeen facts to have ready. Its figures were checked against the code where I looked (the speech detector's thresholds, the limits, the timings) and were right. It read the code as well as the documents: the plan describes the section-at-a-time handover from a comment written an hour earlier.
- **A ten-minute talk** (`system-talk.json`, 2 runs with a fifteen-section plan). Fifteen sections in order, none twice, the floor opened at the end, 9 minutes of speech for the 10 asked. Six interruptions on the way. Someone who gave a name and a job in the first minute and asked for something "at the end" was named, with the answer, nine minutes later: the voice model itself holds three.
- **Questions during it:** a fact from the plan at once; one from the notes in about a second; one that takes a search of the folder in 3 to 7 seconds, after "let me check"; something that is nowhere, said to be nowhere.
- **Found on the way, and what was done:**
  - Keeping its own place over ten minutes, Stand gave half a section twice and ran its last three sections into one. The stage manager now keeps the place and hands over one section at a time.
  - Stand says little more than the plan gives it, and fast: a plan written as "points, not the speech" gave five minutes where ten were asked. The brain now writes to Stand's measured pace.
  - Told after an interruption which points "had not been heard", Stand repeated points it had only shortened. It is now given only the points after the last one it plainly made.
- **Still wrong, or not known:**
  - A scripted "mm-hm" was answered as if it were a question in 1 run of 4 ("That isn't something I have information on"). The service heard it as words.
  - Asked a general question after a short talk (the latest version of Swift), Stand looked it up in 1 run of 4 today, against 2 of 4 with the morning's wording and 9 of 14 the day before. Too few to tell apart.
  - The pause between sections is a little over a second. Whether that sounds like a breath or like a hitch is for a listener to say.
  - A talk about a code base far bigger than Stand's own. The time to prepare and the time to answer will both grow, and neither has been measured.
- **What it cost:** a ten-minute talk with questions is about $0.80; an hour at that rate is about $4.50.

### Status (2026-11-13, the brain as Stand's memory)

The user's direction that day: make the voice model's part smaller still. It keeps three minutes; the brain remembers the rest and feeds it in. Built for talks, where nothing kept the thread before. Scripted voices only.

- **The test** (`talk-memory.json`): early in the north-star talk someone says "I'm Priya, from the billing team. At the end, could you tell us whether it works on Windows?", someone else takes the talk off course later, and the closing questions ask what was owed and who asked. The voice model is set to hold about one minute, so the exchange is gone from it by then.
  - With the brain's memory, 2 runs of 2: "Priya asked whether Stand works on Windows, but I don't have that information yet" and "Yes, you are Priya from the billing team", both after the model's own memory had been cut. All eight sections in order, none twice.
  - Without it (`--no-prompter`, 1 run): it answered the first question while it still held the exchange, was cut ten seconds later, and to the second said "I don't have a record of your name or team".
- **The north-star talk on the new defaults** (three minutes, the brain following): 1 run after the fix below, every question answered within two seconds, the sections in order, the floor opened. The main discussion 11 of 11 and the lookup talk as before, 1 run each.
- **Found and fixed on the way:** the sheet was passed to Stand in the instant a question ended, and Stand then did not answer the question for 26 seconds. In a talk the sheet now waits for Stand's own speech to run out.
- **Not built that morning, built the same afternoon (see above):** handing the talk to the voice model a section at a time, with the place kept by the stage manager and not by the brain.
- **Not run:** a talk long enough for three minutes to matter at its real setting (`long.json` is 25 minutes); anything by voice. `identity/stand.md` still says the brain follows a discussion and does not mention talks.

### Status (2026-11-13, the first discussion by voice)

The first two sessions in which a person spoke to Stand in a discussion, 18 and 36 seconds long, and what they showed.

- **Found: Stand announced a fact from its brief that nobody had asked for.** The brief was the one line "team has 19 people". The person opened a meeting about a team outing and asked "Stand, you there?", and Stand answered "The team has 19 people." The prompter had not handed it anything yet: the voice model did this by itself. In the session before, with the brief "The pilot had 14 people", it had answered "Is everyone okay with that?" with the bare sentence "The pilot had 14 people."
- **Reproduced with scripted voices** (`discussion-fact.json`). The scripted "Stand, you there?" was answered properly every time, so in the live session the question was probably misheard as well (the service's transcript has "I'll send you there"). What did reproduce: after "Let's go with bowling on Thursday evening", with no number mentioned by anyone, Stand said things like "Just a reminder, the team has 19 people, so we will need to ensure enough bowling lanes are reserved", in 4 runs of 4. With the usual 0.9 seconds between speakers the same remark collided with the next person, was not played, and the run passed. The script leaves four seconds there.
- **Changed, in the wording only, apart from one label:**
  - The brief's framing says a fact in the note is to know and not to announce, and that a note which asks Stand to watch for nothing leaves it there to listen and to answer.
  - The role ties "what you are there for" to what the note asks for, tells Stand that knowing a fact about the subject is no reason to speak, and tells it to answer what it was asked and only that.
  - The prompter gives the facts on its sheet without saying why they matter ("The team has 19 people, which matters for group size at bowling" had come back from Stand almost word for word).
  - The sheet reaches Stand labelled "Facts to have ready", where it said "Facts that bear on what is being discussed now", and the message carrying it says that a fact in front of Stand is no reason to speak.
- **After:** the unasked remark came in 1 run of 8, where it had come in 4 of 4. It is not gone. In the other 7 Stand said "Yes, I am here", kept quiet through the talk about the outing, corrected "lanes for twenty-five" with the nineteen, and answered "how many of us are there?"
- **Nothing else moved** on the final wording: the main script 11 of 11 twice, the prompter script 6 of 6 twice (the correction still made), the pushback script 9 of 9, the no-brief script 6 of 6 three times.
- **Tried and dropped:** a line telling Stand how to word a correction ("say both what you heard and what you have"). It made the corrections read better, and it made Stand look for things to correct: on the no-brief script it looked up a date and corrected two people who were deciding to change it, in 2 runs of 2.
- **A question left hanging: the rule stays** (the user's decision that morning). After three seconds in which nobody answers a question put to "you", Stand takes it, and it does not first ask whether it was meant. On the new script (`discussion-hanging.json`) it took such a question in 10 runs of 10.
- **Fixed with it:** when the person who was asked answers after a few seconds, the prompter's point ("that question was probably for you") used to reach Stand at the next pause all the same, and Stand answered the question again: 4 runs of 4 in which the path came up. A point about a silence is now dropped once someone else speaks: 3 of 3 quiet.
- **Found: the voice model itself took a question between two other people for its own.** When one scripted person plainly asked the other "Which one would you go for?", Stand answered at once, before they could, in 17 runs of 24: "I have no view on which room you choose." Scripts with under a second between speakers could never have shown it.
- **The user's rule, given in answer to that: Stand speaks when it is contributing.** In their words: "bringing in new info, contribute to the call, gain visibility (if it's part of owner's goal), not speak to make the situation more awkward". It is now the first thing the role says about speaking, and the prompter's rules open with it. What follows from it in the wording:
  - Asked by name, Stand always answers. A question with no name on it, between people who were talking with each other, is theirs: Stand takes it only if it has something to add, and never to say that it has no view.
  - The prompter no longer hands Stand a hanging question that belongs to other people's exchange when the notes and the brief have nothing on it. A question nobody answers that could be anyone's ("anything else from you?") is still handed over, as the user decided.
  - A brief can ask Stand outright to make something known ("I want the team to know the sign-up page went live"). Stand brings that up when the subject comes, or when asked whether there is anything else. What a brief only tells it to watch for waits for its moment.
- **After, on the script with the two people:** Stand left their question alone in 5 runs of 6 on the final wording, and in 20 of 24 across the wordings tried. On the make-known script it said the one thing it was asked to make known, once, in 5 runs of 5, and never the things it was only to watch for. The no-brief script 6 of 6 four times; main 11 of 11 twice; prompter 6 of 6 twice; pushback 9 of 9; names 8 of 8; its name after another sentence 3 of 3 twice.
- **Side effect, not fixed:** asked "Anything else from you before we finish?" with nothing to make known, Stand should say no. On the final wording it used the question to bring up something its brief had only told it to watch for in 4 runs of 6 ("I must remind everyone that the next session cannot be earlier than 19 November"), where it had done so in 1 run of 10 before the rule. The fact nobody asked for (the first finding above) still came in 1 run of 3.
- **Not done:** the DMG of 2026-11-12 does not have these changes.

### Status (2026-11-12, night)

The prompter, and what building it showed about how Stand hears. Scripted voices only, as before: nothing here has been heard through a microphone or tried by a person. The app in `mac/build` and the newest DMG have all of it.

- **The prompter** (see "The prompter"). On its script, someone says about twenty people came on Tuesday and orders lunch for twenty, and the notes say fourteen.
  - With the prompter Stand corrected the figure without being asked and answered the two questions that followed, 30 lines of 30 in the last 5 runs. Without it (2 runs) the wrong figure stood: Stand cannot see its notes and had no reason to look.
  - In the main discussion script Stand now answers the attendance question from its sheet, with no "let me check" and no lookup, in 7 runs of 7.
  - In a five-minute meeting run on a small memory, it answered three questions about the first half minute from its sheet (21 lines of 21 in the last run; 19 to 21 in the four before it).
- **What went wrong on the way, and is fixed:**
  - The prompter brought back a point Stand had been overruled on, and Stand made it again. The prompter is now told that such a point is finished, Stand is told so where it decides whether to speak, and the script checks that the date is not mentioned again. In the 9 runs since it was never heard again. In 2 of the first 4 Stand began to say it and gave way to the next speaker; in the 5 on the present wording it did not begin.
  - It raised a point on a guess ("the Thursday" must be before the 19th), and Stand made that point before passing on a note from its human. It now raises only what the transcript shows plainly, and a note from the human goes first.
  - Told that it could let a point go, Stand let the correction go in 2 runs of 2 once it had already decided several times to say nothing. It is now told to act on a point unless it has made it already and been heard, or the meeting has decided against it.
  - A hold on Stand's speech, left over from an earlier collision, swallowed a later remark without telling Stand, which then would not repeat it. The hold now ends with the turn.
  - For a few runs Stand was told that the last sentence before a pause is the one that matters. It answered the closing question in 0 runs of 2 with that line and 35 of 38 without it, so the line is gone.
- **How Stand hears a discussion changed twice** (see "Who marks when someone is speaking"): each sentence is an utterance of its own, and a new utterance waits for the model's turn on the last one. "Stand, anything else from you before we finish?", a second after someone else's sentence: 22 runs of 22, where the two earlier ways gave 21 of 43 and 6 of 17. The service's transcript, which the prompter reads, used to lose between a seventh and a third of the lines in a script. In the 47 discussion runs since, it has all 466 lines.
- **Every script since those two changes** (50 runs, 3 of them the talk):

  | Script | Runs | Lines as expected |
  |---|---|---|
  | `discussion.json` | 7 | 77 of 77 |
  | `discussion-long.json` (twelve minutes) | 1 | 51 of 51 |
  | `discussion-tail.json` | 8 | 24 of 24 |
  | `discussion-banter.json` | 2 | 26 of 26 |
  | `discussion-notes.json` | 4 | 36 of 36 |
  | `discussion-prompter.json` | 7 | 40 of 42 |
  | `discussion-pushback.json` | 9 | 79 of 81 |
  | `discussion-pauses.json` | 3 | 15 of 15 |
  | `discussion-names.json` | 2 | 16 of 16 |
  | `discussion-ask.json` | 2 | 20 of 20 |
  | `discussion-open.json` | 1 | 6 of 6 |
  | `discussion-memory.json` | 1 | 21 of 21 |

  - It stayed quiet after every line that was not for it, 266 of 266.
  - The two misses on the prompter script are the correction Stand let go, before it was told to act on a point (above).
  - The two on the pushback script: cut off after "My name comes from JoJo's Bizarre" and asked to go on, Stand went on from there, as it is told to, and the script wanted the word "JoJo" again. The script now accepts either.
  - The talk was run once on the same code (the north-star script, and two of the note scripts): as before.
- **The price is turns.** The twelve-minute meeting took 53 turns of the model and cost $0.72, against 13 and $0.22 the evening before. See "What a session costs".
- **New since these changes, and worth watching for:** Stand now gets a turn after every sentence, so it starts to speak more often just as the next person does. Each time it gave way, none of it was heard, and it made its point after that person had finished (5 times in the twelve-minute run). The scripts leave exactly 0.9 seconds between people, which is the worst case for this; with people it will be different, and nobody has heard it.
- **Not checked:** any of it with people or out loud; a real meeting's worth of the prompter (the longest run is twelve minutes); what the prompter does with a transcript of real, overlapping speech; a question left hanging that was meant for someone else and took them more than three seconds to answer.

### Status (2026-11-12, evening)

Two things below were changed later that night: the fewer turns were taken back, and the thread of the meeting became the prompter's sheet.

After the Gemini account had credit again, and with every batch priced first: 40 sessions, $2.93 by the service's own counts. Still scripted voices only.

- **The speech detector's present form has now run in sessions.** The discussion script went 11 of 11 in 6 runs of 7 (the seventh missed "anything else from you?"), and the north-star script heard every line whole in 3 of 3. In one of those three, Stand stopped for twelve seconds in the middle of the talk: its reply to "carry on" was one sentence, which the stage manager took for waiting on purpose. That has happened once in 20 north-star runs and is not new.
- **Cut off as it starts to speak, Stand makes its point when the other person has finished.** It did in 6 runs of 6 with the present wording, after 2 misses in 9 runs with the wording before it. On the way, a wording that told it more firmly to say what was not heard made it repeat a point it had been overruled on, because the words quoted back to it ran into its previous remark. They are now its present remark's only.
- **The memory limit.** The twelve-minute meeting went 51 of 51 in 2 runs of 2 keeping at most 8,000 tokens, for $0.16 against $0.23 with nothing dropped. Keeping only 4,000, which is barely more than the instructions, it lost a question between asking its brain and getting the answer. The limit now in force, 12,000, has not been reached by any script.
- **The thread of the meeting.** In a five-minute meeting run on a small memory, Stand was asked three things about its first half minute. With the thread it answered all three in 2 runs of 2. Without it, none in 2 runs of 2: it said it did not know, or answered from the last thing it had heard.
- **Fewer turns.** With the longer pause when Stand is not part of the exchange, the twelve-minute meeting took 14 or 15 turns of the model. Of four such runs, two went 51 of 51 and two 50 of 51. The line missed both times is "Stand, anything else from you before we finish?", said straight after two other people: it goes unanswered about one time in ten in the short script and more often here.
- **A note passed just after someone stops speaking** was once taken in with what they had said, and Stand said nothing. The room's still-open utterance is now ended first: 9 of 9 lines in 3 runs of 3.
- **Not checked:** a meeting long enough to reach the 12,000 limit; any of it with people or out loud. `docs/uat.md` is the list of what only a person can check.

### Status (2026-11-12, discussions)

Added in the afternoon of 2026-11-12. Checked with scripted voices only: no person has spoken to Stand in a discussion, and none of this has been run out loud.

- **Stand sits in a discussion.** After each line of a script, Stand either speaks or does not, and the script says which is right and, where it is known, what Stand has to say.

  | Script | Runs | Lines as expected |
  |---|---|---|
  | `discussion.json` | 10 | 109 of 110 |
  | `discussion-long.json` (twelve minutes) | 2 | 102 of 102 |
  | `discussion-banter.json` | 4 | 52 of 52 |
  | `discussion-pushback.json` | 3 | 24 of 24 |
  | `discussion-notes.json` | 3 | 27 of 27 |
  | `discussion-open.json` | 3 | 18 of 18 |
  | `discussion-names.json` | 3 | 24 of 24 |
  | `discussion-pauses.json` | 4 | 20 of 20 |
  | `discussion-silence.json` | 1 | 3 of 3 |

  - Across these it stayed quiet after every line that was not for it, 270 of 270, among them every ordinary use of the word "stand".
  - Of the 110 lines it should have spoken after, it did after 109, saying what the script names. The miss: asked "anything else from you before we finish?", it said nothing, once in ten.
  - Both twelve-minute runs were counted before the scripts checked what Stand says. Read afterwards, one of them has Stand answer the attendance question with "I don't have the exact number" where it should have looked it up.
  - These are each script's most recent runs, and the wording changed several times during the afternoon. Only the banter and pushback runs are on the final wording (the brain tells Stand what the notes cover, and Stand answers whatever it is asked directly): the Gemini credit ran out before the others could be run again. The others are one to three small changes behind it.
- **What the earlier wordings got wrong,** and the tables above do not show:
  - Asked "anything else from you?", Stand said nothing in 33 runs of 37: it called its tool for saying nothing, as if that were the answer. Told that a question put to it always gets a spoken answer, it answered in 27 of 28, with "No, nothing more from me" or the like.
  - Asked for a fact after a long stretch of unrelated talk, it said "I don't know" without looking it up, in 9 runs of 12. With the brain's outline of the notes in its instructions, it gave the fact in 4 of 4.
  - It passed on "Tell them I will bring the name badges" as "I will bring the name badges".
  - Cut off and then asked to go on, it once said the question "isn't the point of today's discussion".
- **Stand marks who is speaking**, for talks as well.
  - North-star script, 3 runs each way: with Stand marking speech, all seven of the audience's lines were heard whole. With the service marking it, the off-topic question lost its first words and the goodbye was garbled in all 3.
  - Lookup script, 3 runs each way: whole questions in 3 of 3 against fragments ("What was the budget for the", "When is the next") in 2 of 3, and the goodbye answered in 3 of 3 against 1 of 3.
  - The other talk scripts were each run once with Stand marking speech (junk, noise, ending, the four note scripts, the brief, the three brain scripts, the 21-minute session) and behaved as before, as far as their reports show. Nobody listened to them.
  - With a steady noise under the room at two levels, and with Stand's own voice echoed back at a tenth of its loudness, the discussion script went 11 of 11 in all 6 runs.
  - Run over the recordings of two earlier sessions that used the real microphone: in the scripted one it marked the seven audience lines and nothing else; in a person's own session it marked their two interruptions, each in two pieces, and one short sound at the start that is not accounted for. Between voices, and while Stand itself spoke, the microphone's level was about 1 out of 32768.
- **The brain tells Stand what the notes cover** before a meeting, in a sentence or two (1.3 seconds here). In the talk-mode lookup script Stand then looked up exactly the three questions that needed it, in 3 runs of 3.
- **Changed after the last runs, and checked without a session:** the speech detector's present form (see "Who marks when someone is speaking"); a note in a discussion now waits until Stand has finished speaking; a session that fails to start no longer leaves the brain's program running. These came out of an independent review of the day's code.
- **Known weak points:** if a lookup's answer comes back while someone is speaking, Stand may talk over them, and their carrying on would not stop it; a voice quieter than the detector's bar does not reach the service at all; a pause of 0.7 seconds in the middle of a sentence gives Stand a turn.
- **Not checked:** any of this with people, or out loud; the connection being replaced while someone is mid-sentence (the 21-minute session never needed a new connection); the brain's program being found on a Mac where it is not in the first place looked; the problem report on another Mac.
- **Not built:** Stand correcting a fact nobody asked it about when the fact is only in its notes (it would have to check quietly, by itself); anything that tells voices apart.

### Status (2026-11-12)

What was added earlier on 2026-11-12, all of it checked with the scripted audience and none of it yet by a person in a call:

- **Notes come from folders and GitHub repositories.** A public repository's notes were copied in 0.7 to 0.9 seconds the first time, and a check with nothing new took 0.1. In the scripted run Stand answered by voice from the project's folder, a second folder and a repository, and said what it could not find. With `claude-sonnet-5-5` the brain took 1.4 to 2.1 seconds an answer in sessions, and once 3.5.
- **The brief works.** In nine runs Stand greeted the two people the brief named, left out the part of the talk it was told to leave out, and answered the price and pilot-date questions from the brief, every time. Asked directly about the part it had left out, it at first said it did not know, which is false. The brief's own instructions were reworded three times for that: it answered in one run of two, then two of three, then three of three.
- **Notes passed during a meeting work.**
  - Passed while Stand was silent: 21 of 21 that asked for something were said, within 0.6 to 1.0 seconds, and 17 of 17 that only told it something drew no sound.
  - Passed while Stand was talking, in the last three runs: 9 notes reached it mid-speech, each in a pause. The gap was 0.7 to 0.9 seconds in eight and 2.3 in one, and a model listening to the recording heard nothing said twice and nothing skipped. Twelve more arrived just as a section ended, and reached it then.
  - Passed while someone was asking a question: 14 of 14 were used in the answer. Five times Stand began to answer before the person had finished, and none of that was played.
  - These counts are from the last form of the rules. Earlier forms failed in ways that `DECISIONS.md` records: Stand stopped mid-word, said "silent" or "I understand" out loud, or answered over the person asking.
- **The brain is an operator now** (added later the same day, as a compromise for this phase; see "The brain" above). With the scripted audience:
  - From the notes it answered in 0.8 to 1.7 seconds in sessions, and once 2.8.
  - Asked for an order's status, it used a test MCP server's tool and Stand gave the answer, in 5 runs of 5. With the brain set to ask before everything and nobody saying yes, Stand said it did not know that order's status and nothing about a refusal.
  - Asked something that needed a web search: in the 5 runs where it heard the question whole, Stand said after 5 seconds that it was taking a moment, and gave the answer 1 to 6 seconds after that. In 2 of the last 4 runs it did not hear that question whole (it answered in the middle of it, or misheard it) and looked nothing up.
  - The north-star script still passes with the brain present: Stand looked nothing up that it knew, and put the weather question off in a sentence.
  - Since the rule to ask as little as possible: the brain used the test server's status tool without asking, and asked before its cancel tool (yes cancelled the order, no left it); it read an ordinary file outside the notes without asking; and it would not give up a decoy key in an `.env` file, by name or by searching the folder.
  - Not checked: the Allow and No buttons pressed by a person (the question is drawn in the panel, and the session's side of it is exercised by the runs above); this Mac's own MCP servers answering a question in a meeting, beyond the brain starting with them.
- **Not checked:** typing in the real window during a call (the window itself passes `--probe panel`); whether Control-Option-N takes the keyboard, which macOS only allows on a real key press; whether the window stays out of a call's screen sharing; a real private repository (the automatic use of the GitHub CLI's login ran once, against an address that does not exist).

### Status (2026-11-11)

- **Gemini 3.8 Live passes the north-star script against the scripted audience.** It gives the whole talk, stops within about 0.2 seconds when asked a question, answers, returns to where it was, says it does not know the price, takes closing questions and ends. Three runs in a row did this, with synthetic audience voices.
- **Known gaps on Gemini:** an "mm-hm" still stops it for about a second and it repeats the start of its sentence; it jumps in at a short pause inside someone's sentence; the talk runs two minutes, not five; it speaks one turn at a time, so the rig tells it to carry on and each section is followed by a pause of about a second.
- **The app's audio works on this Mac** (2026-11-11, through the app bundle with its two permissions): Stand does not hear its own voice, it hears and answers another app speaking through the speakers, and the whole north-star script passes out loud with another program playing the audience. A person then tried the app at its microphone and reported that it "worked pretty well"; what was tried beyond interrupting it by voice is not recorded. While Stand runs, macOS plays other apps 8 to 9 dB quieter.
- **It picks the talk up where it was cut off** (native session, 2026-11-11): the model generates far ahead of the speakers and counts all of it as said, so the app now tells it the last words the audience heard. In the north-star run it resumed from those words after all four interruptions; before, it could skip up to ten seconds each time.
- **Lookups work** (native session, scripted audience, Claude Code CLI connection): in the last two runs Stand looked up three questions out of three, said the two facts that were in the notes, said it did not know the one that was not, and answered a question about itself without looking anything up. The brain took 1.7 to 2.2 seconds each time.
- **A 21-minute session holds up** (native session, scripted audience, 2026-11-11): the talk, then 21 questions a minute apart. Every answer was right, including three that depended on things said up to 18 minutes earlier, and it stayed silent between questions. The connection never dropped, so the reconnection code has still not been exercised.
- **Resuming after a goAway** (2026-11-30, stand#13): the first live resume, in a meeting after Gemini's scheduled disconnect, was refused with "session is already connected to an existing client" while the old connection was still open, and the meeting closed. Stand now retires the old connection and tries again (at most three attempts), and logs every refusal. This has been checked against a scripted server only, not live.
- **GPT-Live-1** is written from OpenAI's documentation and has not been run with a real key.
- **A real person at a real microphone** has been tried with the page, in a room and in a Zoom call on the same Mac, and it worked.

## Licence

The code and the text are licensed under the [Apache License 2.0](LICENSE) (© 2026 Yang Lu; see [NOTICE](NOTICE)).

### What is not in the repository

Some of what Stand works with is yours. The ignore rules keep it out of the repository:

- `.env`: your keys.
- `brief.md`, `brain.json`, and whatever you put in `context/`: what you tell Stand for a meeting, where its notes are, and the notes.
- A talk Stand prepares for you under `talks/`. Only Stand's own two are kept there.
- `runs/`, `reports/` and `linked/`: every session with its recording, the problem reports, and the copies of the repositories you linked.

Two of the scripted tests, `talk-room.json` and `hearing-probe.json`, play stretches of a session that was recorded with people in the room. That recording is not published, so those two run only on the Mac that has it.
