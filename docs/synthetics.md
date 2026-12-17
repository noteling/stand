# A Synthetics employee speaks through Stand

In this optional mode Synthetics supplies the employee's identity, memory, substantive answers and
commitments. Stand handles live audio and turn timing. There is no second Stand prompter or watch,
and Stand's notes, web settings and Claude setup do not become another source of answers.

The first increment joins a discussion (Attend, with no prepared Stand talk). Ordinary Stand modes
and the default settings are unchanged.

## Connect an employee

Install Synthetics into the Python environment you select. Provision its `stand` channel key and
explicitly enable meetings for that employee home with `floor.json` containing `{"enabled": true}`.
See Synthetics' [Floor contract](https://github.com/noteling/synthetic/blob/main/docs/floor.md).
The key is an adapter credential, kept in a private file; it is not a model-provider API key.

In Stand's own `brain.json`:

```json
{
  "connectionMode": "synthetics",
  "syntheticsPython": "/absolute/path/to/venv/bin/python3",
  "syntheticsHome": "/absolute/path/to/employee-home",
  "syntheticsKeyFile": "/absolute/private/path/stand.key"
}
```

Write the meeting's purpose in the usual brief and choose Attend. Stand starts
`python -m synthetics --home HOME floor attach --key-file KEY` and waits for the employee's ready
persona. A busy employee can yield its existing work first. Startup is bounded; a refused, disabled,
unavailable or ended employee fails closed rather than turning into ordinary Stand.

Stand still uses its own configured Gemini voice account. The employee's reasoning connection and
usage belong to Synthetics. Floor currently requires its persistent Claude meeting executor; the
configured gateway and Codex ordinary-work adapters do not yet provide that meeting capability.
This integration does not change a live employee's model, settings, opt-in or service.
The voice app's incidental provider routing/key environment is excluded from the Floor child; model access
comes from the employee's saved CLI setup. An employee work session cannot launch this host adapter by
stripping its own run fence through Stand.

## Optional Mac launch links

Leave this off unless you trust other apps and links on this Mac. These
manual shortcuts have no caller check or confirmation dialog. A link can
start listening with the configured employee or end **any** current session,
including a panel or IPC session. Never use links for automated cleanup.

To enable both actions, add `"allowLaunchURL": true` to the employee configuration
above. Use the JSON boolean, not a string or number. In a packaged installation
the files are normally `~/Stand/brain.json` and `~/Stand/brief.md`.

- `open 'stand://attend'` requests Attend from idle, even if the panel remembers
  a prepared talk. Finish editing and saving the brief first. Stand reads the
  UTF-8 file afresh; an empty file works, a missing or unreadable one does not.
  Microphone permission, voice setup and employee checks still apply.
- `open 'stand://end'` requests stop. During startup this cancels the attempt;
  a pending permission prompt or connection may take time to finish before
  Stand returns to idle. A second start while busy is ignored.

Send one exact URL at a time, without a trailing slash, query or fragment.
Never put the brief or credentials in a URL. A successful `open` does not
confirm Stand joined or stopped; check the panel. These links do not control
Zoom. Remove the flag or set it to false to disable both links. This does
not stop a running meeting; use the panel to end it.

## Session-bound control (Mac 0.3.1)

With the same explicit Synthetics configuration and `allowLaunchURL: true`
at app startup, running Stand also listens on `~/.stand-ipc/control.sock`
(Unix stream, directory 0700, socket 0600). Restart after changing the flag.
Stand rechecks opt-in and the exact expanded employee home on each request
and again before connecting. If disabled mid-session, use the panel to stop.
No socket is started by default. There is no network listener or app launch.

Send one UTF-8 JSON object (at most 4096 bytes within one second), then
shut down the write half. For example:

```json
{"action":"attend","home":"/Users/example/employee","meeting":"stand-174a5dfa-e442-4a26-8620-fcb037c9d827"}
```

Use a fresh random lowercase UUIDv4 prefixed with `stand-` for each attempt.
Stand reads its saved brief just as for manual Attend. It only accepts from
idle and passes this ID to Floor. Send `"action":"end"` with the **same**
home and ID to cancel startup or stop that session. This cannot end a
manual or different session. The panel can still stop any session.

The reply is one line: `accepted` means startup or stop **requested**, not
connected or stopped. Refusals: `busy`, `mismatch`, `disabled_or_wrong_home`,
`brief_unavailable`, `reused` (including failure to reserve the ID), `invalid`
or `unavailable`. Missing reply means unknown; never fall back to a URL.
Empty ID files in the private directory prevent reuse across restarts,
including after busy refusal or cancellation arriving first. Keep them.
The ID prevents accidental cross-session cleanup, **not** access by other
processes running as this user: they can read the IDs, send commands or
change the files. Neither path accepts a brief or key from the caller.

