# SpeechCast Agents

## Invariants

- The main process owns sessions. Opening the window discovers executables. Showing the new-task
  screen for a selected adapter runs one handshake (`initialize`, `auth/status`, `session/options`)
  to learn what it can do. Nothing sends a prompt, signs in, downloads a runtime or starts a model.
  Closing the window leaves tasks running in SpeechCast.
- The selected harness or adapter runs as the current user, using its own authentication, tools and
  approval policy. A working directory or a Git worktree does not restrict filesystem access.
- SpeechCast answers ACP permission requests only after an explicit selection. It advertises no
  filesystem or terminal capabilities. Other incoming requests receive a method-not-found error.
- For resumable sessions the channel's Application Support directory keeps `agent-sessions.json`
  (local ID, harness, folder, agent session ID, titles, timestamps, and the granted MCP servers —
  names, commands and arguments only), one bounded transcript file per session: the last 400
  transcript items with oversized tool output and media elided, and `harness-reports.json` for the
  preflight probe cache. No approval, stderr, server environment or credential is saved by this
  feature. Agents can keep their own history.
- Sign-in state comes from `auth/status` when the harness advertises it, or from a `-32000` error.
  Signing in sends `authenticate` and then reopens the session; the harness process stays alive
  meanwhile. Stop ends the current turn; Close ends the harness process.

## Using the manager

Open **SpeechCast Agents** from the launcher or menu bar. The window is a split view: Active and
Recent sessions in the sidebar — Active holds the sessions that are busy or connected, and a
failed or sign-in session stays Recent under its own state glyph — and the selected session's
transcript, plan, approvals and composer
on the right; with nothing selected, the right side is the new-task screen — a short prompt, the
composer, and the recent projects as capsules beneath it. The composer's controls row shows only
what the selected harness can do: the agent (installed, enabled adapters), an image attachment
(only when `promptCapabilities.image` is advertised — for a new task by the preflight report, for
a session by its own handshake), the MCP servers a task may receive, Computer Use while an
eligible backend exists — for a session it names the backend that session runs, read-only, and
the Tools control lists the servers it received — the project (recent projects by name over a
truncated path, Choose Folder…, and the separate-worktree switch only while the folder is in a
Git repository), the model and the mode — for a new task only when the report advertises
`sessionCapabilities.options`, so a choice made there can actually be applied when the session
opens; a session reads its own `session/options`. The context readout shows the session's
`usage_update` figures with a ring. The microphone starts
dictation into the active draft on the new-task screen. Staged pictures ride the prompt as ACP
image blocks after the text, capped like the chat attachments they reuse. The optional worktree
starts at detached HEAD under the channel’s Application Support directory in
`Agent Worktrees/<session UUID>/<folder>`. Stop and Forget Session keep it. Remove Worktree and
Forget Session each ask
for confirmation. SpeechCast refuses removal when it contains changes or ignored files, or its HEAD
history includes another commit. Reveal in Finder opens the folder. A worktree starts from
committed files.

A session's header repeats its model and mode menus (from the session's own options, kept current
by `config_option_update` and `current_mode_update`), states its working folder, and names the
agent and account. A model or mode the agent refuses is reported as a status row in that session's
transcript, never silently dropped.

Select a session to see streaming text, thoughts, titled tool calls and pending approvals,
including available tool input and locations — an approval shows the input as the agent typed it,
a command with its arguments or a path, falling back to the harness's own details. Only requests
made through ACP appear here. Stop
ends the current turn; Close Session tells the harness to free the session and ends its process.
Resume is offered only when the session's adapter is enabled and installed — the sidebar row and
the header say why when it is not ("Adapter off", "Adapter not installed") — for sessions with an
agent session ID whose harness advertised `loadSession` or `sessionCapabilities.resume`:
`session/load` replays the conversation into the restored transcript, `session/resume` continues
from the stored one. When the agent no longer has a session (`-32002`), the session ID is dropped
so Resume is not offered again. The most recent 100 records are remembered across launches,
retained ones competing by their own recency, so the cap never prefers live sessions over retained
ones. Forget Session… asks first and then removes the local reference and its transcript.

## Installed adapters

Adapters are configured in **Settings › Agents**. The pane lists every built-in harness and custom
adapter with what discovery found, an editor adds a custom adapter (title, command, one argument per
line) so any ACP-compatible harness, GLM included, can be added without a code change, and a
built-in's switch dims its row without removing it. Adapter state never deletes history: sessions of
a disabled built-in keep loading, and a removed custom adapter's records are retained in the history
and relink when an adapter under the same name is added again — only Forget Session deletes. A
diagnostic check does not require the adapter to be enabled. Diagnostics runs the bounded handshake
probe below and reports the agent that answered, the account label when there is one, and the
capabilities as short labels. Its footer states that a check starts the adapter once and sends no
prompt.

