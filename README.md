# Omnia

![The Omnia notification center](preview.png)

A centralized notification center for the Omarchy bar. Omnia keeps an
organized, searchable inbox of notifications in place of the basic stack:
grouped by application, with an unread badge, inline actions, Do Not Disturb,
and display settings that live in the bar itself. Everything runs inside the
existing `omarchy-shell` process.

`io.github.d4c.omnia` — Omarchy 4.5 / 4.6+ shell plugin.

## What you get

- An inbox that survives a shell restart: the most recent notifications are
  kept in a private state file.
- Grouping by application (on by default), search, and a comfortable or
  compact density, switchable from the center's footer.
- Heads-up cards for new arrivals on every monitor, stacked in the corner the
  bar leaves free. Critical cards wait until you dismiss them; the rest fade
  after their sender's time.
- A bar bell with an unread count, an active-state color for new mail, and a
  muted icon while Do Not Disturb is on.
- Inline action buttons from the sending application, plus dismiss, clear all,
  and per-application sections.
- Theme-native colors and spacing: transparent bars, every Omarchy theme, and
  both horizontal and vertical bar layouts.
- Plain-text bodies only. Sender markup, links, and image paths are not
  rendered, and icons are looked up through the icon theme by name.

Omnia is a notification **center**, not a stack of cards you have to chase: a
new arrival shows a single heads-up card and then joins the inbox, where it
stays until you read it. Cards never repeat for an update to a notification you
have already seen, they stop while Do Not Disturb is on, and opening the center
takes down any card already on screen. Sender-provided buttons stay in the
center. Turn cards off entirely with the `toasts` setting below.

Only one process can own `org.freedesktop.Notifications`, so Omnia replaces
`omarchy.notifications` rather than running beside it (see below).

## Requirements

- Omarchy 4.5 or newer with the Omarchy shell (Quickshell) running.
- `busctl` from systemd, used once to check whether another notification
  daemon owns the bus.
- A Nerd Font for the bar and panel glyphs (the Omarchy default provides one).
- No extra packages, Python, or background processes.

## Install

Install the plugin with the Omarchy plugin command:

```sh
omarchy plugin add github.com/djawadv/omnia
```

Make Omnia the notification daemon by turning off the built-in one first:

```sh
omarchy plugin disable omarchy.notifications
omarchy-shell shell rescanPlugins
```

Then enable Omnia and place its widget in the bar's right section:

```sh
omarchy plugin enable io.github.d4c.omnia right
```

If you install from the Omarchy marketplace instead, perform the same two
steps: disable `omarchy.notifications`, rescan, and enable
`io.github.d4c.omnia`.

### If another daemon already owns the bus

Omnia will not fight for `org.freedesktop.Notifications`. When another daemon
is active it stays loaded, keeps collecting what it can, and the center shows a
status banner explaining the situation. Disable the other daemon (for Omarchy,
`omarchy plugin disable omarchy.notifications`) and press **Retry** in the
banner, or restart the shell. Omnia notices a free bus within a few seconds.

## Usage

| Where | Action |
| --- | --- |
| Bar, left click | Open or close the Omnia center |
| Bar, right click | Toggle Do Not Disturb |
| Bar, middle click | Mark everything read |
| Center, `/` | Focus search |
| Center, `D` | Toggle Do Not Disturb |
| Center, `C` | Clear all notifications |
| Center, `Esc` | Close (clears search first when the search field has focus) |
| Heads-up card, click | Go to the app: runs the notification's default action |
| Heads-up card, **×** | Hide that card; the notification stays in the inbox |
| Center, click a card | Same as a card click: runs its default action |

Inside the center:

- Each card shows the application, summary, body preview, relative time, and up
  to four action buttons the sender provided. The sender's `default` action is
  what clicking the card runs, so it is not repeated as a button.
- Clicking a card opens the thing the notification is about, using the
  `default` action the sending application declared. A notification without one
  has nothing to launch, so clicking it leaves the entry in place.
- The **×** on a card dismisses that notification and tells the sender it was
  dismissed.
- The bell button toggles Do Not Disturb; the trash button clears the inbox.
- **Grouped / Flat** switches grouping by application.
- **Comfortable / Compact** switches row density.
- Search matches application names, summaries, and bodies.

## Settings

Settings are read from the widget's inline `shell.json` entry and can be edited
in the Omarchy bar settings panel:

| Key | Type | Default | Meaning |
| --- | --- | --- | --- |
| `toasts` | boolean | `true` | Show heads-up cards for new arrivals |
| `groupByApp` | boolean | `true` | Group the inbox by sending application |
| `density` | `comfortable` / `compact` | `comfortable` | Row density |
| `maxHistory` | integer (20–500) | `100` | Notifications to keep |
| `timeFormat` | `auto` / `24h` / `12h` | `auto` | Relative timestamps and clock format |
| `badgeStyle` | `count` / `dot` | `count` | Show a count or only an active dot in the bar (vertical bars always use the dot) |
| `panelWidth` | integer (320–560) | `420` | Center width in logical pixels |

The widget defaults to the `right` section. It works in `left`, `centerBegin`,
`center`, `centerEnd`, `tray`, and `right`, and adapts to vertical bars by
dropping the numeric label and using the active color.

## State and IPC

Notifications are stored in:

```
~/.local/state/omarchy/omnia/data.json
```

The directory is created `0700` and the file `0600`; writes are atomic. The
store holds plain text snapshots plus the Do Not Disturb flag. Deleting the
directory is a clean reset.

A notification the sender marks **transient** is kept in memory for the
current session only: it shows in the center while the shell is running and is
never written to the state file, so a restart cannot bring back a message that
was meant to be ephemeral. The live notifications Omnia holds for sender
actions are bounded by the same history limit.

A row written by an older version carries no such flag, so it cannot be shown
to be safe to keep: it is still displayed for the session after the update and
then left out of the next save. Later saves use store version 2, where every
row records whether it may be kept.

Command-line controls:

```sh
omarchy-shell omnia status          # active, blocked, error, or starting
omarchy-shell omnia dnd             # on or off
omarchy-shell omnia toggleDnd
omarchy-shell omnia clear
omarchy-shell omnia retry           # re-check the notification bus
omarchy-shell omnia.panel toggle    # open/close the center on every monitor
```

## Dependencies between plugins

Omnia is self-contained:

- It does not read another plugin's service or files.
- It uses only the capability-scoped `PluginBarApi` / shell facade handed to an
  installed plugin, and its own service.
- It never starts a second Quickshell process.
- It never depends on authentication services.

## Security

This plugin is designed to pass the Omarchy automated security baseline:

- No remote downloads or pipe-to-shell installers, and no network access.
- No privilege escalation, no privileged helper, and no authentication service.
- No temporary PID files or background daemons.
- Notification contents are bounded and sanitized before storage; bodies are
  rendered as plain text; sender-supplied icon names are restricted to plain
  theme icon names, never file paths.
- The state directory is private (`0700`) with a `0600` store, and symlinks at
  the store path are removed rather than followed.
- No symlinks inside the repository.

## Removal

```sh
omarchy plugin disable io.github.d4c.omnia
omarchy plugin remove io.github.d4c.omnia
omarchy plugin enable omarchy.notifications
```

`omarchy plugin remove` deletes the plugin directory. To clear the saved
notifications too:

```sh
rm -rf ~/.local/state/omarchy/omnia
```

## License

MIT — see [LICENSE](LICENSE).
