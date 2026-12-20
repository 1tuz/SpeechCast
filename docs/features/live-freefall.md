# Live and the Freefall client

[Freefall](https://github.com/walidboulanouar/freefall) is a local Computer Use assistant for macOS
with a screen-reading model and a companion app. SpeechCast Live does not duplicate it: it runs
Freefall's own command-line client for the one thing the two share — reading an app's accessible
controls and acting on one of them — and leaves the overlay, the cloud Live mode and the planners
to Freefall itself. Upstream is MIT licensed.

## Invariants

- **The client is run as it ships, never through a shell.** `FreefallLocalClient` starts
  `freefall-client` with an argument list: `elements --app <bundle>` to read and
  `elements --mode dry-run|background --app <bundle> <line>` to act. The bundle id and the command
  line are validated before the process starts, and nothing else upstream offers is reachable.
- **Four commands, and one of them never from the voice path.** Upstream accepts `press #N`,
  `focus #N`, `point #N` and `type #N "text"`. Live writes only `press` and `type`; it never holds
  a key or a button, never moves the pointer, and has no Drive mode.
- **A command names a control by its line, which was just read.** Live matches the spoken label
  against the table, reads the table again before acting and refuses when it changed. A missing
  label and an ambiguous one are errors, not guesses.
- **Every action asks.** Reading a table needs one consent per Live session; acting needs one
  consent per action, shown with the bundle id, the control and the exact line.
- **The process is bounded.** Stop, cancellation and a 15-second timeout kill it. Nothing it
  prints, no audio and no screen frame is written to disk by Live.

## What the client sees

`freefall-client elements` reports the controls of the app's **unoccluded** windows. When another
window covers the app, the table shrinks to what is still visible and may be empty, while
`freefall-client ax` keeps listing the whole tree. Live reports that as "The control was not found
in the window"; bringing the app to the front restores the table. On this Mac the table was read in
15–55 ms.

Bundle ids are case-sensitive: Calculator is `com.apple.calculator`. Settings › Live accepts only a
running app, chosen from the running applications, so the id comes from the system and not from
typing.

## Guide

In Guide mode `LiveGuideController` walks the target's accessibility tree itself, finds the one
control whose title or description equals the spoken label, and draws a borderless, non-activating
outline around it for five seconds. It needs Accessibility for SpeechCast, sends no input, and
refuses when the app has more than one window or the label matches twice.

## Where it is found

`/Applications/Freefall.app/Contents/MacOS/freefall-client`, then `freefall-client` on the search
path; Debug builds also look beside the app in `Tools/`, where a local build of upstream can be
copied. Settings › Live reports whether the client was found and says where to get it when it
is not; SpeechCast downloads nothing.

## Verified on this Mac

On 2026-12-19 the client built from upstream commit `67d3757` ran from the signed Debug app against
TextEdit and Calculator:

- `elements --app com.apple.TextEdit` returned the window's five controls.
- In Dry-run, "нажми 5" produced `press #12` as a plan and sent nothing.
- In Background, after the approval, `press #12` set the Calculator display to 5 and the table
  read before and after differed.
- In Guide mode, the same phrase and "покажи, где 5" drew a 56×56 outline over the button and
  changed nothing.
- An occluded Calculator returned an empty table and a readable error.

On 2026-12-20 the standalone client previewed and then typed into a disposable text field in
Background. The field reported the new value. The Dev app had no Accessibility grant and refused
the action before dispatch. End-to-end typing from Live remains unverified, as do standalone
`focus`, `point`, a multi-window target, and the upstream overlay and planners.
