# SpeechCast Live

SpeechCast Live is a continuous voice session on a local stack: Speech Runtime transcribes the
microphone on this Mac, a floating panel shows what is happening, and each finished phrase goes to
one place — a control word to the session itself, a built-in command to a document or to the
configured screen tool, or anything else to an ACP agent (Codex, OpenCode, a custom adapter) chosen
for the session. SpeechCast stays the ACP client: the agent brings its own model, authentication,
tools and approval policy.

## Invariants

- **One session owns the shared speech capture.** The launcher command, the menu bar item and the
  Settings pane reach the same `LiveCoordinator` on `AppCore`, which claims `SpeechVoiceCapture`
  as `.live`. A new process starts with no Live session and no grant.
- **Nothing listens before a consent.** Every start asks, and the question lists what the session
  will use: local transcription, the agent adapter, its working directory, and Computer Use when it
  is on. "Text Only" opens the session without the microphone.
- **A control word never reaches an agent, and it is matched whole.** `LiveIntent.parse` recognises
  "stop", "pause", "resume", "recap" and the other control phrases only as the entire utterance;
  "не стоп" and "continue writing" are ordinary text. `LiveRouting` is the one place that says
  where a phrase goes.
- **A running turn belongs to one generation.** Stop, Pause, a new phrase or a settings change
  invalidates it: the turn is cancelled through ACP, pending approvals are withdrawn and their
  dialogs leave the screen. Nothing resumes after the app quits or the Mac restarts.
- **A correction is a cancel, not a queue.** A phrase that arrives while the agent is working
  cancels the running turn and is sent as the next prompt of the same agent session. What the agent
  already did stays done; Live never promises an undo of an action another program took.
- **The capability grants never travel.** `livePreferences` is one defaults value, excluded from
  backups with a reason; the agent, its folder, its MCP servers and Computer Use have no
  `settings.json` key. The screen scope (`targetBundleID`, allow and deny lists) mirrors into the
  file as `live.*`, because it narrows what Live may look at and grants nothing by itself.
- **No audio, screenshot or field content is stored.** Audio goes to Speech Runtime and nowhere
  else, screen content is read for one command and dropped, and the transcript lives in the Agents
  record like any agent conversation. The one exception is the TextEdit draft, a file the user
  asked for.
- **Sensitive input stops at this Mac.** `LiveScope.sensitive` keeps a phrase that looks like a
  password, key or card number out of every downstream path, and the answer says so.

## A session

`toggle()` is the only entrance. With no session it asks consent, then `open` shows the panel,
starts the watchdog, connects the agent and opens audio if Start Listening was chosen.
Text Only asks for microphone consent when the microphone is first enabled. With a
session, or while the consent question is up, it stops: `stop()` interrupts the turn, closes the
agent session once it is idle, releases the microphone, removes the monitors and hides the panel.

The watchdog runs every 500 ms. It ends the session after the inactivity timeout and whenever a
grant changed in Settings (`changesGrants`: agent, folder, tool servers, Computer Use), because what
leaves this Mac was consented to once. A changed scope (`changesScope`: backend, control mode,
target app, allow and deny lists) revokes the screen grant and cancels pending local actions.
Changing the selected Computer Use server or crossing into a preview mode with a Computer Use
grant ends the session. Guide and Dry-run never pass the Computer Use server to an agent.

Esc Esc within 0.6 s ends the session from any app, including one that is not responding. It is the
emergency exit: no voice, no click on a panel, no agent involved.

## Where a phrase goes

`LiveRouting.route` decides before anything runs:

| Phrase | Goes to | Needs |
| --- | --- | --- |
| "stop", "стоп", "остановись", "дальше я сам" | the session: Stop | — |
| "pause", "подожди", "погоди" | the session: Pause | — |
| "resume", "продолжай" | the session: Resume | — |
| "recap", "покажи что ты уже сделал" | the agent's own recap, or the built-in list | an agent for the agent form |
| "what's on screen", "что на экране" | one inspection of the target app | a backend |
| "show me …", "подсвети …", and any press or type in Guide mode | a highlight, never an input | the Freefall client |
| "draft in agents", "передай агенту" | the staged draft | no agent configured |
| anything else, with an agent | the agent, as a prompt | a connected session |
| anything else, without an agent | the built-in commands (`LiveIntent.steps`) | — |

Text typed into the panel takes the same route.

