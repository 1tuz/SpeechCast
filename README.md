# SpeechCast

<p align="center">
  <img src="docs/speechcast-logo.svg" alt="SpeechCast" width="480">
</p>

**One command surface for your Mac. Search, speak, automate, and act.**

SpeechCast is a native macOS command center built on the open-source
[Tinycast](https://github.com/abue-ammar/tinycast) launcher. It keeps a compact,
keyboard-first interface while expanding beyond app launching into voice commands,
local speech recognition, automation, AI actions, and developer utilities.

[Releases](https://github.com/1tuz/SpeechCast/releases) ·
[Installation](INSTALL.md) · [Speech Runtime](https://github.com/1tuz/Speech-Runtime) ·
[Upstream Tinycast](https://github.com/abue-ammar/tinycast)

## What SpeechCast does

- **Search and launch:** apps, files, folders, settings, shortcuts, and commands from one palette.
- **Control by voice:** push-to-talk, Voice Ask, command aliases, and local intent matching for
  system actions such as screenshots, Focus, screen recording, and clipboard translation.
- **Use local transcription:** connect to the independent
  [Speech Runtime](https://github.com/1tuz/Speech-Runtime) service for speech-to-text.
  Speech Runtime manages the models; SpeechCast is the command and interaction client.
- **Automate:** quicklinks, snippets, shell commands, hotkeys, Apple Shortcuts,
  workflows, and window management.
- **Work with AI:** Quick AI, text actions, chat, SpeechCast Agents (run ACP agents such as
  Codex or OpenCode on your Mac and watch them work), and configurable providers.
  AI features are optional and are not the local transcription engine.
- **Extend:** run compatible Raycast extensions with native SwiftUI rendering.
- **Stay native:** Swift 6, SwiftUI and AppKit, with no Electron. macOS 26 or later.

Features inherited from Tinycast also include clipboard history, calculator, calendar tools,
notes, emoji, developer utilities, import/export, and searchable command history.
Some commands require macOS permissions or external software; the Speech Runtime service
must be running for its voice-to-text integration.

## Why this fork exists

| | Tinycast (upstream) | SpeechCast (this fork) |
|---|---|---|
| Primary focus | Small native launcher | Universal command surface, including voice |
| Speech | Upstream speech features | Separate, local **Speech Runtime** integration |
| Voice actions | Upstream behavior | Command routing, aliases, and system intents |
| Updates | Upstream releases | Releases and updates from `1tuz/SpeechCast` |
| Source | [`abue-ammar/tinycast`](https://github.com/abue-ammar/tinycast) | [`1tuz/SpeechCast`](https://github.com/1tuz/SpeechCast) |

This is an independent fork, not a rebranding of the upstream project.
The original authors' credit and the AGPL-3.0 license are retained.
The fork periodically incorporates upstream changes through the `.1tuz/` patch queue.

## Install

```sh
curl -fsSL https://raw.githubusercontent.com/1tuz/SpeechCast/main/Scripts/install.sh | /bin/bash
```

The installer fetches the current signed DMG from
[GitHub Releases](https://github.com/1tuz/SpeechCast/releases). It verifies the pinned SpeechCast
certificate, the DMG and application seals, and the bundle ID before installing. It clears
quarantine only on the verified installed copy. Gatekeeper stays enabled. No Xcode or Command
Line Tools are required.

Public releases use one persistent self-signed certificate and are not Apple notarized. Use the
installer for the first installation or the one-time migration from the old signing system;
subsequent updates use SpeechCast's native update window. See [INSTALL.md](INSTALL.md).

## Build from source

The repository keeps the `Tinycast.xcodeproj` project and `Tinycast` scheme internally
for upstream compatibility. Xcode 26/27 is needed to build locally. Development uses a
persistent local signing identity; see [docs/signing.md](docs/signing.md).

```sh
xcodebuild -project Tinycast.xcodeproj -scheme Tinycast -configuration Release \
  -derivedDataPath build/DerivedData build
```

Release distribution — the CI signing secrets and runbook — is described in
[docs/speechcast-distribution.md](docs/speechcast-distribution.md).

## Compatibility

The app retains bundle ID `com.tinycast.app`, existing preference locations, backup format and
`speechcast://` links (`tinycast://` still answers). The installer migrates `Tinycast.app` and `VoiceCast.app` to `SpeechCast.app`
without deleting user data. The updater accepts only the pinned release certificate.

Changing from an older certificate requires one installation through the script and can require
one-time permission grants in macOS. A stable bundle ID alone does not guarantee that TCC grants
survive a certificate change. See [the migration runbook](docs/speechcast-distribution.md).

## License and attribution

SpeechCast is distributed under [AGPL-3.0](LICENSE). It is based on
[Tinycast by abue-ammar and contributors](https://github.com/abue-ammar/tinycast).
Third-party notices remain in [NOTICE.md](NOTICE.md).
