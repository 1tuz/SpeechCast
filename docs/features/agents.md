# SpeechCast Agents

SpeechCast Agents runs installed ACP agents — Codex, Claude Code, OpenCode, and any custom
adapter — as child processes over stdio, in the main app. SpeechCast is the ACP client only: it
shows the conversation, answers permission requests, and passes MCP servers the user picked. The
agent brings its own model, authentication, tools and approval policy; a working directory or a
Git worktree restricts nothing.

## Invariants

- The main process owns sessions; the Settings process never starts one. Closing the window
  leaves tasks running; reopening it restores where you were — the previously selected session,
  with the new-task screen only when nothing was selected — and locates executables with one
  cached handshake behind the new-task screen. Nothing sends a prompt, signs in,
  downloads a runtime or starts a model except through an explicit task.
- **Nothing launches a disabled adapter.** `enabledExecutable` is the one "enabled and installed"
  fact every start and resume asks. Sessions of a disabled adapter stay listed, with the reason
  on the row.
- **Adapter state never deletes history.** A disabled or removed adapter's records are kept on
  disk and relink when the adapter returns (custom ids derive from the title, so re-adding under
  the same name relinks). Only Forget Session deletes, and it asks first.
- **History persists a bounded transcript and the granted server names locally, and nothing
  else.** The channel's Application Support directory keeps `agent-sessions.json` (at most 100
  records: local id, harness, folder, agent session id, titles, timestamps, the launch line, and
  the granted servers — names, commands and arguments only) and one transcript file per session
  under `Agents/`: the last 400 transcript items with tool text — input, content and output —
  capped at 16,384 characters, and oversized media elided. No approval answer, no stderr, no
  server environment and no credential is ever written by this feature. Agents keep their own
  history besides.
- **The capability grants never travel.** `agentHarnesses` (custom adapters and enable flags) is
  defaults-only: no `settings.json` key and excluded from backups, because an import must never
  decide which program this Mac launches. `agentComputerUse` (the preferred Computer Use server)
  mirrors into `settings.json` as `ai.agentComputerUse` so both processes read the same name, and
  is excluded from backups for the same reason — and the stored name alone grants nothing: every
  session confirms with "Allow once" before anything is granted.
- SpeechCast answers an ACP permission request only after an explicit selection, and answers
  malformed ones cancelled at once. It advertises no filesystem or terminal capabilities; any
  other incoming request receives method-not-found.
- A session's header, sidebar row and menus state one session's own facts — its grants, its
  handshake, its resume blockers — read-only; the only editable grants are a new task's.

## The window

Open **SpeechCast Agents** from the launcher (`command:speechcast-agents`), a hotkey, the app's
menu-bar item, or the voice phrase. It is a titled `AppWindowController` window on the shared
`SidebarSplitViewController`, autosaved as `SpeechCastAgents`.

The sidebar splits into **Active** and **Recent**: Active holds sessions that are busy or
connected — running, connecting, awaiting approval, controlling the Mac, or a ready session
waiting to be used — and failed and sign-in sessions stay Recent under their own state glyph.
"Active" promises work in flight, not a crash. Rows show the state glyph (a pending approval
turns the glyph itself into the raised hand — one mark, not two), the task title, harness,
folder, relative last-run time, and the resume blocker ("Adapter off", "Adapter not installed")
when there is one. A search field filters by title, harness and folder; Escape clears it and
closes the window when it is already empty. The row's context menu and the header's actions menu
share one list: Resume (only when `AgentResumePolicy` says the session can), Stop while running,
Close Session while busy or connected, Forget Session… otherwise, Reveal in Finder, and Remove
Worktree… for a managed worktree.

With nothing selected the right side is the new-task screen: a heading, the composer, and the
recent projects as capsules beneath it. A session's view is the header, the plan card, the
transcript, the approval card when a request is pending, the reconnect bar when one is offered,
and the composer.

### Transcript