**Pause and Resume.** Pause cancels the running turn and remembers whether there was one; Resume
sends `LiveAgentSession.Prompt.resume` in the same agent session, so the agent keeps everything it
already did. Resume without a pause asks a connected idle agent to continue. While paused, the
microphone listens for Resume and Stop. Other phrases and typed requests are ignored until Resume.

**Recap.** With an agent, the running turn is cancelled and the agent is asked to list what it did
without acting; the answer is spoken. Without one, Live speaks the built-in steps it completed.

**Correction on the fly.** `LiveAgentSession.send` while the agent is running stores a pending
prompt, silences the answer of the cancelled turn and calls `session/cancel`; when the session
reports ready, the pending prompt is sent. A permission request and a failed turn are each
announced once.

**Startup.** An adapter needs seconds to start. Phrases spoken meanwhile wait in `startupQueue` and
are sent in order as one prompt once the session is ready and unpaused. This prevents a second
startup phrase from cancelling the first one.

## The speech loop

`LiveAudioCoordinator` owns one stream session on Speech Runtime (`SpeechRuntimeTranscriber`):
16 kHz float audio in 100 ms uploads, finals polled from the stream's events. The runtime ends an
utterance after 320 ms of silence, which is what makes a continuous session possible without a
push-to-talk key; `speechSensitivity` only moves the client's own voice threshold.

While the synthesizer speaks, and for 800 ms after it stops, the recognizer receives silence
instead of the microphone: the capture path's echo cancellation is not trusted to keep the agent's
own answer out of its next prompt. Two things keep that window short:

- **Barge-in.** `LiveBargeInDetector` watches energy. Voice during an answer stops the synthesizer
  at once, and the last second of held-back capture is handed to the recognizer, so the words the
  user started with are transcribed too. "Automatic Interruption" switches the voice trigger off.
- **Spoken answers are short.** `LiveSpeechText.speech` strips code fences, inline code, links and
  markup from the agent's last message and cuts it at a sentence end within 500 characters.

Live keeps listening while the agent works: a phrase is a correction, a pause or a stop, never
something queued behind the answer.

## Agents in the loop

Choosing an agent in Settings › Live is opt-in; without one every phrase stays on this Mac.
`AgentCoordinator.startLiveAgent` resolves the adapter, scans for installations when the Agents
window has not been opened yet, builds the folder, the granted MCP servers and the Computer Use
server from the Live preferences, inserts the session at the top of the list and starts it with no
prompt. The session is marked Live-driven: the Agents window shows the whole conversation, and the
activity panel leaves it alone while Live speaks for it. `stop()` closes it once its turn ends.

The panel's states mirror `AgentSession`: connecting and reasoning are Thinking, a tool call is
Working, a Computer Use observe call is Observing Screen, a control call is Controlling Mac, a
permission request is Waiting for Approval — announced by voice once, with "Open Agents" the one
way to answer it — and sign-in or failure is Error. Progress comes from the agent's own plan.

Without an agent, Live writes the conversation to an Agents row itself (`liveUser`, `liveReply`,
`liveTool`, `liveState`), and "Draft in Agents" hands the last request over as a new task, so a
session that outgrew the built-in commands continues with an agent.

## Built-in commands

**Document.** "Create a document with text …" and "append …" write a new version of a Live-owned
draft under `Application Support/Live Drafts/` and open it in TextEdit; "undo" reopens the previous
version. Each version is a new file: nothing of the user's is edited, and an append refuses a draft
that changed since Live wrote it. Every version asks "Allow once" first; Dry-run and Guide answer
with a preview and open nothing.

**Screen.** `LiveComputer` runs the chosen backend for one command at a time:

| Backend | Inspect | Act |
| --- | --- | --- |
| Freefall client (`freefall-client`) | `elements --app` | `press #N`, `type #N "…"`, or a highlight in Guide; see [live-freefall.md](live-freefall.md) |
| Peekaboo | `inspect_ui` over its MCP server | read-only |
| A custom stdio MCP server | its `inspect_ui` | read-only |

| Control mode | What a press or a type does |
| --- | --- |
| Ask | nothing: the action is unavailable, and only inspect works |
| Guide | becomes a highlight; nothing is ever sent |
| Dry-run | Freefall validates the command and reports the plan; no input is sent |
| Background | Freefall acts on the named element without taking the pointer or the keyboard |

The first command of a session asks "Let Live inspect this app?" with the app and the backend's
path; the grant then lasts for the Live session. Each actuation asks again with the bundle id, the
control and the exact line. Before acting, Live reads the table once more and refuses when it
changed; after acting it reads it again and reports when nothing changed. A control that is
missing, or one of several with the same name, is reported and never guessed.

