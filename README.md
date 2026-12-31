<p align="center">
  <img src="docs/images/logo.png" width="128" height="128" alt="And Then icon: a moonlit comic panel beside a blank one holding a text cursor">
</p>
<h1 align="center">And Then</h1>
<p align="center"><b>A writing app that listens, for Mac and Windows.</b><br>It never finishes your sentence. It asks what happens next, and draws what you wrote.</p>
<p align="center">
  <a href="https://github.com/adityak74/and-then/releases/latest/download/And-Then.dmg"><b>Download for macOS</b></a>
  &nbsp;·&nbsp; <a href="https://github.com/adityak74/and-then/releases/latest/download/And-Then-windows-x64-setup.exe"><b>Download for Windows</b></a>
  &nbsp;·&nbsp; <a href="https://adityakarnam.com/and-then/">See it in action</a>
  &nbsp;·&nbsp; <a href="#using-it">Using it</a>
  &nbsp;·&nbsp; <a href="docs/AGENTS-GUIDE.md">For agents</a>
  &nbsp;·&nbsp; <a href="#build-it-yourself">Build it</a>
</p>
<p align="center">
  <a href="https://github.com/adityak74/and-then/actions/workflows/build.yml"><img src="https://github.com/adityak74/and-then/actions/workflows/build.yml/badge.svg" alt="Build status"></a>
  <a href="https://github.com/adityak74/and-then/releases/latest"><img src="https://img.shields.io/github/v/release/adityak74/and-then?label=release" alt="Latest release"></a>
  <img src="https://img.shields.io/badge/macOS-14%2B-black" alt="macOS 14 or later">
  <img src="https://img.shields.io/badge/Windows-11-0067C0" alt="Windows 11">
</p>