An agent reply renders as Markdown with code blocks; a thought is quiet until expanded, then
wears the chat's reasoning treatment (proportional secondary text beside a quote bar). Tool
calls are collapsible rows at a fixed height: kind glyph, title, a "Mac control" badge when the
call actuated, a spinner or checkmark, and — expanded — the input and output in code font,
file diffs, and location chips that open in Finder. A plan renders as a card pinned above the
transcript so it stays visible while the agent works. A user message keeps its staged pictures
as thumbnails. Statuses read by consequence: a failure keeps its card, a stop reason,
cancellation or informational note is a quiet line, and `end_turn` renders no row at all. The
transcript follows its tail while the reader is already there for anything the agent adds, and
forces the tail only for a message the user sends; a jump disc returns to the bottom.

A pending approval is a card at the transcript's bottom edge. Its buttons are ordered by the
option's kind, decided by the client — Cancel leading, then the deny-kind options, then the
allow-kind options with Allow prominent — never by the harness's array order, and Return is not
bound to Allow. A kind the card does not know — a custom kind or a future ACP revision — still
gets a plain button named from the option, so every request stays answerable. The card shows
the tool's input as the agent typed it — a command with its arguments, or a path — falling back
to the harness's own details, never raw JSON. A queue is capped at 32 pending requests; beyond
that the request is answered cancelled.

### Composer

The composer's controls row shows only what the target can do, decided by the pure
`AgentComposerState`:

- **Agent** — the installed, enabled adapters, for a new task.
- **Attach** — pictures, only when the harness advertises `promptCapabilities.image`: for a new
  task by the preflight report, for a session by its own handshake. Staged pictures ride the
  prompt as ACP image blocks after the text, capped like the chat attachments they reuse.
- **Tools** — a new task edits its server grants as toggles; a session states what its latest
  run received, read-only, with a "runs without extra MCP servers" notice when empty.
- **Computer Use** — while an eligible backend exists; a session names the backend that session
  runs, read-only.
- **Project** — recent projects by name over a truncated path, Choose Folder…, and the
  separate-worktree switch only while the folder is in a Git repository. A session's header
  states its folder instead.
- **Model and mode** — see the capability table.
- **Context** — the session's `usage_update` figures with a ring.
- **Dictation** — the microphone starts dictation into the draft of the new task, or of
  whichever session is selected when the finished text lands.

`ViewThatFits` stages the row like the chat's: full labels, then the wordy menus (Tools,
Computer Use, project) drop to glyphs, then the context figures give way to the bare ring. No
stage drops a control. The session header stages the same way (the project menu drops to its
glyph). Send on a new task stays dark until the pick can actually start a task; on a session,
Send is a turn and the disc becomes Stop while one runs.

### Stop, Close, Forget, Resume

