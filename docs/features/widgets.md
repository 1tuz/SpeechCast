# Widgets

The launcher displays one or two rows of cards while its search field is empty. The card width is
one or two units. Use the disclosure button or the card menu to expand a compact profile to two or
three units, or a wide one to three. Settings → Widgets → Show Launcher with Widgets assigns an
independent shortcut. It opens a blank launcher with the strip for that presentation, even if the
strip is normally hidden. The shortcut is mirrored as `widgets.launcherShortcut` in settings.json. The board and each card's settings remain in `widgets-board.json` under the app's
Application Support directory. Widget sampling stops when the launcher is hidden; system, storage,
Git, weather and media probes run only for visible cards.
Cyrillic city names use Russian geocoding. A failed weather request keeps the last snapshot or
shows Retry when empty. Automatic retries wait a minute. Expand Weather for five days including
today, three days including today, or the next six hours in the city's time zone. Switching between
forecasts uses the same Open-Meteo response.
Cards can be duplicated in widget settings; each copy has its own identity, profile name, size and
settings. Git and weather snapshots are kept per copy. Older boards without an explicit source id
continue to use the original card id.
For cards with row actions, right-click a row for its actions or the card title for widget actions.
The strip's upper gap offers the catalog and the option to hide widgets. The catalog is also an
item of the palette's app menu. With no cards the strip shows one card with an Add Widget button.
A card that still needs a value shows a Configure… button that opens the catalog on that card; the
catalog and Settings draw the same per-card editor. A missing Calendar or Automation grant shows a
Privacy Settings… button that opens the matching pane of System Settings. Removing a card that has
settings asks first. Deleting a widget file in Settings asks first and moves the file to the Trash.

Now Playing uses the system media service when it supplies metadata. On macOS versions that restrict
that service, the card can also read Vibe's visible track information when Accessibility is already
allowed, and uses Core Audio for its output state. The card does not request Accessibility itself; if
metadata cannot be read, it reports that rather than claiming that playback has stopped.

When system metadata is missing, a single QuickTime Player window can supply its title, play state,
duration and position via ScriptingBridge. Click the QuickTime lock in the card to request Automation
access. Polling never asks or launches the player. Play, Pause and seek target the same process and
window. Previous and Next are disabled for this source.

The wide player shows elapsed and total time when the player supplies both, with a scrubber when the
system interface is available. The card rechecks track identity before seeking. System shows CPU and
memory use, optional swap and battery percentages when available, the percentage of space used on the startup volume (SSD), and receive/send rates for
en interfaces. A wide card also shows used and total bytes. SSD and Storage read only the startup volume off the main thread.
A first sample establishes the network baseline.

### Layout and profiles

Use Settings → Widgets to choose one or two rows. Click the arrow in a card’s upper right corner to expand or collapse it.
Enable **Remember widget sizes** to keep multiple cards expanded across searches, launcher
sessions and restarts. Each copy remembers its own size. Turning it off clears the saved
expansions and restores single-card expansion until the launcher closes. The base sizes
chosen in Settings or with + and − are always saved.
When the layout exceeds four units, the arrows occupy separate margins outside the cards.
With an empty launcher search, press ⌃⌥W, then use arrows to select a card, Return to expand or
collapse it, + or − to resize it, and Escape to leave selection mode.

Create up to nine named visibility profiles. Each uses the board’s order, sizes and card settings.
Uncheck cards to hide them. Enter an app bundle identifier such as `com.apple.dt.Xcode` to apply
a profile when summoning the launcher over that app. The first matching profile takes precedence.
Switch with ⌃⌥1–9 or use ⌃⌥0 to show all cards. The app rule applies again on the next summon.

Export one card or the board to JSON. Import adds copies after confirmation. The transfer omits Git
paths, Kubernetes configuration, CI URLs and credentials. Inspect the JSON before sharing as it can
include endpoint URLs, hostnames and other private settings. Custom cards reference local files by
name. Only import trusted files. Profiles and the original cards remain on the receiving Mac.

### Per-card settings