**Local advisor.** Without an agent, a question can go to an installed local planner (Ollama, LM
Studio or another OpenAI-compatible server on loopback) named in Settings; its text is spoken and
never executed.

## The panel

`LivePanelController` shows one non-activating panel built from `LivePanelState`: a status mark, the
last transcription, the current action, the agent and backend, a level meter, mute and pause
buttons, an input field and — only without an agent — "Draft in Agents". Its ten states are
Listening, Thinking, Speaking, Observing Screen, Working, Controlling Mac, Waiting for Approval,
Paused, Reconnecting and Error. Every question Live asks goes through `DialogController`, and a
caller that stops waiting takes its dialog off screen.

## Settings

Settings › Live has Agent (adapter, working folder, MCP servers, Mac Control), Voice (Speech
Runtime model, language, spoken answers, voice, speed, sensitivity, automatic interruption,
inactivity timeout, local advisor), Local Commands (backend, control mode, target application,
allowed and blocked apps), Privacy, Diagnostics and the command shortcut. The pane runs in the
Settings process and reads the adapters through `MainAppLink`, so `SettingsProcessController`
rescans adapters when Settings opens. `AppSettings.livePreferences` is one JSON value; see
[settings-file.md](settings-file.md) for the keys that mirror and [backup.md](backup.md) for why
the rest does not travel.

## Verified on this Mac

The 2026-12-19 pass used the signed Debug app, the real Speech Runtime (`gigaam-v4-rnnt`), Codex
through `codex-acp` and the upstream Freefall client. This Mac has no microphone input, so speech
was synthesized with `say`, streamed into the real capture path in real time by the Debug-only
`SPEECHCAST_LIVE_WAV` hook, and transcribed by the same Speech Runtime session a microphone uses.
Approval dialogs were answered through Accessibility.

- **Latency.** A final arrives about 0.35–0.45 s after the last word (320 ms of endpointing
  silence, about 60 ms of recognition, the rest delivery); Stop, Pause and Resume act in the same
  second. Codex answered a one-sentence question in 5–8 s and created files in 8–17 s. A Freefall
  inspect, press or highlight completed within a second of its consent.
- **Built-in path.** Create and append opened two TextEdit versions after "Allow once"; pause,
  resume, recap and stop ran by voice; a spoken Stop withdrew a pending approval; Esc Esc ended the
  session.
- **Agent path.** The first phrase waited while the adapter started and was then answered; a
  spoken correction arrived while Codex was working and was answered in the same session; pause
  cancelled the turn and resume continued it; the recap listed both the interrupted task and the
  answer; Stop ended a running turn.
- **Barge-in.** "Подожди" spoken over a 23-second answer stopped the synthesizer within about half
  a second and was transcribed whole.
- **Freefall.** Inspect listed TextEdit's controls; "нажми 5" was previewed in Dry-run, clicked for
  real in Background after its approval (the Calculator display read 5) and only highlighted in
  Guide, with one inspection consent for the session.

Not exercised: the agent's Waiting for Approval state (Codex in its current configuration asked
for nothing), the Peekaboo and custom MCP backends, the local advisor (no local model server is
installed), and any microphone, since there is none to record.

The 2026-12-20 pass repeated the correction with Codex, verified that a document command during
Pause opened no dialog, and checked that a recap withdrew a pending approval. Create, append and
undo produced three verified draft versions. OpenCode connected over ACP and reported the
provider’s free usage limit. SpeechCast Dev had no Accessibility or Screen Recording grant.
The standalone Freefall and Peekaboo clients were tested separately against a disposable text field.

## Not implemented

- **No cloud realtime.** Nothing talks to a hosted speech or realtime model.
- **No Drive mode and no native steering.** Live never moves the pointer, holds a key or types into
  the frontmost app, and it does not steer a running agent turn with streamed audio; a correction
  is a finished phrase.
- **Interim text is the agent's.** While the agent streams, the panel shows the tail of its last
  message; Speech Runtime emits finals only.
- **Freefall is found, not installed.** Settings reports when the client is missing; it downloads
  nothing.

## Debug hooks

Debug builds read three environment variables and no shipped build does: `SPEECHCAST_LIVE_WAV`
plays recorded speech where the microphone would be (`a.wav:b.wav`, `wait=2` keeps silence),
`SPEECHCAST_LIVE_LOG` writes a timestamped line for every state change, and
`SPEECHCAST_LIVE_AUTOSTART=1` starts Live at launch.
