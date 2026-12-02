# Rune project explorer

A native Luau plugin for OpenCode Rune. It adds independent checkout shortcuts
and a **Session explorer** sidebar:

**Server → Project → Checkout → Session**

Projects with one checkout show sessions directly under the project.

## Compatibility

Tested with Rune `v0.0.0-dev-520`, native plugin contract `1.15`.
This is **not** an npm/TypeScript OpenCode backend plugin. Rune is a development
build; newer versions may change its plugin API.

## Install

Clone the repository:

```sh
git clone https://github.com/nhibberd/opencode-rune-project-plugin.git
```

Add these arguments to your existing Rune desktop launch command:

```sh
--plugin-dir /absolute/path/to/opencode-rune-project-plugin --plugin-hot
```

Use the native `opencode-desktop` executable, not the OpenCode backend CLI.
Keep your existing server URL and authentication settings. This plugin does not
start, replace, or upgrade your backend.

Rune also supports installed plugins under its GUI data directory at
`plugins/checkout-entries/`. Its first launch asks for permission to enable the
plugin. The GUI data directory depends on the profile; it is not the backend's
configuration directory.

Enable Rune's **vertical/side tabs** to show Session explorer.
Start with the **One list** sidebar mode. Rune's native open-tab list remains;
the plugin cannot hide or replace it.

## Use

### Home checkouts

- Select a project on Home, then use **Add folder** to pin a checkout under it.
  With no project selected, the folder becomes its own project in the plugin.
- Click a checkout to open a draft in that exact directory.
- Use its **…** button to rename, recolor, change its built-in icon, copy its
  directory, or remove the shortcut.
- Command palette: **Checkouts: Pin current directory** and **Checkouts: Add folder**.
- The published plugin starts with no predefined checkout paths.

### Session explorer

- Expand a server, project, or checkout to show its sessions.
- Click a session to open it on its own server.
- Right-click a session to **Archive session** or **Delete session…**.
  Delete asks for confirmation and permanently deletes that session and its
  child sessions. Archive preserves history and can be undone through the server's
  normal archive controls.
- Right-click **Mark unread** to save an explorer-only unread dot. It survives
  restarts and clears when you open that session, including through native tabs.
  It does not change Rune's native unread state or send a server request.
- Rows have padded, rounded hover/selection backgrounds. Inactive labels are
  muted; the selected session and active server/project/checkout labels are bright.
- Hover or keyboard-focus a project or checkout to reveal **+** for a new draft.
- Project **…** opens **Move up**, **Move down**, and **Remove from explorer**.
  The menu shows the exact project path so duplicate names can be distinguished.
- Use **Checkouts: Restore hidden project** to undo a removal.
- Order, removals, and expanded sections survive restarts. Project preferences
  are scoped by server and canonical project directory.
- Removing a project only hides its explorer entry. It does not delete folders,
  sessions, checkouts, or backend projects. Rune's native project list and Home
  checkout shortcuts stay unchanged. Refresh does not restore removed entries.
- New projects without a saved position follow the custom-ordered projects.

The explorer has its **own** project list. Rune does not expose its visible
project list to plugins, so the two lists do not automatically match.

Only defined checkouts appear under a project. If a known project has none,
the explorer uses its root directory. Session paths and worktrees do not create
extra checkout entries. Projects are discovered from pinned checkouts and
Rune's known sessions, not every historical backend project.

### Session history and dots

- Only non-archived, top-level sessions for the exact checkout directory appear.
- Sessions must also be known to Rune's native session list. Older backend-only
  history stays hidden to avoid Rune opening it with an unnamed tab; nothing is
  deleted or archived. This is not a mirror of the other desktop app's list.
- History is loaded in pages of 50, newest first, with no age cutoff.
- **Load older sessions** fetches another page; **↻** refreshes projects and history.
- Yellow dot: a permission or question needs input.
- Text-colored dot: a completed session has not been viewed, or you marked it unread.
- Every session reserves the same fixed-width status column, even without a dot.
  Long titles truncate before it and cannot overlap the indicators.
- Busy sessions use a loading icon. Opening a session uses Rune's normal viewed
  reporting to clear automatic unread state.

## Limits

- Rune's client-local manual unread flag is not exposed to plugins; the explorer
  saves its own marks separately.
- The explorer has a 420-point scroll limit because Rune does not give plugin
  sections a share of the remaining sidebar height.
- Project removal and ordering affect the explorer, not Rune's native lists.
- Icons use built-in choices, not uploaded images.
- Folder paths currently use Unix-style absolute paths.
- Live remote-server interactions and older-page navigation have not been fully
  tested.

## Data and permissions

Checkout names, paths, colors, icons, and explorer preferences are saved by
Rune's plugin store in its local GUI profile. They are not written into the
repository. Server requests use Rune's existing connections.

The plugin reads project and session metadata and opens drafts or existing
sessions. Session context-menu actions can archive or permanently delete history
on that session's server. It does not send prompts, change backend project
identity, or move checkout files.

## Tests

With Python 3 and the tested Rune native binary:

```sh
python3 test.py /path/to/opencode-desktop
```

This runs grouping, custom ordering, removal/restoration filtering, server
separation, non-archived history parsing, and unread-status assertions inside
Rune's native Luau runtime. It uses a temporary GUI profile, no live backend,
and sends no prompts. Archive/delete checks use mocked requests and cover
confirmation, cancellation, server targeting, and failures.

The installed development copy was also checked with `luau-lsp` and native
scripted live tests for session routing, saved expansion, hover controls, and
status-dot spacing. Use Rune's matching `opencode.d.luau` definitions and
`@opencode` module aliases when checking types.