In Settings → Widgets select a card, or right-click its header and open Widget Catalog. Both editors
include **Edit widget JSON…** for every built-in and custom card. This edits the selected copy's
`settings` object in `widgets-board.json`. The editor omits defaults and preserves CI credential
references privately. Apply replaces the editable fields. Removing a key restores its default.
Reopen the editor if another window changed the card while you were editing it.

| Field | Values |
| --- | --- |
| `timeZoneIdentifier` | IANA zone for World Clock, e.g. `Asia/Tokyo`. Add copies for other cities. Click to copy the time |
| `doubleClickAction`, `doubleClickURL` | `expand`, `settings`, or `url` with an HTTPS address |
| `weatherFahrenheit`, `weatherRefreshInterval`, `endpointRefreshInterval` | Fahrenheit toggle, weather and HTTP refresh intervals in seconds (defaults 900 and 30) |
| `showSwap`, `showBattery` | Optional system readings, disabled by default |
| `profileName` | Custom title for this copy |
| `header` | `"icon"` or `"title"`. Omit to show both |
| `expandedSlots` | 2 or 3 for compact cards. Wide cards always expand to 3 |
| `itemLimit` | 1–6, capped by the layout, for Clipboard, Notes, Git, Quicklinks, Snippets, Favorites, Local Ports and SSH. Scrollable detail lists still show all results |
| `weatherPlace`, `weatherForecast` | City name and `"fiveDays"` (default), `"threeDays"` or `"hourly"` |
| `showCPU`, `showRAM`, `showDisk`, `showNetwork` | Each defaults to true. Keep at least one enabled |

For example, one Weather copy can show an hourly forecast with
`{"weatherPlace":"Ессентуки","weatherForecast":"hourly"}`. Use
`{"showCPU":false,"showRAM":false,"showNetwork":false}` for a dedicated SSD card.

### Other cards

Git accepts multiple folders in the native chooser. Use a row menu to copy or remove its path.
Docker, SSH, HTTP and CI cards have a manual refresh action. Each HTTP, Docker or CI request stays
with its profile. SSH aliases are shared, with favorites and the terminal selected per profile.

The Kubernetes card uses read-only kubectl invocations with an explicit kubeconfig, context and
namespace. Use a trusted kubeconfig, as kubectl can run its credential plugins. The compact card
reads as two labelled facts: Pods — the ready/pending/error scale and "3/3 ready" in the pods' own
tone — and Rollout — "2/3 updated" with the status word Ready, Updating or Failed. Pod state and
rollout progress are decided separately: the pods' tone is Failed when an error pod exists,
Pending when one sits pending, otherwise success; the rollout word is derived from the deployment
facts as an enum, never compared as text. Every status word renders as `WidgetStatus`, a dot in
its tone colour beside the word — `Theme.Widget.statusSuccess`/`statusPending`/`statusFailure`.
The expanded card repeats that word beside the workload menu and states its counts labelled: the resource's
title with its row count, then "3 desired · 3/3 ready · 3/3 updated". Expand the card to
choose a Deployment, inspect ready and updated replica counts against the desired size, list pods
matching its selector or read their recent logs. Events are scoped to that Deployment and those
pods. Pod lists prioritize problems. Metrics require access to the cluster metrics API. Selecting
all workloads restores namespace-wide results. No action switches the global context.

Local Ports lists TCP listeners from the system `lsof`, refreshing only while a card is visible.
Selecting a row opens its HTTP address; the context menu copies the address or asks to terminate its
process. Termination sends SIGTERM only after confirmation and verifies that the PID still refers to
the same process owned by the current user.

Project Cleaner scans only repositories configured in Git cards, and only after the person asks it to
scan. It looks for common build artifacts and for Xcode DerivedData whose recorded workspace belongs
to one of those repositories. It does not follow directory symlinks or cross volumes. Size estimates
are marked as lower bounds if the walk was incomplete. Expand the card to choose individual results;
moving them to the Trash requires confirmation and rechecks the directory identity and scope.