![And Then in use: a line is typed, a card shows the scene through the mother's eyes, the scene is drawn as a comic panel, a fact check finds a wrong date, Claude Code suggests the correction and it is accepted, the page changes through five looks, and the drawer lists the unfinished pieces](docs/images/demo.gif)

<p align="center"><sub>Recorded in the app. The answers and drawings are real ones from Claude, replayed without the wait: a card usually takes seconds, a fact check or a panel up to a few minutes.</sub></p>

> **New in 0.1.6: [voice notes](#voice-notes).** Say an idea out loud and it sticks beside the line you were on, written down on your own computer and tagged by your assistant. On Mac and Windows.

Most writing tools with AI race you to the end of the paragraph. And Then does the opposite. You write; it reads along. Ask for another point of view, a fact check or a question, and the answer comes on a card that goes away again. Nothing is ever typed into your draft for you.

Beside the text, your story appears as a comic strip, a panel for each passage, captioned with your own words. The last panel is always empty.

## What it does

The pictures and shortcuts here are from the Mac. On Windows most shortcuts use Ctrl instead of ⌘, and the menus list them all.

**Lenses.** Press a key for a second pair of eyes on the passage you are in.

| Key | |
|---|---|
| ⌘1 | The same moment through someone else's eyes |
| ⌘2 | Three directions it could go, a sentence each |
| ⌘3 | Fact check, with sources |
| ⌘4 | One question that opens the scene up |
| ⌘5 | Where a first reader leaned in, and where they drifted |
| ⌘K | Ask anything |
| ⌘D | Look up a word, offline |

![The writing window: a story on the left, a card showing the same moment through the mother's eyes, and a comic panel of the scene on the right](docs/images/lens.png)

**The strip.** Panels are drawn from what is on the page, never from what might come next, in six styles. A chapter with panels can play as a short vertical film, on the Mac only for now.

![The six drawing styles](docs/samples/styles.jpg)

**The story.** Beside the strip, And Then keeps track of the people, places, events and open questions in what you have written. What the text says, what it only suggests and what is merely possible are kept apart, and two passages that disagree are pointed out. You confirm, correct or dismiss any of it. It reads as you write, using your own model; turn it off under Settings › Writing.

<a id="voice-notes"></a>**Voice notes.** Press ⇧⌘R (Ctrl+Shift+R on Windows), say the idea, and press it again. It sticks beside the line you were on: play it, read it, and find it later by its tags. Your computer writes the words down by itself, in English, Spanish, Italian or Portuguese.

**Five pages.** The app stays quiet and modern; the page can be the one you first wrote on. Choose Word Processor, Exercise Book, Typewriter, Blue Screen or One Bit, and change your mind whenever you like.

![Four of the pages: Exercise Book, Typewriter, Blue Screen and One Bit](docs/images/pages.png)

**The drawer.** Unfinished pieces are listed by the last line you wrote, with the cursor waiting after it. Mark one as finished and its last empty panel closes around "The end."

![The drawer, listing unfinished pieces by their last line](docs/images/drawer.png)

**Safe by habit.** Drafts are plain Markdown and Fountain files, saved a moment after you type, with snapshots you can go back to. Force-quit it mid-sentence and the sentence is still there. Click **Connect Google Drive** in Settings, or sync through any other cloud folder; if two devices disagree, you keep both versions.

**Every script.** Arabic and Hebrew run right to left. Hindi, Thai, Chinese, Japanese and Korean are set in fonts that suit them, and the answers come back in the language you are writing in.

**Its own typeface.** *And Then* was drawn for this app: every letter comes in at the top left and leaves at the bottom right, like a line being carried on.

![The And Then typeface](docs/samples/type-specimen.png)

## Install

### On a Mac

In Terminal:

```sh
curl -fsSL https://adityakarnam.com/and-then/install.sh | sh
```

This downloads the latest release, checks it against its checksum, puts the app in Applications and opens it. The app is not notarized by Apple yet, and installed this way macOS does not stop to ask about that. You can [read the script](https://adityakarnam.com/and-then/install.sh) first. From 0.1.2 on, the app tells you when there is a new version and updates itself with one click; to update an older copy, quit it and run the same line again.

Or by hand:

1. [Download And-Then.dmg](https://github.com/adityak74/and-then/releases/latest/download/And-Then.dmg) and drag **And Then** to Applications. It runs on Apple silicon and Intel Macs with macOS 14 or later.
2. macOS will refuse to open it the first time, because it is not notarized. Try to open it once, then go to **System Settings › Privacy & Security**, scroll down and click **Open Anyway**. You only do this once.

### On Windows

It needs Windows 11, 64-bit.

1. [Download the installer](https://github.com/adityak74/and-then/releases/latest/download/And-Then-windows-x64-setup.exe) and open it. If the browser warns that the file is uncommon, choose **Keep**.
2. Windows may say it protected your PC, because the app is not signed yet. Click **More info**, then **Run anyway**. If there is no such button, Smart App Control is blocking it; please leave that on and wait for a signed version.
3. Follow the installer. It needs no administrator, and later versions install with one click from inside the app.

### On both

The lenses and drawings use a model you already have. Install [Claude Code](https://code.claude.com/docs/en/setup) and sign in with your own Claude account, or choose Codex, a model on your computer or any command of your own in Settings. Writing, snapshots and the dictionary work without any of this.

## Using it

The first run is one question, "Where did you first write?", and then a blank page. Write about something that happened today, and stop when you like. At around forty words your first panel appears; it takes about a minute.

**What leaves your computer.** Your drafts stay on your computer unless you turn on sync. When you use a lens, or a panel is drawn, the passage and some of the text around it go to the model you chose, under your own account. The words of a voice note go there too, to be tagged; the recording never does. With a model on your computer they go nowhere, unless you let Claude or Codex draw. Panels are drawn as you write while the strip is showing, and the story is read as you write; you can turn off any of these in Settings. The app runs your own signed-in command line tool and never sees your password or tokens. It has no accounts and no analytics. When it opens, and about once an hour while it is open, it asks GitHub whether there is a newer version, which you can turn off in **Settings › Writing**.

## Using a model on your computer (experimental)

This part is new and has had little use with real models, so expect rough edges. Install [Ollama](https://ollama.com) and get a model, then choose **On This Mac** (**On This PC** on Windows) in **Settings › Assistant** and pick it. Any chat model works. [Qwen3-8B-Drama-Thinking](https://huggingface.co/FutureMa/Qwen3-8B-Drama-Thinking) is trained on dramatic scenes, and needs about 9 GB of disk space:

```sh
ollama pull hf.co/Sorawiz/Qwen3-8B-Drama-Thinking-Q8_0-GGUF
```

A model on your computer cannot search the web, so a fact check there never calls anything right or wrong. Drawing is off until you choose who draws.

## Working with agents

Any MCP client can read along, leave notes in the margin, propose edits, supply artwork and answer questions you ask from inside the app. It needs no screen control. No agent can write into the draft: a proposal waits in the margin until you accept it.

```sh
claude mcp add --scope user and-then -- "/Applications/And Then.app/Contents/MacOS/andthen-mcp"
```

That line is for the Mac. On Windows, copy yours from Settings.

There is also a command line tool, and hooks that run your scripts when something happens. See the [guide for agents](docs/AGENTS-GUIDE.md).

## Where it stands

This is an early version. It is good enough to write in, and these parts are not finished:

- **Living Story** is new. It sometimes states as fact something the text only suggests; dismiss it and it stays dismissed.
- **Windows** is newer than the Mac version. It has no films, typewriter sounds, ruler or page turn yet.
- **Models on your computer** are experimental. Tell us which ones work for you, and which do not.
- **Google Drive** names each piece's folder with a code, not its title. A copy of the app you build yourself asks for your own OAuth client ID, unless you set `ANDTHEN_GOOGLE_CLIENT` and `ANDTHEN_GOOGLE_SECRET` when you run `scripts/bundle.sh`. A synced folder works without any of it.
- Drawings sometimes get a face or a hand wrong. Draw the panel again.

## Build it yourself

This is for the Mac app. The Windows app is in the `windows` folder, with [its own steps](windows/README.md).

You need the Xcode Command Line Tools with a macOS 26 SDK, and [Rust](https://rustup.rs) for the part that writes down voice notes. The first build fetches its speech models, about 34 MB.

```sh
git clone https://github.com/adityak74/and-then.git
cd and-then
scripts/test.sh      # run the tests
scripts/bundle.sh    # dist/And Then.app
scripts/dmg.sh       # dist/And-Then.dmg
```

| Folder | |
|---|---|
| `Sources/AndThen` | The app: SwiftUI and AppKit |
| `Sources/ATCore` | Shared types, splitting text into passages, the dictionary |
| `Sources/ATStore` | Files, snapshots, sync |
| `Sources/ATStudio` | Lenses, panels, films |
| `Sources/ATBridge`, `Sources/andthen-mcp` | The agent socket, MCP server and command line tool |
| `voice` | The program that turns voice notes into words |
| `windows` | The Windows app: C# and WinUI 3 over the same Swift core |
| `fonts` | The typeface, built from source |

The thinking behind it is in [docs/DESIGN.md](docs/DESIGN.md). To release a version, push a tag such as `v0.1.0`; GitHub builds and tests both apps and publishes them together, or neither if one fails.

## Credits

[Klee One](https://github.com/fontworks-fonts/Klee) and Nanum Pen Script, under the SIL Open Font License. The dictionary is built from [Open English WordNet](https://en-word.net) (CC BY 4.0), derived from Princeton WordNet. Voice notes are written down by [TinyASR](https://huggingface.co/TelegramMessenger/TinyASR) (Apache License 2.0), with [Silero VAD](https://github.com/snakers4/silero-vad) (MIT). Their licences ship inside the app.

## Licence

The code is under the [MIT licence](LICENSE). The And Then typeface and the app icon are not: they are copyright Aditya Karnam, all rights reserved. See [NOTICE.md](NOTICE.md).

And Then is an independent project. It is not made or endorsed by Anthropic, OpenAI, Apple or Microsoft.