The [ACP registry](https://github.com/agentclientprotocol/registry) describes distributions. SpeechCast
resolves local commands and uses the [stdio protocol](https://agentclientprotocol.com/protocol/v1/transports).
An executable path establishes presence. A bounded handshake probe runs `initialize`, then
`auth/status` and `session/options` when the harness advertises them; it never creates a session
and never sends a prompt. The window's preflight runs the same probe once per selected adapter —
one at a time, never retried automatically after a failure until the adapter is picked again or
Check is pressed — and caches the report in `harness-reports.json` in the Agents Application
Support folder, fresh for 24 hours per harness ID and executable path, so what an adapter can do
is known without starting a process on every window open.

| Agent | Local invocation |
| --- | --- |
| Codex | `codex-acp` |
| Claude Code | `claude-agent-acp` |
| Cursor | `cursor-agent acp` |
| OpenCode | `opencode acp` |
| GLM, third-party | `glm-acp-agent` |
| Gemini CLI | `gemini --acp` |
| GitHub Copilot CLI | `copilot --acp` |
| Kimi Code | `kimi acp` |
| MiniMax Code | `mcode acp` |

A standalone Codex or Claude CLI without its adapter is listed separately as requiring an adapter.
Discovery resolves absolute adapter commands directly and finds bare commands the way the user's
shell does; every resolved path must be an executable file. The
[ACP support request](https://github.com/zai-org/feedback/issues/286) did not establish a supported
ACP entry point for ZCode, so it is not listed. The GLM agent is independent of ZCode.

## MCP and usage

With AI and MCP enabled, select local stdio servers explicitly for a new session. Eligible servers
have Always Allow trust and no configured environment keys. No Keychain credentials are supplied.
Removing or disabling a selected server stops the session that received it. Resuming a stored
session asks what to reconnect: the bar above the composer lists the session's offer basis —
everything its runs have ever been granted, matched by name and command and kept in the record —
filtered to what is still eligible, with "Resume" (the offered tools) and "Resume Without Tools".
Nothing is re-granted that is no longer eligible, and a Computer Use choice confirms exactly as a
new task does. A run that receives servers merges them into the basis, which only grows; a run
that receives none leaves it untouched, so a tool-less resume never withdraws the offer. The
record also carries what the most recent run received, and a stored session's Tools and Computer
Use menus state that; a resumed session that receives no servers says so once in a status row.
Harnesses may independently use their own configured servers.

AI Sessions shows the manager's sessions through the coordinator's summaries and picks the one that
needs the user first — awaiting approval, then controlling the Mac, then a running turn, then the
most recent — with any context usage reported through ACP `usage_update`; a row's menu stops or
closes that session by id. AI Usage separates connected session contexts and the agent's quota
meters from fresh ChatGPT and Claude plan windows supplied by the existing usage monitor when
enabled.
Neither card starts a provider or estimates usage.

## References

The separate project and task flow follows [Raycast Agents](https://www.raycast.com/changelog/macos/2-18).
[Nemo](https://github.com/Baral-Labs/Nemo) separates native presentation, agent services and MCP.
SpeechCast keeps its own session transport and delegates model and tool execution to installed agents.

## Voice tasks and Computer Use

Choose **Dictate Agent Task** in the launcher or set its shortcut in Settings › Agents › Shortcuts.
Press once to record and again to finish. The microphone button uses the same flow and turns into
Stop while recording. Enable AI and Voice Ask and configure Speech Runtime first. Recognition uses
the existing capture owner and microphone permissions. While recording, the composer shows the
interim transcript in a listening strip above the field; the interim text is never sent, staged or
committed to the draft — the finished transcript goes to the new-task draft for review, or to the
selected session's draft when one is selected. It bypasses command matching, Quick AI auto-send
and dictation insertion. Switching away from the new-task screen cancels an unfinished recording.
No voice phrase starts a task or a dictation; the phrase "покажи агентов" only opens the Agents
window, like any other built-in voice command.

Computer Use is the feature's name everywhere SpeechCast offers it; "Mac control" is only the
per-call badge marking an action a backend took. With AI and MCP enabled, choose one Computer Use
server in Settings › Agents › Computer Use. The default is Off, and the pane lists the permissions a backend needs (Screen Recording and
Accessibility) with buttons that open the system panes. Only the preferred server name is
remembered (ai.agentComputerUse in settings.json). Toggling Mac Control on never prompts by
itself: the confirmation happens at Send. Each new
session requires a separate confirmation titled "This session can see and control your Mac."
whose message states what the session can do, the harness, the working directory, the backend
command, and which of the two macOS permissions are still missing, read through the system at the
moment the dialog opens. The Computer Use menu's footer states both permissions and opens the
matching System Settings pane for a missing one. A session header carries a "Used Mac control" note once the backend
has actuated. Discovery finds local executables without launching them. Review the displayed command before
sending. If a matching stdio command already exists in MCP settings, its trust, enablement and
arguments take precedence over discovery. No additional server is saved on resume; reconnecting a
recorded backend asks for the same confirmation again.

- [Peekaboo](https://github.com/openclaw/Peekaboo/blob/main/docs/MCP.md) uses
  `peekaboo mcp serve --transport stdio`. The ACP harness launches the server. Screen capture and
  interaction require the appropriate macOS permissions for the responsible process.
- [Freefall](https://github.com/walidboulanouar/freefall#use-it-from-other-agents-mcp) documents
  `freefall mcp`. This optional command is unverified with a live installation.
- [Spacedive](https://github.com/abuzar0013/spacedive) and
  [Open-Skydive](https://github.com/Steelman-Labs/open-skydive) describe standalone voice and
  planning apps. No documented local MCP tool server was identified for either.

The floating activity panel shows one row per busy session, connecting ones included, dressed in
the same glass as the HUDs. A working row carries a spinner, "Waiting for approval" a raised hand
and "Controlling your Mac" a Mac glyph in the attention colour, so working and Mac control read
apart at a glance. Click a row to open the session, or Stop to end the ACP turn.
The panel reflects session activity. It cannot verify whether a harness used a particular tool.
External actions already performed or independently scheduled by tools may persist. A harness
can use its own configured tools even when SpeechCast passes no servers. Only ACP requests
forwarded by the harness are shown for approval. Treat screenshots and tool input as sensitive.
