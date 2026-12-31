<img src="logo.svg" alt="" width="96" height="96">

# Respec

**Switch your whole desktop between projects.**

![Switching from a website project to a novel and back: the same windows return to the same places, still running](preview.gif)

Create-a-class for your [Omarchy](https://omarchy.org) desktop. Arrange your windows for a task, save them as a loadout, and pick it from a TUI to get them all back: after a reboot, or when switching from one project to another.

A loadout holds each window's app, workspace, tile position and size, and floating, pinned or fullscreen state. For terminals it also holds the folder and the program that was running; for browsers, the pages you choose.

The picker shows what is in each loadout before you launch it:

![The picker, with a preview of the coding loadout](preview.png)

## Install

As an Omarchy shell plugin, which adds a button to the bar that opens the picker:

```bash
omarchy plugin add https://github.com/JamesKruik/omarchy-respec.git --enable
```

That is all it needs. To also use it as a command, and for the optional extras below, link the script the plugin came with:

```bash
ln -s ~/.config/omarchy/plugins/io.github.jameskruik.respec/bin/respec ~/.local/bin/
```

Or without the plugin: it is one Bash script, so clone this repository anywhere and link that copy instead.

```bash
ln -s "$PWD/bin/respec" ~/.local/bin/
```

### Requirements

Omarchy with its shell and Hyprland's Lua configuration; tested on Omarchy 4.6.3 with Hyprland 0.57.2. There is nothing else to install. Respec is a Bash script that uses only what Omarchy already ships: Hyprland, `jq`, `fzf`, `gum`, the usual command-line tools and Omarchy's own commands. The apps in the [default loadouts](#default-loadouts) are optional.

### What it touches

- It never edits your configuration. The extras below are yours to add.
- It writes only its own files: your loadouts in `~/.config/omarchy/loadouts/`, its state in `~/.local/state/omarchy/loadouts/`, and what is open now in `$XDG_RUNTIME_DIR`. That has to be a private folder, as it is on Omarchy; Respec stops rather than use a shared one such as `/tmp`. Changing a workspace's tiling layout goes through Omarchy's own command, which remembers it.
- It makes no network requests of its own, collects nothing and needs no root access. A browser it opens loads the pages in the loadout.
- Launching a loadout runs the commands saved in it, so only use loadout files you trust. The address of a web app is taken from its window, so it is checked and handed over as an address, never run as a command.

### Optional extras

To open the picker from the Omarchy menu, add this to `~/.config/omarchy/extensions/omarchy-menu.jsonc`:

```jsonc
"respec": {"icon":"󱂬","label":"Respec","action":"omarchy-launch-tui --app-id=TUI.float respec"},
```

To open it with a key, add this to `~/.config/hypr/bindings.lua`:

```lua
o.bind("SUPER + CTRL + ALT + L", "Respec", "omarchy-launch-tui --app-id=TUI.float respec")
```

`TUI.float` makes it a floating window, so it does not disturb the layout you are saving.

Without the plugin, nothing runs Respec when you log in. To have it offer your last loadout then, as the plugin does, add a login hook:

```bash
mkdir -p ~/.config/omarchy/hooks/post-boot.d
cat >~/.config/omarchy/hooks/post-boot.d/respec <<'HOOK'
#!/bin/bash
~/.local/bin/respec offer-restore
HOOK
```

If you added this hook for version 1.0, you can delete it. Keeping it does no harm: you are still asked only once.

### Update and remove

```bash
omarchy plugin update io.github.jameskruik.respec
omarchy plugin remove io.github.jameskruik.respec
```

Before removing it, launch each loadout marked ○, and `unsaved`, to get at any windows that are still hidden. Then remove the link and any extras you added:

```bash
rm -f ~/.local/bin/respec ~/.config/omarchy/hooks/post-boot.d/respec
```

Your saved loadouts are kept. To delete them too, remove `~/.config/omarchy/loadouts/` and `~/.local/state/omarchy/loadouts/`.

## Quick start

1. Open the windows you want for a task, and arrange them across your workspaces.
2. Click the Respec button in the bar.
3. Press ctrl-s, and type a name such as `my project`.
4. Choose which terminal programs should start again. All of them are selected; x or tab toggles one, and enter confirms. An unselected one opens as a plain shell in the same folder.
5. For each browser window, enter the pages to open, separated by spaces. Leave it empty for a new tab.

To get it back, click the button, pick the loadout and press enter. If windows are open, you are first asked whether to save the desktop you are leaving; escape goes back without switching.

## Use

Open the picker with the bar button, or by running `respec` if you linked the command. Type to search. The lower half draws the selected loadout's workspaces.

| Key | What it does |
|---|---|
| enter | Launch the loadout |
| ctrl-s | Save the desktop as a loadout, new or existing |
| ctrl-e | Edit what it opens |
| ctrl-r | Rename it |
| ctrl-d | Delete it, keeping its open windows |
| esc | Close the picker |

● marks the active loadout, and ○ one whose windows are still running, hidden.

Everything is also a command. Quote names that have spaces.

| Command | What it does |
|---|---|
| `respec` | Open the picker |
| `respec launch <name>` | Switch to a loadout, without offering to save first |
| `respec save <name>` | Save the open windows |
| `respec edit <name>` | Change what it opens |
| `respec rename <name> <new-name>` | Rename it |
| `respec delete <name>` | Delete it |
| `respec show <name>` | Draw its workspaces |
| `respec list` | List all loadouts |
| `respec defaults` | Add back missing default loadouts |
| `respec at-login [ask\|restore\|off]` | Show or set what happens [at login](#at-login) |
| `respec offer-restore` | Do that now, once per session; the plugin runs it for you |

### Change a loadout

To change the layout, launch the loadout, rearrange the windows, and save it again under the same name. The pages you entered for its browsers are filled in again.

To change what a window opens, press ctrl-e and pick the window. You can change its command, workspace, folder (terminals) or pages (browsers and web apps), or remove it. "Edit as a file" opens the whole loadout in your `$EDITOR`.

### What happens when you switch

- **Switching never closes anything.** The windows you leave are hidden, still running, and come back when you launch their loadout again.
- **You always land on workspace 1,** whichever workspace you were on when you saved.
- **Nothing is opened twice.** If a loadout needs something that is already open in another, that window moves to its new place, and moves back when you return. Terminals count as the same when they run the same program in the same folder. A browser window is reused if the loadout lists no pages for it, or if it was opened on those same pages.
- **Windows that are in no loadout go to `unsaved`.** Launch it to get them back. When you switch away from them they are also written to disk, so launching `unsaved` after a reboot reopens them next to whatever is open by then.
- **After a reboot you can pick up where you were.** A notification offers to restore the last loadout you used; see [At login](#at-login).
- **Launching the active loadout resets it:** closed windows are reopened, everything goes back in place, and windows you opened since move to `unsaved`.

### At login

When you log in, the plugin offers to restore the last loadout you used. There is nothing to set up. It comes back as you last saved it, without later changes. The offer stays on screen until you answer it, even if the shell restarts. If you log out without answering, you are asked again next time. If you were on `unsaved`, there is nothing to offer.

To change that, run one of these:

```bash
respec at-login restore   # reopen it without asking
respec at-login off       # do nothing
respec at-login ask       # ask, as at first
```

If the offer does not appear, `journalctl --user -b -t respec` says what was decided.

## Default loadouts

These are added the first time the picker opens, using your own default browser, editor, terminal and coding agent. Apps you do not have are left out. They are ordinary loadouts, so change or delete them freely; `respec defaults` adds back any that are missing.

| Loadout | Workspace 1 | Workspace 2 | Workspace 3 |
|---|---|---|---|
| `coding` | Editor, coding agent | Spotify | Browser on GitHub |
| `writing` | LibreOffice Writer, browser | Obsidian | Spotify |
| `research` | Browser, Obsidian | Coding agent | |
| `communication` | Gmail, Google Calendar | Discord, WhatsApp | |
| `relax` | YouTube | Spotify, Discord | |

Loadouts are JSON files in `~/.config/omarchy/loadouts/`. The `unsaved` windows and the name of the last loadout are kept in `~/.local/state/omarchy/loadouts/`. These files contain the command lines of your terminal programs, so check them before sharing or committing them.

## Limits

- Programs are started again, not resumed. Edit the command to continue where you left off, for example `claude --continue` or `tmux new -A -s work`.
- Hyprland cannot see a browser's tabs or profile. Enter the pages when saving; for a profile, add it to the command, as in `google-chrome-stable --profile-directory="Profile 2" --new-window`.
- Windows in a tab group are restored as separate tiles, and scrolling columns that stack several windows as separate columns.
- Terminals reopen in your default terminal.
- Each workspace reopens on the monitor it was saved on. If that monitor is unplugged, it opens on another one, scaled to fit. Loadouts saved before monitors were remembered go by the numbers Omarchy gives each monitor; save them again to store the monitor.
- Scratchpad and minimized windows are left alone.

## Troubleshooting

- **A window seems to be gone.** It is hidden, not closed. Launch the loadout marked ○ it belongs to, or `unsaved`.
- **"Opened without" an app.** Its window did not appear within 20 seconds. Check its command with ctrl-e.
- **"Another loadout is still opening".** Wait for the first one to finish.
- **`respec` is not found.** Only the bar button works without the link; see [Install](#install).

## Test

The tests rebuild real windows in a hidden nested Hyprland, using the runner from Omarchy's repository:

```bash
OMARCHY_SOURCE=~/path/to/omarchy test/all
```

## License

[MIT](LICENSE), copyright James Kruik. Respec bundles no third-party code. It is a community plugin, not part of Omarchy.
