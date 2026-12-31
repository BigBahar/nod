# Nod

AI agents on your Mac can run a command as administrator, after you approve it with Face ID on your iPhone or your password on the Mac. The agent never gets the password.

<p><img src="docs/pictures/request.png" width="520" alt="Nod's window on the Mac: Claude wants to run an installer as administrator. It shows the command, the reason, the folder, a warning, a password field, Approve and Refuse."> <img src="docs/pictures/iphone.png" width="200" alt="The same request on the iPhone, with the buttons Approve and Refuse."></p>

```sh
nod run --why "Install the audio driver you asked for" -- installer -pkg driver.pkg -target /
```

1. The agent runs this instead of `sudo`.
2. Your iPhone and a window on the Mac show the exact command, the agent's reason and the folder. The first answer counts.
3. Nod runs that one command itself. The agent gets the output and the exit code.

Every command is asked about. Nothing is remembered between two commands, and an open request ends after five minutes. There is no server and no account: the iPhone talks to your Mac over your own Wi-Fi or [Tailscale](https://tailscale.com).

It works with Claude Code, Codex, Antigravity and anything else that can run a command. The iPhone is optional.

## Install

You need macOS 15 or later and Xcode.

```sh
git clone https://github.com/BigBahar/nod.git && cd nod && ./build.sh install
~/Applications/Nod.app/Contents/MacOS/Nod connect claude codex   # also puts `nod` into ~/.local/bin
~/.local/bin/nod test
```

To type only `nod`, `~/.local/bin` has to be in your PATH. `connect` adds a short text to the agent's own instruction file (`~/.claude/CLAUDE.md`, `~/.codex/AGENTS.md`, `~/.gemini/GEMINI.md`). It changes none of the agent's permissions. `nod connect --file PATH` does the same for any other instruction file, and `nod disconnect` takes the text out.

### The iPhone app

The iPhone app is not in the App Store. You sign it with your own Apple account:

1. Open `phone/Nod.xcodeproj` in Xcode and choose your team under Signing & Capabilities. If Xcode refuses the bundle identifier, use one of your own, and tell the Mac if you use an opener: `nod settings phone-app YOUR.IDENTIFIER`.
2. Run it on your iPhone (iOS 26 or later).
3. On the Mac: `nod pair`. In the app: Add, then scan the code, and type your Mac password once.

With a free Apple account, an app has to be installed again every 7 days.

iOS does not let an app wait for a request in the background. So open Nod yourself when the Mac says that it is waiting, or give Nod a tool that brings the app to the front ([docs/OPENER.md](docs/OPENER.md)). With such a tool the iPhone also vibrates while it is locked, and the app from before comes back after your answer.

## Commands

| Command | What it does |
| --- | --- |
| `nod run [--why TEXT] [--agent NAME] -- COMMAND …` | Ask, then run it. Output and exit code are the command's own |
| `nod test` | Ask for a harmless command |
| `nod pair`, `nod unpair` | Connect or forget the iPhone |
| `nod connect AGENT…`, `nod disconnect AGENT…` | Teach `claude`, `codex`, `antigravity`, `all` or `--file PATH`, or undo it |
| `nod instructions` | Print the text that agents get |
| `nod history [--clear]` | The last 200 requests |
| `nod settings [NAME VALUE]` | `port`, `opener`, `phone-app` |
| `nod update [--check]` | Install the newest release, or only look for it |
| `nod status` | Version, iPhone, agents, update |

Every command takes `--json` and has `--help`. Exit codes of Nod itself: 64 wrong use, 69 not possible now, 75 nobody answered, 77 refused. No command can approve a request.

Nod's window (open the app) has the same: pairing, agents, the last requests and updates.

## What it protects, and what it does not

- **The agent never sees the password.** On the iPhone it is in the Keychain behind Face ID and does not leave the phone in a backup. It travels sealed for one single request. On the Mac it is in the memory of Nod while `sudo` checks it, and is not stored.
- **You approve one exact command.** What is shown and what runs are the same text. Hidden characters are shown as numbers, and Nod warns when other programs can still change a file that the command uses.
- **An approved command has full control of the Mac.** Nod does not judge it. If you do not understand a command, refuse it.
- **A look can be enough.** With "Face ID starts by itself" on, looking at the iPhone approves. Turn it off to tap Approve first.
- **A program that runs under your account can imitate a window** and ask for your password. Nod cannot prevent that, and neither can `sudo` in a terminal. The iPhone cannot be imitated that way, so it is the safer place to answer.
- **The name of the agent is a hint.** Nod reads it from the running programs, and a program can bear any name.
- **The history is for you, not for evidence.** A program under your account can clear it, unpair the iPhone or change the settings. None of that approves anything.
- **The agent can ignore Nod.** The text in the instruction file is a request, not a lock.

[SECURITY.md](SECURITY.md) says how to report a problem. [docs/PROTOCOL.md](docs/PROTOCOL.md) describes what goes over the network, for another computer or program that wants to use the iPhone app.

## Updates

Nod looks for a new release when you open it or an agent uses it, at most once a day, and shows it; `nod update` or the button installs it. A release that is not signed with the key in `mac/Info.plist` is not installed. After an update, macOS may ask once whether Nod may use the key of your iPhone: choose Always Allow.

The iPhone app can update itself too, if you publish your signed builds at an HTTPS address of your own: see `phone/release.sh`.

## Work on it

```sh
./build.sh test              # no iPhone, no real password, nothing outside a temporary folder
./build.sh look build/look   # draw the windows, light and dark
```

`shared/` is the protocol and the look, `mac/` the Mac app and the command, `phone/` the iPhone app, `test/` the tests. There are no dependencies.

MIT license.
