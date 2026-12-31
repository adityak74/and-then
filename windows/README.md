# And Then for Windows

A native Windows 11 app, in the same repository as the Mac one. It is newer than the Mac one, and has had little use on real PCs. A script builds, tests and uses it on a build machine whenever its code changes.

## How it is made

```
windows/App      C#, WinUI 3 (Windows App SDK): the window and everything one sees. No web view.
windows/Core     Swift: the door between the app and the shared modules, built as AndThenCore.dll
windows/CWin     C: the parts of Windows the Swift code needs (Credential Manager, processes, sockets, ICU, SQLite)
Sources/AT*      Swift, shared with the Mac: files, history, sync, assistants, story, agents
```

The app calls the core through six C functions (`windows/Core/Core.swift`). A call is a name and a JSON object; an answer is `{"ok": …}` or `{"error": "a plain sentence"}`. Slow calls answer later and can be stopped. The core also sends events, such as a changed story or a question from an agent. The thread that loads the DLL becomes Swift's main thread, so the app gives it one of its own.

All that reads, writes or syncs files is the shared Swift code, so a piece opens on either system. `SameBytesTests` holds both to the same bytes.

Where the Mac code used something only a Mac has, there is a small `#if os(Windows)` next to it. The Mac app is built from the same sources and behaves as before.

## Build it

On Windows 11 with [Swift](https://www.swift.org/install/windows/) 6.4 the [.NET 10 SDK](https://dotnet.microsoft.com/download) and [Rust](https://rustup.rs):

```powershell
./windows/scripts/build.ps1 -Core -Voice -App      # then start dist/AndThen/AndThen.exe
./windows/scripts/build.ps1 -Installer      # also needs Inno Setup 6
./windows/scripts/build.ps1 -Test
./windows/scripts/drive.ps1                 # uses the app by itself and takes pictures; leave the mouse alone
```

Without a PC, open a pull request: `.github/workflows/windows.yml` does all of it and keeps the installer and the pictures as artifacts. On a Mac, `ANDTHEN_WINDOWS_CORE=1 swift build --target ATWindows` checks `windows/Core`.

"Connect Google Drive" needs a key from Google. A build has one when `ANDTHEN_GOOGLE_CLIENT` and `ANDTHEN_GOOGLE_SECRET` are set; otherwise Settings asks for one's own.

## How it is checked

At every change to this code the workflow

- runs the shared Swift tests on Windows,
- uses the built app through UI Automation and the keyboard (`drive.ps1`) and keeps pictures,
- types some 4,000 letters, fast and at a person's pace, and compares every one with what is on disk (`typing.ps1`),
- installs the app, updates it from a stand-in for GitHub while an agent is connected, and removes it (`try-installer.ps1`).

The assistants, Google and GitHub are stand-ins there. The real ones have not been tried on Windows.

`ANDTHEN_TIMES=<file>` makes the app write down how long opening and styling take.

## Releasing

Push a tag such as `v1.2.3`. `build.yml` builds both apps with that version and publishes them together. Running it by hand does the same without publishing. Installed copies offer a version as soon as both the installer and its `.sha256` are in the GitHub release under those names.

## Where things are

| | |
|---|---|
| The app | `%LOCALAPPDATA%\Programs\And Then`, for one person, without an administrator |
| Your writing | `%LOCALAPPDATA%\And Then\Library`, plain text, never touched by installing or removing the app |
| Settings | `prefs.json` beside the library |
| Google sign-in | Windows Credential Manager |
| Problems | `errors.log` beside the library. It never holds your words |
| Hooks | `hooks\<event>.exe`, `.cmd` or `.bat` beside the library |

`ANDTHEN_HOME` sets another folder for all of this, for tests.

## What differs from the Mac

- Left out: reels, the paper grain and dither on drawings, the typewriter's roller and sounds, the ruler, the page turn, and the labels of the agent view.
- The strip is a list that follows the passage you are in. On the Mac it is laid out beside the text.
- A voice note is recorded through the wave functions (`Recorder.cs`) at 48 kHz, because Windows can only write that or 44.1 kHz as AAC. The words come from the same `andthen-hear` as on the Mac. `ANDTHEN_FAKE_MICROPHONE` names a sound file to hear instead of the microphone, for tests.
- Never call `GetRange` for each use. `Draft.cs` keeps a few text ranges and moves them (`Grip`, `Peek`, `Caret`): .NET lets go of used ones on another thread, and the text box can crash over it.
- Quotation marks stay as typed. The Mac makes them curly when its system setting says so.
- Spelling is Windows' own checker, asked directly (`Speller.cs`). A word it does not know gets a red line and nothing is changed: the text box's own checking also rewrites words, such as British spellings on an American PC. Right-click a word for other spellings. Screen readers are not told about the red lines yet.
- There is no system dictionary to ask, so Look Up Word has only And Then's own.
- New versions: the app looks on GitHub for a release that has `And-Then-<version>-windows-x64-setup.exe` and its `.sha256`; a release for the Mac alone is passed over. "Update and Reopen" gets the installer, checks it and lets it take over (`Updates.cs`). A copy that was not put there by the installer opens the website instead, and looks only when asked.
- Undo has the app's own history, because the text box would also undo colours.
- The installer is not signed, so Windows SmartScreen warns about it. Signing needs a certificate.
- Only x64 is built. It runs on ARM PCs through Windows' own emulation; that has not been tried.

## Tests that stay on the Mac

- `ArtTests`, `ReelTests` and the picture test of `BridgeTests`: they check Core Graphics and AVFoundation code that Windows does not have.
- `UpdaterTests`: disk images, code signatures and swapping one `.app` for another.
- `RenderTests`: SwiftUI pictures of the Story panel.
- `LiveTests` (two files): use real assistants, and AppKit or SwiftUI to look at the result.
- `answersAfterHalfClose`: Windows cannot tell a client that has only finished sending from one that has left.
- `AndThenTests`: the Mac app itself.
