# <img src="docs/logo.png" width="56" align="absmiddle" alt=""> *Copón, copín y...* **copete**

**English** · [Español](README.es.md)

[![License: AGPL-3.0-or-later](https://img.shields.io/badge/license-AGPL--3.0--or--later-blue.svg)](LICENSE)

Clipboard history for the macOS menu bar. A native app (Swift) with no dependencies and no network connections.
Its name is Spanish for the crest of a bird, like the one in the icon.

![Copete's panel with the preview of an image](docs/panel.png)

The app and the command line tool are in English and Spanish. They follow the language of your Mac, or the one you
choose for Copete in System Settings › General › Language & Region › Applications.

## ✨ Changelog

### December 2026

| | |
|---|---|
| 🔐 **Encrypted history** | A switch in the settings encrypts everything Copete stores. Touch ID or your password unlocks it once. [How it works](#encryption) |
| 🔒 **Lock on demand** | Hide the history with the padlock, <kbd>⇧</kbd><kbd>⌘</kbd><kbd>L</kbd> or `copete lock`, and bring it back with `copete unlock`. |
| ⌨️ **Command line tool** | `copete` lists, searches, copies and edits your clips, with completion in zsh, bash and fish. [Commands](#command-line) |
| 📋 **Copy from a pipe** | `echo test \| copete` works like `pbcopy`, also with images. |
| 🌍 **English and Spanish** | The app and the command line tool follow the language of your Mac. |
| 🌆 **Blade Runner theme** | Light or dark, like the system. |

## Screenshots

The Blade Runner theme, which follows the light or dark mode of the system:

![Panel and preview with the Blade Runner theme](docs/blade-runner.png)

| Private mode | Settings |
|---|---|
| ![Panel with the private mode notice](docs/private-mode.png) | ![Settings window](docs/settings.png) |

## Installation

There is no compiled version: you build it on your Mac, with macOS 14 and Xcode 16 or later.

```sh
git clone https://github.com/andreub/copete.git
cd copete
./scripts/build-app.sh
open dist/Copete.app
```

## Usage

1. Copy text, images or files as usual: Copete saves them.
2. Click the bird in the menu bar.
3. Click a clip: it goes to the clipboard, ready for ⌘V.

- **Buttons when the mouse is over a clip:** preview, edit, pin and delete. The one you are about to click is
  highlighted. Pinned clips stay at the top and never expire.
- **Preview:** also with the space bar (when you are not searching) or ⌘Y. Files use Quick Look. A setting shows it
  every time you open the panel. It hides while a search has no results. Click it to edit the clip.
- **Right-click a clip:** every action. It says what a click and an ⌥ click do. From the keyboard: → (when you are not
  searching) or ⌃↩ on the selected clip, then ↑ ↓ and ↩.
- **Edit (⌘E):** change the text or the name of a clip. You can also search by name.
- **Edit images:** they open in Preview, and the clip is updated every time you save (⌘S). To name an image:
  right-click › *Rename*.
- **Themes:** System, Light, Dark, Cardinal, Forest, Night, Paper and
  [Blade Runner](https://github.com/andreub/blade-runner.nvim) (light or dark, like the system), in the settings.
- **Search:** type with the panel open. Case and accents do not matter. `image` shows only the images, and the texts
  with that word.
- **Right-click the icon:** private mode, clear history, settings and quit.
- **Keyboard (optional):** ↑ ↓ and ↩, ⌘1–⌘0 for the first ten, ⎋ to close, ⇧⌘F for plain text, ⇧⌘P for private mode,
  ⇧⌘L to lock an encrypted history, ⇧⌘⌫ to clear the history (it asks first) and ⌘, for the settings (⎋ closes them). In the settings you can turn on a
  global shortcut that opens the panel next to the pointer.
- **Formatting:** kept by default. *Plain text* removes it; ⌥ when choosing a clip does the opposite.
- **Paste directly:** optional, in the settings. It needs the Accessibility permission.

## Command line

`./scripts/install-cli.sh` links `copete` into `~/.local/bin` (or the folder you give it). It works whether the app is
open or closed; if it is open, it is updated at once.

```sh
copete                         # the history, with the number of each clip; ▸ is what is on the clipboard
copete 2                       # puts clip 2 on the clipboard (--plain: without formatting)
echo test | copete             # copies the input, like pbcopy; also images: copete < photo.png
copete list invoice            # searches; -n 50 to see more, --json for scripts
copete get last                # writes the most recent clip; -o photo.png for an image
git diff | copete add --name "My diff"
copete pin 2                   # also unpin, rename and delete
copete private                 # turns private mode on or off; also on, off and status
copete lock                    # locks an encrypted history; copete unlock asks for Touch ID, with the app open
copete open                    # opens the panel
copete completion install      # completion with the Tab key
```

Completion works in zsh, bash and fish, and offers your clips too. In zsh, `copete` and Tab steps through the history
(⇧Tab goes back) and Return copies the chosen clip; after a letter, it completes the commands. `install` detects your
shell and adds a line to `.zshrc` or `.bash_profile` (in fish, it creates a file); `copete completion zsh` only writes
the script.

Number 1 is always the last clip copied or used, so the numbers move when you copy: check the list before deleting.
For scripts, `add` and `list --json` give a fixed reference that works like the number: `copete get id:22`.

`copete --help` explains everything. Commands exit with 0 if all goes well, 1 if they fail and 2 if they are written
wrong. In private mode, `add` saves nothing.

## Private mode and privacy

- In **private mode** (the switch in the panel, ⇧⌘P with the panel open, or a right-click on the icon) nothing you copy
  is saved, not even after you turn it off. The icon is crossed out, and the mode is kept after a restart. Earlier clips
  are still available.
- Copete does not save what other apps mark as confidential or temporary ([nspasteboard.org](https://nspasteboard.org)),
  or what you copy from the excluded apps.
- The history is in `~/Library/Application Support/Copete/clips.sqlite`, in a folder that only your user can read. It is
  **not encrypted unless you turn that on** (see below).
- While you edit an image there is a temporary copy in the `Edits` folder, next to the history. It is deleted when you
  quit Preview or Copete.
- macOS may ask for permission to read the clipboard. Choose to always allow it in System Settings › Privacy & Security.

## Encryption

Turn on *Encrypt the history* in the settings. It encrypts what is already stored and everything you copy from then on;
turning it off stores it in the clear again. It needs a Mac with Apple silicon or the T2 chip.

- **Unlocking:** with Touch ID, Apple Watch or the password of your Mac, the first time you open the panel. It stays
  unlocked until you lock it or quit Copete. What you copy while it is locked is saved too, already encrypted.
- **Locking:** ⇧⌘L or a padlock in the panel, *Lock History* when you right-click the icon, or `copete lock`. It hides
  the history, also from the command line, until you unlock it again. From the panel, which stays open, the same key or
  padlock unlocks it. Locking closes the clip editor without saving, and
  changes made later to an image open in Preview no longer reach its clip. The last thing you copied stays on the
  clipboard.
- **Command line:** it uses the open app, so it does not ask again. With the app closed, or signed ad hoc, each command
  that needs the history asks. The Tab key never asks: it only offers clips if the app is unlocked.
- **What is encrypted:** texts, formatting, images, thumbnails, names, file paths and source apps (AES-256-GCM). Dates,
  image sizes, the order and which clips are pinned are not.
- **The key** is protected by the Secure Enclave and never leaves your Mac. If the Mac breaks, or you move to another
  one, **the history cannot be recovered**, pinned clips included. Turn encryption off before moving.
- **What it does not protect:** the clipboard itself, which other apps can read; the history while it is unlocked, which
  any program of your user can read with the `copete` command; images open in Preview; and earlier backups of the
  history, for example in Time Machine.

## Limits

- Text (with its RTF/HTML formatting) up to 1 MB, and images up to 20 MB. Images are saved as PNG, so a GIF loses its
  animation.
- Images that are not pinned take 500 MB at most; beyond that, the oldest are deleted.
- For files, the path is saved and not the content: if you move or delete the file, that clip stops working.
- If a copy has both text and an image (for example, spreadsheet cells), the text is saved.
- The source app is the one in front when the copy is detected, unless the app says otherwise.
- The clipboard is checked every 0.5 s: if you copy twice faster than that, the last one is saved.

## Development

It needs macOS 14 and Xcode 16 or later.

```sh
swift test                 # tests; they use private pasteboards. One opens the app with sample data for a few seconds
./scripts/build-app.sh     # creates dist/Copete.app
./scripts/reopen.sh        # closes Copete and opens the last build
./scripts/make-icon.sh     # regenerates the icon if you change BirdShape.swift
dist/Copete.app/Contents/MacOS/Copete --demo   # sample data, without touching your clipboard
# with --demo: --theme=night, --system=dark, --show=preview|editor|settings|private|menu|click|keys|settings-escape, --select=N, --queries=a,b, --no-focus
# --demo --self-test checks the global shortcut, the menu of the icon and the lock (only in debug builds)
# COPETE_LANG=en or es forces the language, also in the tests
```

The script signs with your "Apple Development" certificate if there is one (or the one in `COPETE_SIGN_IDENTITY`), so
that macOS remembers the permissions between builds.

- `Sources/CopeteCore`: history (SQLite), capture, privacy rules and encryption.
- `Sources/CopeteCLI` and `Sources/copete-cli`: the `copete` command.
- `Sources/Copete`: menu bar, panel, settings, shortcut and pasting.

When you change this page, change [README.es.md](README.es.md) too.

## License

Copyright (C) 2026 andreub

[AGPL-3.0-or-later](LICENSE).