## Who controls speech

The voice must ask the employee through `look_it_up` before every substantive response, including an
introduction or a simple answer. This call is explicitly blocking. The
[provider protocol](https://github.com/googleapis/googleapis/blob/master/google/ai/generativelanguage/v1beta/content.proto)
defines `BLOCKING` as waiting for the function response; the application also gates playback itself.

With the default settings, only a matching current employee response permits one voice turn. Audio
and speech text generated without that permit are withheld. A new request, interruption, reconnection, panel correction,
hush, failure or completed response invalidates it. A completed tool-call generation while the
employee is still thinking does not invalidate the pending request. Timeouts do not produce a
spoken fallback. Losing the employee connection ends the voice session.

A `look_it_up` that arrives while the employee is still answering another one is not turned away
(stand#18). The newest question wins: the one under way is superseded, its call answered quietly at
once and its answer dropped when it lands (logged by length only, the permit left alone), and the new
question holds the permit and waits, unsent, until the employee's call returns, so Floor never has two
asks from Stand at once. A third replaces the waiting one. A waiting question is dropped unsent, with
one quiet answer to its call, if its own limit runs out (nothing is given up), if its human hushes
Stand, or, with no answer, if the connection is resumed. Every call is logged `lookup_call` with its id
as it arrives, in every mode; then `lookup_superseded`, `lookup_replaced`, `lookup_sent`,
`lookup_answer_superseded`, `lookup_waiting_expired` or `lookup_dropped_hush` say what became of it.

When someone in the room starts speaking while the employee is answering, the permit is revoked and the
answer, when it lands, is not said (no old answer is ever played). If room speech was what revoked it,
and no hush, failure, newer question or reconnection came since, the call gets one response that gives
the voice model a turn (`WHEN_IDLE`): "The room spoke before the employee's answer arrived, so none of
it was said. If the room still wants something from the employee, call look_it_up now with the question
as it stands. Don't answer it yourself. Otherwise stay silent." The answer's words never go to the voice
model; `lookup_answer_overtaken` logs its length and `lookup_reask_prompt` the question it answered. A
permit already lost to a note keeps the quiet response. With the sheet in force, a turn the voice model
takes on that prompt may play from the sheet, as any idle turn may.

If a turn of the voice model's own was blocked while the call was outstanding, its history holds that
turn as said, so the prompt adds "Nothing you said yourself since then was heard either." after the
first sentence. If that blocked turn is still in progress when the answer lands, with none of it played
and nothing of Stand's still being heard, the prompt goes `INTERRUPT` so the voice gets it at once;
otherwise `WHEN_IDLE`. Right after `lookup_reask_prompt` (detail: the question,
unchanged) comes `lookup_reask_scheduling`, detail `INTERRUPT; blocked since call: yes` or
`WHEN_IDLE; blocked since call: yes|no`. A turn is never told it was blocked at the moment it is blocked (a limit: it may still finish its
sentence before the prompt comes). How the service treats `INTERRUPT` on a `BLOCKING` call is unproven;
if it errors or closes the session, the fallback is the added sentence alone.

### Opt-in meeting sheet (trial)

`brain.json` `"syntheticsSheet": true` (off by default; without it everything above holds unchanged)
asks the employee, before the voice connects, for a short sheet of stable facts it is willing to have
spoken without a re-check (`prompts/synthetics-sheet-request.txt`; NONE means no sheet). Stand waits
up to 45 s for it and goes on without a sheet if none comes; the run logs `synthetics_sheet` with
which happened: `none: no sheet after 45 s` when the wait ran out, or `none: the sheet request failed
after N s: <what failed>` when the request failed sooner; a sheet longer than 1500 characters, or
one that starts with NONE or NOT FOUND, is dropped. With a sheet, the guarantee above changes in one
way: a voice turn may also play while no look-up is outstanding, that is, while the employee is not
answering anything. The code does not check what such a turn says or when it is said; only the voice
instructions (`prompts/synthetics-voice-sheet.md`) keep it to the sheet and send commitments,
agreements and opinions through `look_it_up`. Every such turn is logged `from_sheet` once its playback
has run out, or as `from_sheet (cut off)` with the words generated so far when it is cut, and passed to
the employee as spoken, so off-sheet lines can be counted. The sheet is written once before the meeting
and can't be replaced during it.

The sheet request carries `"purpose":"sheet"` on its `ask` line (Floor ignores keys it doesn't know).
After such a request the employee may withdraw its sheet with one Floor line,
`{"v":1,"type":"sheet_withdrawn","meeting":ID}`. The withdrawal is final for the meeting: from then on
the default guarantee above holds again, so no turn plays without a matching current response. A sheet
turn the room is hearing at that moment is cut at once, as hush cuts it, and passed to the employee as
spoken with its cut time; a turn a response permitted plays on. The voice is told once
(`prompts/synthetics-sheet-withdrawn.txt`) and the run logs `synthetics_sheet` `withdrawn after N sheet
turns`. The old sheet stays in the voice's instructions, because a resumed connection keeps its setup:
the gate, not the voice, keeps the sheet's words from being played unasked, and a turn a response
permitted could still echo them. A `sheet_withdrawn` that comes while the sheet request is still
unanswered, or in the same read as its answer, is held: the answer then installs no sheet, the voice
never gets it, and the run logs `withdrawn before the sheet was in force`. A `sheet_withdrawn` never
ends the meeting: a duplicate, one with no sheet in force (setting off, NONE, no sheet in time), and
one naming another meeting or none are each logged as ignored and change nothing else. Floor does not send the line yet; until
its side ships (Codex owns it, after #130) this path is dormant.

A sheet fact the room has contradicted is never to be said from the sheet (stand#21). The sheet
instructions say so, and Stand also pauses sheet turns when a room turn passes with nothing said: once
someone has spoken and the voice then calls `nothing_to_say` with no sound and no look-up since that
speech, no sheet turn plays until the employee answers a question asked after the pause. By then the
employee has had every heard line before that question and could have withdrawn the sheet. The voice
is told when the pause starts (`prompts/synthetics-sheet-paused.txt`) and when it ends
(`prompts/synthetics-sheet-resumed.txt`), and the run logs `sheet_paused` (detail: the reason, `kept_quiet room
turn`) and `sheet_resumed` (detail: the call id that ended it); a resume refused because the sheet was
withdrawn logs nothing new. An answer to a question asked before the pause, a failed or
timed-out look-up, and a superseded one don't end it; a withdrawal ends it for good. Not covered: a
correction folded into a turn the voice does answer, since the gate can't see content. How often the
pause fires in real chatter is unmeasured; in the kit it fired in 1 of 40 sessions.

### Meeting language (opt-in)

`brain.json` `"syntheticsLanguage": "en-US"` (a BCP-47 code; empty or absent by default, and a value
that isn't a code is ignored) says what language the meeting is in. Only an employee's voice uses it;
ordinary Stand, and an employee's voice without it, send the same setup and instructions as before.
With it the voice's instructions get one paragraph (`prompts/synthetics-voice-language.md`): the
meeting is in that language, hear and speak it, write every `look_it_up` question in it, and a word
that sounds like the employee's name is probably the name. The input transcription is set up with the
code as `languageCodes` and the employee's name and aliases as `customVocabulary`. The run logs
`synthetics_language` with the code, the language and those words. In employee mode each fragment of
the room's speech is logged `heard_language` with the language code the service gave it, setting or
not, so a run can count what language each heard line was taken as. The room's words still reach the
employee unchanged, as heard lines.

What the service does with this is known only from live runs. Its documentation says a native-audio
model like `gemini-3.8-live` takes no `speechConfig.languageCode` and that the system instruction is the
way to restrict the language it speaks; `customVocabulary` is documented for this model; `languageCodes`
is in the API's schema, but language selection is documented only for the transcription model, so this
model may refuse it, ignore it, or honour it. Meeting terms (a project called M2) aren't given: Stand has
no source for them, and a list made for a test would only make the test pass.

### Answers played as written (opt-in)

`brain.json` `"syntheticsVerbatim": true` (off by default; anything but `true` is off) makes the room hear
the employee's answer exactly as it wrote it. Only an employee's voice uses it; ordinary Stand, and an
employee's voice without it, send the same instructions and play the same turns as before.

With it, an answered `look_it_up` goes back to the voice model `SILENT`: it learns the answer and is
not asked to say anything. The answer is spoken instead by Gemini's text-to-speech model
(`gemini-3.8-flash-tts`, streamed, in the session's voice: the live and speech models share voice names)
and played through the same path as the voice's own speech. Stand takes out only Markdown symbols
(headings, bullets, quote marks, `**`, `*`, `` ` ``, and a link's address); it never shortens, reorders
or rewords. The voice's instructions have their relay sentence ("voice only that response, briefly and
naturally…") replaced by `prompts/synthetics-voice-verbatim.md`, which tells it the response is played
directly and must not be repeated or paraphrased. From the answer until the last of the speech has been
heard, nothing the voice model says itself is played; the permit the answer gave is spent on the speech.

Hush, the voice model's interruption, someone starting to speak, a panel note, a new look-up and the end
of the meeting stop the speech at once: what had not sounded is dropped (`verbatim_cut`), and the
employee is told its words were cut, with the time. A replaced voice connection doesn't stop it. If the
speech fails before its first sound, nothing is said in its place (`verbatim_failed`) and the employee
is told it wasn't spoken. The run logs `synthetics_verbatim` at the start, then for each answer
`verbatim` (the text sent), `verbatim_start` (seconds from the answer to the first sound) and
`verbatim_played`. Sheet turns are unchanged: the voice model says them itself.

What the speech service does with this is known only from live runs: whether it accepts the request
with Stand's key, how long the first sound takes, how close its voice is to the live one, and how it
pronounces names. The streamed reply's framing (`data:` lines carrying `step.delta` audio events) is
taken from the documentation's SDK examples, not from a recorded reply.

### The employee's own line: `say` (opt-in, stand#30)

`brain.json` `"syntheticsSay": true` (off by default; only a JSON `true` turns it on) lets the employee
say one line it chose itself, for example between unmuting and muting in a call. Stand's `begin` line then
carries `"accepts":["say"]`; Floor sends `say` only when `begin` listed it. Without the setting the wire
is as before, and a `say` is an unsupported line that fails the meeting.

```json
{"v":1,"type":"say","meeting":"M","id":"S","text":"One line, as written."}
{"v":1,"type":"say_done","id":"S","outcome":"played","played_s":2.41}
{"v":1,"type":"say_done","id":"S","outcome":"cut","cut_at":1.12,"reason":"room_spoke"}
{"v":1,"type":"say_done","id":"S","outcome":"failed","reason":"tts: <what failed>"}
{"v":1,"type":"say_done","id":"S","outcome":"refused","reason":"busy|wrong_meeting|not_ready|empty"}
```

Every `say` gets exactly one `say_done`. The line is spoken the way an answer is with
`syntheticsVerbatim` (same speech model and voice, Markdown symbols out, never reworded), whether or not that
setting is on. The voice model is told the line was said (`prompts/synthetics-said.txt`) and none of its
own speech plays until the line has been heard. `played` comes when Stand's audio timeline runs out, not
when the speech stream ends; `played_s` and `cut_at` are seconds of sound. Hush, someone starting to speak
(or the voice model's interruption), a panel note and the end of the meeting cut it (`hush`,
`room_spoke`, `note`, `meeting_end`). A `look_it_up` that comes while it plays doesn't start: the call is
answered at once, quietly, and logged `lookup_dropped_say`. A `say` is refused, never queued, when Stand
is already sounding something (`busy`), names another meeting (`wrong_meeting`), the session isn't open
(`not_ready`), or has nothing to say once Markdown is out (`empty`). A `say` without an `id` fails the
meeting. The run logs `synthetics_say`, then `say`, `say_start` and `say_done` for each line; the
employee's journal gets its `spoken` observation as for any answer.

`played` is Stand's timeline, not a measurement at a listener: a call adds its own output and network
delay. What the employee does with `say_done` (how long to wait before muting, how long to wait for it at
all) is its own.

Without `syntheticsVerbatim` the voice may deliver the employee's response naturally, without adding
claims or promises. The playback gate checks provenance and lifecycle; it cannot prove semantic fidelity
inside a permitted turn. Live voice paraphrasing, ASR accuracy and real audio need their own evaluation. Durable promises
still pass Synthetics' `floor_accept` checks; voice output alone does not create employee work.

## What is retained

Heard words, generated speech, completed playback intervals and panel notes flow to the employee's
meeting journal through Floor. Room speech stays unidentified; a panel note is a separate source.
An interrupted interval carries its generated text and a cut time, rather than claiming all its
words were heard. Playback records use Stand's audio timeline, not independent measurement at a
listener's ears. The employee compacts the meeting afterwards using its normal wrap and summary path.
Synthetics journals have no automatic expiry. Stand also keeps its usual local run artifacts.

## Verification without a live employee

```sh
swift build --package-path mac
mac/.build/debug/Stand --probe synthetics --fixture-python /absolute/path/to/python3
python3 mac/scripts/check-synthetics.py --synthetics-source /path/to/synthetics
python3 mac/scripts/check-synthetics-compat.py --base origin/main
```

The native probe drives the real session controller with deterministic voice and employee connections.
It checks withheld independent audio, one correlated response, stale boundaries, failure, observations
and the ordinary Stand path. Protocol fixtures cover malformed/refused startup, old response IDs,
wrong revisions, cancellation and process failure. The Python driver runs the actual Floor process on
temporary homes with a fake headless model and verifies the final journal, wrap and released idle hold.
The compatibility check compares ordinary instruction bytes against an isolated Git baseline.
These checks use neither provider inference nor audio hardware. Supplying your own home to the
low-level `--floor-home` probe uses that home's configured executor and can consume model usage.

`VoiceConnection` and the optional session factories are maintained integration seams: a different
voice transport or employee connection can use the same controller. PCM rates and the current voice
wire adapter remain Stand-specific. Speaker identification, autonomous joining, prepared employee
talks and a panel for confirming commitment IDs are later work.