One verb ends a running turn — **Stop** (⌘., the sidebar and header menus, the floating panel,
the composer disc's tooltip). It answers pending approvals cancelled and sends `session/cancel`.
**Close Session** is the teardown: it asks the harness to free the session when the harness
advertises `sessionCapabilities.close` (with a 5-second deadline), then closes the process.
**Forget Session…** asks first — "Its transcript is deleted from this Mac and cannot be
recovered." — then removes the local record and transcript; ⌫ in the sidebar asks the same
question. **Remove Worktree…** confirms once and then removes the worktree and forgets the
session; removal is refused while the session is busy, and `git worktree remove` is refused by
the policy when the worktree holds changes, ignored files or a commit beyond its starting HEAD.

Resume is offered only for sessions with an agent session id whose harness can reconnect, and
only while the adapter is enabled and installed. "Can reconnect" is a fact the session's record
keeps from the handshake at its last adopt — `loadSession` (replays the conversation) or
`sessionCapabilities.resume` (continues from the stored one) — and a record written before the
fact existed falls back to the cached handshake report; with no fact anywhere the offer stands
and the handshake refuses by name ("This agent cannot resume the session."). An adapter that is
off or missing is named on the row and header; a harness that cannot reconnect shows neither
Resume nor a reason. When the agent no longer has the session (`-32002`), the session id is
dropped so Resume is not offered again. A resumable session that ever ran with tools carries the
reconnect bar above the composer: one checkbox per offered server — the offer basis is everything
the task has ever been granted, matched by name, command and arguments, filtered to what is
still eligible today — plus the Computer Use backend. **"Resume Without Tools" loses nothing permanently**: the
offer basis only grows, so the next resume offers the tools again; what the latest run received
is stated separately by the read-only Tools and Computer Use menus. A Computer Use choice in the
bar confirms exactly as a new task does. Nothing is re-granted that is no longer eligible.

Keyboard chords: ⌘N selects the new-task screen, ⌘. stops the selected running session, ⌘B
toggles the sidebar, ⌥⌘, opens Agents Settings, and the app's ⌘Q is rebound to Close Window,
which closes this window when it is key, as it does AI
Chat's; Escape in the sidebar clears the search or closes the window, ⌫ on a selected
row forgets it (after asking). The toolbar holds the sidebar toggle, New Task and the Agents
menu (Stop while a session is running, Agents Settings).

### The floating activity panel

One row per busy session, connecting ones included, in a panel dressed in the HUD glass recipe
(its own controller — see [ui.md](../ui.md#the-floating-activity-panel)). A working row carries
a spinner and the harness name with "Working"; "Waiting for approval" a raised hand and
"Controlling your Mac" a Mac glyph, both in the attention colour, so working and Mac control
read apart at a glance. Click a row to open the session; Stop ends that session's ACP turn. The
panel reflects ACP session activity — it cannot verify whether a harness used a particular tool,
and a harness can use its own configured tools even when SpeechCast passed no servers. Treat
screenshots and tool input as sensitive.

## What each harness can do

The composer never re-derives a capability; every control answers one field the harness
advertised.

| Control | Shows when | Source field |
| --- | --- | --- |
| Attach images | the harness accepts image prompts | `promptCapabilities.image` |
| Model menu | the options list a `model` config option; a new task additionally requires a fresh reachable report | `sessionCapabilities.options`, `configOptions[category=model]` |
| Mode menu | the options list modes or a `mode` config option; same new-task gate | `sessionCapabilities.options`, `modes` / `configOptions[category=mode]` |
| Resume | the harness can reconnect and the adapter is enabled and installed | `loadSession` or `sessionCapabilities.resume` |
| Close asks the agent | teardown sends `session/close` | `sessionCapabilities.close` |
| Rename reaches the agent | renaming sends `session/set_title` | `sessionCapabilities.title` |
| Account label | the report's or session's `auth/status` names an account; `unknown` shows none — the harness's own answer | `auth.status` |
| Quota meters | `quota/status_update` updates are applied | `quota` |
| "Lists sessions" in Diagnostics | label only | `sessionCapabilities.list` |
| No control | fork, delete, logout, HTTP/SSE MCP, audio and embedded-context prompts are parsed and pinned, and nothing offers them yet | `sessionCapabilities.fork`/`.delete`, `auth.logout`, `mcpCapabilities.*`, `promptCapabilities.audio`/`.embeddedContext` |

A session keeps its options current: the setup answers carry them inline, `config_option_update`
replaces them, and `current_mode_update` names the active mode. A successful `session/set_mode`
reply confirms the most recent selection even when the adapter omits the update event. A chosen mode is a
precondition — applied before the first prompt, because the mode switch is a safety choice for
the task's main turn. When the agent refuses it, the session reports the refusal as a status row
and does not run the turn; the new-task draft, images and choices stay, handed to the opened
session so the task can be sent again. A refused model or mode change mid-session is told the
same way, in that session's transcript.

## The handshake probe

One bounded handshake — `initialize`, then `auth/status` and `session/options` when the harness
advertises them — answers what an adapter can do. It never creates a session and never sends a
prompt. It runs when the new-task screen shows a selected adapter (a successful report is fresh
for 24 hours per harness id and executable path; a stale one is re-probed on the next open, a
failed one is never retried until the adapter is picked again or Check is pressed), and when
Diagnostics runs a Check. All probes go through one pure serial queue with one worker: one
handshake at a time, later requests wait their turn, a preflight supersedes other preflights, a
Settings Check waits and cancels nothing, and stop cancels everything and closes the running
transport. The report — the agent that answered, its capabilities, sign-in state and starting
options, or the first failure — is cached in `harness-reports.json` in the Agents Application
Support folder, bounded to the adapters that exist. A probe's working folder is a temporary
directory that is removed afterwards.

## Adapters

Adapters are configured in **Settings › Agents**. The pane lists every built-in and custom
adapter regardless of enabled state — a disabled built-in's row dims and its toggle stays
reachable — with what discovery found, an editor adds a custom adapter (title, command, one
argument per line) so any ACP v1 agent over stdio can be added without a code change, GLM
through `glm-acp-agent` included, and a diagnostics Check per adapter runs the probe above and
reports the agent that answered, the account label when there is one, and the capabilities as
short labels. A check does not require the adapter to be enabled; its footer states that a check
starts the adapter once and sends no prompt. Discovery resolves absolute commands directly and
bare commands the way the user's shell does; locating an executable launches nothing, so it
covers disabled adapters too. An executable path establishes presence, so an adapter whose
binary exists but is broken still counts as found until a probe talks to it.

| Agent | Invocation | Install |
| --- | --- | --- |
| Codex | `codex-acp` | `npm install -g @agentclientprotocol/codex-acp` |
| Claude Code | `claude-agent-acp` | `npm install -g @agentclientprotocol/claude-agent-acp` |
| Cursor | `cursor-agent acp` | — |
| OpenCode | `opencode acp` | — |
| GLM (Third-party) | `glm-acp-agent` | `npm install -g glm-acp-agent` |
| Gemini CLI | `gemini --acp` | `npm install -g @google/gemini-cli` |
| GitHub Copilot | `copilot --acp` | `npm install -g @github/copilot` |
| Kimi Code | `kimi acp` | `npm install -g @moonshot-ai/kimi-code` |
| MiniMax Code | `mcode acp` | `npm install -g @minimax-ai/code-acp` |

A standalone Codex or Claude CLI without its adapter is listed separately as requiring one. The
[ACP registry](https://github.com/agentclientprotocol/registry) describes the distributions;
SpeechCast uses the [stdio transport](https://agentclientprotocol.com/protocol/v1/transports).
The [ACP support request](https://github.com/zai-org/feedback/issues/286) did not establish a
supported ACP entry point for ZCode, so it is not listed; a custom adapter covers it. The GLM
agent is independent of ZCode.

## Computer Use

Computer Use is MCP servers granted to a session so the agent can act on this Mac — the shipped
example is Peekaboo, `peekaboo mcp serve --transport stdio`; Freefall (`freefall mcp`) or any
compatible local stdio server is just another entry. SpeechCast has no engine of its own: it
classifies a backend's tool calls as observing or actuating to label them ("Mac control" badge,
"Controlling your Mac" state) and to time the permissions statement, nothing more. Eligible
backends include enabled, trusted local stdio servers without secrets, as well as discovered known
commands. Configured servers take precedence over discovery. Choosing a server for Computer Use
removes it from the ordinary MCP choices; each session still requires explicit confirmation.
Discovery finds executables without launching them.

With AI and MCP enabled, choose one Computer Use server in **Settings › Agents › Computer Use**
alongside the Screen Recording and Accessibility rows with their Open… buttons; the rows refresh
each second, so a grant appears without a rescan. The default is Off, and only the preferred
server's name is remembered (`agentComputerUse`, mirrored as `ai.agentComputerUse` — see the
invariants). Toggling it never prompts by itself; the confirmation happens at Send, once per
session, titled "This session can see and control your Mac." and stating what the backend may
do, the harness, the working directory, the exact backend command, and which of the two macOS
permissions is still missing, read through the system at the moment the dialog opens. The
composer's Computer Use menu footer states both permissions and opens the matching pane for a
missing one. The header shows "Used Mac control" after the harness reports a completed control
call. Startup and inspection are observational. A failed call does not set the badge. Only
independent verification can establish what changed on the desktop.

"Agent is working" and "Controlling your Mac" are different states of the same turn: the state
flips only while an open tool call from the granted backend actuates (clicks, types, and the
like — an unmatched tool name may control the Mac, so it reads as actuating), and returns to
working when the call settles. Screen capture and interaction need the macOS Screen Recording
and Accessibility permissions, and macOS checks them for whichever process it holds responsible
for the backend's chain; the confirmation dialog does not claim where that attribution falls —
it states the capability, the harness, the working directory, the exact backend command, and
which of the two permissions SpeechCast itself still lacks at the moment it opens. Live grants
read-only: a session's Tools and Computer Use
menus state what that session received; removing or disabling a granted server stops the session
that received it. No additional server is saved on resume; reconnecting a recorded backend asks
for the same confirmation again.

## Voice

Two scenarios, kept apart:

- **Dictation into the composer** — the **Dictate Agent Task** command (`command:agent-voice-task`)
  or the composer's microphone. Press once to record and again to finish. Recognition uses the
  Speech Runtime client, the existing capture owner and microphone permissions; enable AI and
  Voice Ask and configure Speech Runtime first. While recording, the composer shows the interim
  transcript in a listening strip above the field; the interim text is never sent, staged or
  committed to the draft — the finished transcript lands in the new-task draft for review, or in
  the session draft where recording began. If that session is forgotten, the result is discarded.
  Sending is blocked until recognition finishes. It bypasses command matching, Quick AI auto-send
  and dictation insertion. Leaving the new-task screen cancels a recording started there.
  Closing the window cancels any unfinished agent recording.
- **Voice commands open the window** — the phrase "покажи агентов" (and its variants) runs the
  `SpeechCast Agents` command, which opens the window. No phrase starts an agent task or a
  dictation. Pinned in `VoiceCommandTests`; the phrases reuse the Speech Runtime command
  pipeline, they do not add a second one.

## Live-driven sessions

A Live session is an ordinary session with one difference: `AgentCoordinator.startLiveAgent`
creates and starts it from Settings › Live — adapter, folder, granted MCP servers and Computer
Use — with no prompt, inserts it at the top of the list and keeps its id in `liveDriven`. It is
listed and readable like any session; the activity panel skips it, because the Live panel
reports its state, and Live answers nothing on its behalf: a permission request is announced
and waits for the user in the Agents window. A phrase spoken while the session runs cancels the
turn and is sent as the next prompt, so a correction keeps the agent's context. Live closes the
session when it stops and the turn has ended. See [live.md](live.md).

## Settings keys

| Key | Where it lives | Mirrored to settings.json | In backups |
| --- | --- | --- | --- |
| `agentHarnesses` | defaults, owned by `AgentSettingsStore` (enable overrides per built-in, custom adapters) | no key — an import must never decide which program runs here | excluded |
| `agentComputerUse` | defaults (`AppSettings.agentComputerUse`), the preferred Computer Use server's name | yes, as `ai.agentComputerUse` | excluded — an import must not grant it |
| Agents commands | the launcher's command shortcut records for `command:speechcast-agents` and `command:agent-voice-task`, edited in Settings › Agents | the launcher file's command section | carried, like every command shortcut |

The Agents pane itself holds no switch for the feature: the commands appear in the launcher
catalog like every other built-in command.

## Widgets

AI Sessions and AI Usage are launcher cards fed by the coordinator's summaries — what each row
shows, the pick order and the stale-meter rules are [widgets.md](widgets.md)'s to say. Neither
card starts a provider or estimates usage.

## Verified on this Mac

The 2026-12-19 pass used the signed Debug app and its own preferences. The following actions ran
through the Agents window.

- The toolbar opened Settings at Agents. A fresh Codex diagnostic reported nine models,
  image input and session recovery. A stored session with a reconnect offer presented one
  Resume action for its selected tools alongside Resume Without Tools.
- Codex ACP 2.16.1 created a scratch file and read it back. In Read-only mode, Deny Once left a
  second file absent and Allow Once produced the expected contents in a third file. Stop cancelled
  a turn. After an app restart, Resume restored the conversation and the agent recalled the original
  line without reading the file again. A confirmed mode change updated both menus.
- OpenCode 2.4.6 offered no model or mode before starting. Its live session supplied both menus.
  After Close and Resume it repeated the earlier answer from the conversation.
- On a live Codex turn, AI Sessions displayed the task and running state. AI Usage displayed the
  same 8% context reading. This check covered the two cards on a temporary Debug board.
- Peekaboo received an explicit grant at start and a fresh grant on Resume. Through the MCP
  `app` tool, the agent quit a disposable test process each time. Both processes exited normally.
  Accessibility inspection failed in the adapter's process chain, so text entry remains unverified.
  The background backend declined a cold launch. No macOS privacy grants were changed.

A separate local test passed synthesized PCM through `SpeechRuntimeTranscriber` and Speech Runtime
with GigaAM v3. It produced a final transcript with one word misrecognized. No input device was
available for a microphone-to-composer test. GLM and Freefall were unavailable. Cursor's bundled
Node executable was missing.
