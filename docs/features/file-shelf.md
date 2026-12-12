# File Shelf

File Shelf is a separate, collapsible horizontal row beneath the launcher widgets. It accepts file
URLs dragged from Finder or File Search and can drag them back out. Its context menu opens Quick Look,
Finder and the system share picker, or removes an entry. The shelf also appears in File Search so a
result can be dragged onto it. Clearing the shelf removes only its references.

The shelf is off by default. Settings can hide an empty shelf until a file is dragged over the launcher,
turn thumbnails off, and choose whether its contents survive a restart. Saved entries contain file URLs
and bookmarks in `Application Support/<bundle id>/file-shelf.json`; file contents are never copied.
Turning off content saving removes that file while retaining the current session's entries.

Settings backups include the shelf preferences, but never include the local file references.
