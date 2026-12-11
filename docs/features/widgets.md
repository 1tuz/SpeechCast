# Widgets

The launcher displays one horizontal row of cards while its search field is empty. The card width is
one or two units. The board and each card's settings remain in `widgets-board.json` under the app's
Application Support directory. Widget sampling stops when the launcher is hidden; system, storage,
Git, weather and media probes run only for visible cards.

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

The optional `expanded` object enables a native details popover. It can override `template`,
`subtitle`, `items`, `value`, `unit`, `progress`, `samples`, `image`, `targetDate`, `url`, and
`appBundleID`; omitted fields inherit their compact values. The same templates, data and action
restrictions apply in both presentations. For example:

```json
{
  "schemaVersion": 1, "template": "stats", "title": "Builds", "value": "24",
  "expanded": {"template": "list", "items": [{"title": "Latest build", "url": "https://example.com"}]}
}
```

The widget settings select horizontal or vertical gesture direction. Both modes show a single
horizontal row and remember its position; vertical gestures move the same row.