The SSH card reads concrete `Host` aliases from `~/.ssh/config` and included files when visible.
Wildcard and negated patterns are omitted, and favorites are saved per card. Connections use the
system SSH URL handler, or a handler selected in that card's settings. SSH itself resolves aliases
and their configuration; the widget does not construct shell commands or read private keys.

Translator uses Apple's installed Translation languages. It reads a selected passage on request when
Accessibility is already granted, otherwise uses copied text; language pairs and their direction are
set on the card. Hiding the card cancels an in-flight translation.

OCR Capture uses the system's interactive region selector and the existing out-of-process Vision
extractor. Its temporary image is removed after recognition; the resulting text is copied only if the
clipboard has not changed during capture. The card can copy it again or place it in a Quick AI draft.

Browser Tabs reads the open Safari and supported Chromium browser windows only after Load Tabs is
pressed. macOS may ask for Automation permission for each browser. Expanding the card reveals search
and switching; it verifies the saved window, tab position and URL before activating a tab. Browser
icons come from the installed applications. To show site icons, the card requests `/favicon.ico` from
up to 100 distinct HTTP(S) origins using an ephemeral session without cookies or a disk cache; these
requests contact those origins and are cancelled when the card is hidden. Browsers without a scripting
dictionary are not listed.


AI Sessions opens [SpeechCast Agents](agents.md) and shows what a real session is doing. The
compact card picks the session that needs the user first — awaiting approval, then controlling the
Mac, then a running turn, then the most recent — and draws its status word, task, harness and
project, live activity and a context gauge captioned "Context" so its percentage cannot read as
task progress. A row's status word takes the session state's tone — working reads as success,
approval and Mac control as pending, failure as failure, idle as neutral. The expanded card lists active sessions first, then recent
ones, and a row's menu offers Stop and Close. AI Usage shows a row per connected session's
context, the agent's own quota meters when it reports them (label, percent, reset time), and
current plan windows from the existing usage monitor. Failed,
stale and expired readings are omitted: a plan window older than 15 minutes or already past its
reset drops out. Neither card runs an agent.

## JSON widgets

A JSON widget is a UTF-8 file in the app's `widgets` Application Support directory. Existing schema 1
`status` and `list` documents remain valid. Presentation is controlled by SpeechCast; JSON contains
content, never dimensions, fonts or colors. For example:

```json
{
  "schemaVersion": 1,
  "template": "stats",
  "title": "Builds",
  "symbol": "checkmark.circle",
  "value": "24",
  "unit": "passed",
  "subtitle": "Today",
  "progress": 0.8
}
```

Optional named `profiles` let copies of a JSON card use independent data and actions. Select a
profile for each card in widget settings. Each profile may contain `compact` and `expanded`
objects with the same fields as the `expanded` object described below; missing fields inherit from the
document. Existing schema 1 files without profiles continue to work unchanged.

JavaScript widget files run in a separate JavaScriptCore context with a short execution limit.
Scripts that exceed the limit fail; if macOS cannot enforce the limit, scripts do not run.
`WidgetScriptRunnerTests` checks both a valid script and an interrupted infinite loop. The Settings
editor saves either a JSON or a JavaScript widget and previews both before saving.

```json
{
  "schemaVersion": 1, "template": "stats", "title": "Builds", "value": "0",
  "profiles": {
    "development": {"compact": {"value": "2"}, "expanded": {"template": "list", "items": [{"title": "Dev build"}]}},
    "production": {"compact": {"value": "8"}}
  }
}
```

All documents require `schemaVersion: 1`, `template`, and `title`. Optional common fields are
`symbol` (an SF Symbol name), `subtitle`, `value`, and `unit`. Supported templates are:

- `status`: an optional value and description.
- `stats`: an optional value, unit, description and `progress` between 0 and 1.
- `chart`: an optional value and numeric `samples` array, plotted from the supplied data.
- `list`: `items` with `title` and optional `subtitle`, `symbol`, `url` or `appBundleID`.
- `media`: `value`, `subtitle` and an optional absolute local image path in `image`.
- `timer`: `targetDate` as an ISO 8601 timestamp, and an optional description.
- `controls`: an `items` array of labeled links, application launches or switches. A switch has
  `isOn` (a Boolean) and both `onURL` and `offURL` (HTTP(S) URLs). A user action sends an ephemeral
  GET request to the corresponding URL; the switch changes only after a successful 2xx response.
  The initial state comes from `isOn` whenever the document is reloaded.

A document may have a `url` or `appBundleID` action; only HTTP(S) URLs and installed application
bundle identifiers are opened. Items may specify the same action fields. JSON does not execute shell
commands. The editor previews the same native renderer used by the launcher. JSON is static content;
external producers should atomically replace the file when updating it. The launcher watches the
widget directory while the strip is visible and reloads changed files without reopening the palette.

Cards expand in place in the carousel. The optional `expanded` object can override `template`,
`subtitle`, `items`, `value`, `unit`, `progress`, `samples`, `image`, `targetDate`, `url`, and
`appBundleID`; omitted fields inherit their compact values. Without that object, the expanded card
uses the original content with a wider layout. The same templates, data and action restrictions
apply in both presentations. For example:

```json
{
  "schemaVersion": 1, "template": "stats", "title": "Builds", "value": "24",
  "expanded": {"template": "list", "items": [{"title": "Latest build", "url": "https://example.com"}]}
}
```

The widget settings select horizontal or vertical gesture direction. Both modes show a single
horizontal row and remember its position; vertical gestures move the same row.

The Endpoints card sends an HTTP(S) `HEAD` request to the configured URL while that card is
visible, with a 30-second refresh interval and a short timeout. It does not persist response bodies
or headers. URLs containing embedded credentials are rejected. Each duplicated card keeps its own
address and result.

Each profile refreshes while visible every 15, 30 (default), 60 or 300 seconds. The scale counts
non-terminating pods by Ready, Pending and Error. Hover for counts. The rollout status word is
Failed when a Progressing condition reports False, a ReplicaFailure is set or a pod sits in an
error state; Ready only once the controller has observed the generation and every old replica has
been replaced; otherwise Updating.

The Kubernetes card requires an explicit kubeconfig, context and namespace for each profile.
Use Save in the Context menu in Settings to remember a file and context. In the expanded card,
choose a saved context to restore its kubeconfig, namespace and workload in one step. Only paths
and selection metadata are stored. Pod replies are capped at 24 MiB for large namespaces.
Contexts and namespaces are loaded on request; `kubectl` is never asked to switch the global context.
Resource lists and metrics refresh only while the card is visible. Selecting a pod reads at most 50
lines and 16 KiB of logs; log text stays in memory and is discarded on collapse or hide. Commands run
without a shell in a bounded process group and are stopped on cancellation. Metrics require the
cluster's Metrics Server and appropriate read permissions.

The Docker card uses an explicitly configured Docker context and read-only `ps`, `image ls` and
`stats --no-stream` calls. It never switches the global context. Checks run only while the card is
visible, share the bounded process runner, and keep each card's result separate.

The SSH card opens an explicitly configured host or SSH alias through macOS's registered SSH URL
handler only when Connect is pressed. It does not store passwords or start background connections.
If no port is set, the SSH client's own configuration applies.

The Focus card can run a regular session or a Pomodoro cycle with independent work and break
durations. It uses the existing Focus session clock and persistence; app and website blocking is
paused during breaks and resumes in work phases. A paused cycle retains its current phase.

The CI/CD card reads recent GitHub Actions workflow runs or GitLab pipelines using a user-supplied
API URL (`/repos/OWNER/REPO/actions/runs` for GitHub or `/api/v4/projects/ID/pipelines` for GitLab).
Remote API URLs require HTTPS and cannot contain query parameters or embedded credentials. Optional
bearer tokens stay in the login Keychain, are bound to the saved server origin, and are not copied
to duplicate cards. Redirects are refused; response bodies are limited to 256 KiB and remain in
memory. Checks run only while the card is visible.
