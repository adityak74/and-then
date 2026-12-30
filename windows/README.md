# And Then for Windows

A native Windows 11 app, in the same repository as the Mac one. It is new: it is built, tested and used by a script on a build machine at every push, but **nobody has yet written with it on a PC of their own**.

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

On Windows 11 with [Swift](https://www.swift.org/install/windows/) 6.4 and the [.NET 10 SDK](https://dotnet.microsoft.com/download):

```powershell
./windows/scripts/build.ps1 -Core -App      # then start dist/AndThen/AndThen.exe
./windows/scripts/build.ps1 -Installer      # also needs Inno Setup 6
./windows/scripts/build.ps1 -Test
./windows/scripts/drive.ps1                 # uses the app by itself and takes pictures; leave the mouse alone
```

Without a PC, push to the `windows` branch: `.github/workflows/windows.yml` does all of it and keeps the installer and the pictures as artifacts. On a Mac, `ANDTHEN_WINDOWS_CORE=1 swift build --target ATWindows` checks `windows/Core`.

"Connect Google Drive" needs a key from Google. A build has one when `ANDTHEN_GOOGLE_CLIENT` and `ANDTHEN_GOOGLE_SECRET` are set; otherwise Settings asks for one's own.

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
- Quotation marks stay as typed. The Mac makes them curly when its system setting says so.
- The dictionary, spelling and input methods are Windows' own or And Then's; there is no system dictionary to ask.
- Undo has the app's own history, because the text box would also undo colours.
- The installer is not signed, so Windows SmartScreen warns about it. Signing needs a certificate.
- Only x64 is built. It runs on ARM PCs through Windows' own emulation; that has not been tried.

## Tests that stay on the Mac

- `ArtTests`, `ReelTests` and the picture test of `BridgeTests`: they check Core Graphics and AVFoundation code that Windows does not have.
- `RenderTests`: SwiftUI pictures of the Story panel.
- `LiveTests` (two files): use real assistants, and AppKit or SwiftUI to look at the result.
- `answersAfterHalfClose`: Windows cannot tell a client that has only finished sending from one that has left.
- `AndThenTests`: the Mac app itself.
