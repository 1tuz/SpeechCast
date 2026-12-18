# SpeechCast Agents

## Invariants

- The main process owns sessions. Opening the window discovers executables and does not send prompts,
  sign in, download a runtime or start a model. Closing the window leaves tasks running in SpeechCast.
- The selected harness or adapter runs as the current user, using its own authentication, tools and
  approval policy. A working directory or a Git worktree does not restrict filesystem access.
- SpeechCast answers ACP permission requests only after an explicit selection. It advertises no
  filesystem or terminal capabilities. Other incoming requests receive a method-not-found error.
- Only a session ID, harness, folder and local ID for resumable sessions are saved in
  `agent-sessions.json` in the channel's Application Support directory. No transcript, approval,
  MCP configuration, usage, stderr or credential is saved by this feature. Agents can keep their own history.

## Using the manager

Open **SpeechCast Agents** from the launcher or menu bar. Choose an installed agent and a working
folder, enter a prompt, then press Command-Return. The optional Git worktree starts at detached HEAD
under the channel’s Application Support directory in `Agent Worktrees/<session UUID>/<folder>`.
Stop and Forget Session keep it. Remove Worktree asks for confirmation. SpeechCast refuses removal
when it contains changes or ignored files, or its HEAD history includes another commit.
Click the folder in the session header to open it. A worktree starts from committed files.

Select a session to see streaming text, titled tool calls and pending approvals, including available tool input and locations. Only requests made
through ACP appear here. Stop closes that agent process. Resume is available for managed sessions
whose harness advertised `loadSession` or `sessionCapabilities.resume`. Load can replay the transcript.
Resume alone continues the conversation without requesting replay. The most recent 100 supported
sessions are remembered across launches. Forget Session removes the local reference.

## Installed adapters

The [ACP registry](https://github.com/agentclientprotocol/registry) describes distributions. SpeechCast
resolves local commands and uses the [stdio protocol](https://agentclientprotocol.com/protocol/v1/transports).
An executable path establishes presence. The initial handshake checks the protocol version and capabilities.

| Agent | Local invocation |
| --- | --- |
| Codex | `codex-acp` |
| Claude Code | `claude-agent-acp` |
| Cursor | `cursor-agent acp` |
| OpenCode | `opencode acp` |
| GLM, third-party | `glm-acp-agent` |
| Gemini CLI | `gemini --acp` |
| GitHub Copilot CLI | `copilot --acp --stdio` |
| Kimi Code | `kimi acp` |
| MiniMax Code | `mcode acp` |

A standalone Codex or Claude CLI without its adapter is listed separately as requiring an adapter.
The [ZCode documentation](https://docs.z.ai/devpack/tool/zcode) and
[ACP support request](https://github.com/zai-org/feedback/issues/286) did not establish a supported
ACP entry point. Detection of the macOS app is informational. The GLM agent is independent of ZCode.

## MCP and usage

With AI and MCP enabled, select local stdio servers explicitly for a new session. Eligible servers
have Always Allow trust and no configured environment keys. No Keychain credentials are supplied.
Removing or disabling a selected server stops the session that received it. A resumed session
receives an empty server list. Harnesses may independently use their own configured servers.

AI Sessions shows the manager's sessions and any context usage reported through ACP `usage_update`.
AI Usage separates connected session contexts from fresh ChatGPT and Claude plan windows supplied
by the existing usage monitor when enabled.
Neither card starts a provider or estimates usage.

## References

The separate project and task flow follows [Raycast Agents](https://www.raycast.com/changelog/macos/2-18).
[Nemo](https://github.com/Baral-Labs/Nemo) separates native presentation, agent services and MCP.
SpeechCast keeps its own session transport and delegates model and tool execution to installed agents.

## Voice tasks and Computer Use

Choose **Dictate Agent Task** in the launcher or set its shortcut in New Session. Press once to
record and again to finish. The microphone button uses the same flow. Enable AI and Voice Ask
and configure Speech Runtime first. Recognition uses the existing capture owner and microphone
permissions. The transcript goes to the new-session draft for review. It bypasses command
matching, Quick AI auto-send and dictation insertion. Switching away cancels an unfinished recording.

With AI and MCP enabled, choose one Computer Use server for a new session. The default is Off.
Only the preferred server name is remembered (ai.agentComputerUse in settings.json). Each new
session requires a separate confirmation showing the harness, working directory and command.
Discovery finds local executables without launching them. Review the displayed command before
sending. If a matching stdio command already exists in MCP settings, its trust, enablement and
arguments take precedence over discovery. No additional server is saved or granted on resume.

- [Peekaboo](https://github.com/openclaw/Peekaboo/blob/main/docs/MCP.md) uses
  `peekaboo mcp serve --transport stdio`. The ACP harness launches the server. Screen capture and
  interaction require the appropriate macOS permissions for the responsible process.
- [Freefall](https://github.com/walidboulanouar/freefall#use-it-from-other-agents-mcp) documents
  `freefall mcp`. This optional command is unverified with a live installation.
- [Spacedive](https://github.com/abuzar0013/spacedive) and
  [Open-Skydive](https://github.com/Steelman-Labs/open-skydive) describe standalone voice and
  planning apps. No documented local MCP tool server was identified for either.

The floating panel shows busy sessions with a selected backend, including waits for approval.
Click a task to review the request or Stop to cancel the ACP turn and close its harness.
The indicator reflects session activity. It cannot verify whether a harness used a particular tool.
External actions already performed or independently scheduled by tools may persist. A harness
can use its own configured tools even when SpeechCast passes no servers. Only ACP requests
forwarded by the harness are shown for approval. Treat screenshots and tool input as sensitive.
