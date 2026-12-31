# And Then

A native macOS writing app (SwiftPM, SwiftUI + AppKit, macOS 14+, Command Line Tools only: no Xcode project). Named for what a good listener says: "and then?"

## The promise
1. The writer writes. The app never types into the draft, never autocompletes, never offers the next sentence unasked. There is no API, for the UI's own AI or for agents, that edits the draft. Everything AI-made arrives as a card that goes away, or a margin note/proposal the writer applies.
2. Captions on panels and reels are the writer's own words, verbatim. Panels draw only what is already on the page. Every strip and reel ends on an empty panel: "And then?" When a piece is marked as finished, a line closes that panel around "The end." with the dates it was begun and finished, the lens bar and margin marks go, and an untitled piece is asked once for a name. "Keep Writing" undoes it.
3. Nothing is ever lost: plain text files, saved within 300 ms, snapshots, sync with conflict copies.

## Modules (each owned by one builder; do not edit others' files or Package.swift / ATCore Models+Contracts)
- **ATCore**: `Models.swift`, `Contracts.swift` (fixed). Plus `Beats.swift` and `Mood.swift` (Store builder).
  - `enum Beats { static func split(_ text: String, kind: WorkKind) -> (chapters: [Chapter], beats: [Beat]); static func match(beats: [Beat], panels: [Panel]) -> [Int: Panel]; static func isStale(_ panel: Panel, for beat: Beat) -> Bool }`
  - Chapters: markdown `#`/`##` headings; screenplay: `#` sections if present, else whole text. Beats: break at headings, scene breaks (`***`, `---`, `* * *`), Fountain scene headings; otherwise group paragraphs until about 120 words. Headings alone are not beats. Ranges are UTF-16. Matching: identical text first, then greedy best word-overlap above 0.35, each panel used once. Stale when overlap < 0.6. If several panels match a beat equally prefer the newest.
  - `struct MoodColors { init(mood: String?, dark: Bool); ground, ink, faint, accent: (r,g,b) Doubles 0...1 }`: the window takes its light from the latest panel. nil mood = neutral cool white / near-black. Fixed lightness per role so ink on ground is always >= 7:1, faint >= 4.5:1, accent >= 4.5:1.
- **ATStore**: `DiskStore`, `CrashGuard`, `SyncEngine`, `FolderRemote`, `DriveRemote`, `Keychain`, `Updater` (checks GitHub, swaps the app after it quits), `Handover` (carries the sign-in across an update).
- **ATStudio**: `Studio` (lenses, drawing), `CommandRunner` (claude/codex/custom), `LocalModels` (Ollama on this Mac), `PanelArt` (SVG -> CGImage layers, style finish), `ReelRenderer` (MP4).
- **ATBridge**: `BridgeServer`, `BridgeClient`, `MCPServer`, `HookRunner`. `andthen-mcp` is the stdio MCP server and also a small CLI.
- **AndThen**: the app.

## Interfaces between modules beyond Contracts.swift
```swift
// ATStore
final class CrashGuard { init(root: URL = ATPaths.root); func begin() -> Bool /* true if last run ended badly */; func end() }
protocol RemoteStore: Sendable { func list() async throws -> [String: String] /* relative path -> content version */; func read(_ path: String) async throws -> Data; func write(_ path: String, _ data: Data) async throws; var name: String { get } }
struct SyncReport: Sendable { var pushed: Int; var pulled: [String] /* project ids */; var conflicts: [String] /* paths of conflict copies */ }
final class SyncEngine: @unchecked Sendable { init(library: URL, remote: RemoteStore, stateFile: URL); func sync() async throws -> SyncReport }
struct FolderRemote: RemoteStore { init(folder: URL); static func suggestions() -> [(label: String, url: URL)] /* Google Drive, iCloud Drive, Dropbox folders that exist */ }
final class DriveRemote: RemoteStore { init(auth: DriveAuth) }
final class DriveAuth: @unchecked Sendable { init(clientID: String, clientSecret: String, openURL: @escaping @Sendable (URL) -> Void); var isSignedIn: Bool { get }; func signIn() async throws; func signOut() }
// ATStudio
enum PanelArt { static func layers(_ panel: Panel, folder: URL, width: Int) throws -> [CGImage] /* back, mid, front or one flat image; transparent where empty; height = width*4/3 */; static func flat(_ panel: Panel, folder: URL, width: Int) throws -> CGImage; static func validate(fragment: String) throws }
enum ReelRenderer { static func render(title: String, chapter: String, panels: [Panel], folder: URL, to: URL, progress: @escaping @Sendable (Double) -> Void) async throws }
// ATBridge
final class MCPServer { init(client: BridgeClient, agentFallback: String); func run() async /* stdio */ }
final class HookRunner: @unchecked Sendable { init(folder: URL = ATPaths.hooks); func fire(_ event: AgentEvent) }
```

## Agent methods (AgentHost.handle) and MCP tools, same names
All results are JSON objects. Errors are plain sentences that say what to do next.
| method | params | result |
|---|---|---|
| `get_state` | | `{open: {id,title,kind,words,chapters:[{index,title}],beats:[{index,chapter,panel_id?,stale,excerpt}]}?, selection, caret_paragraph, card?, controls:[{id,label,shortcut}]}` |
| `list_projects` | | `{projects:[{id,title,kind,words,modified,last_line,panels,finished}]}` |
| `create_project` | title, kind, text? | `{id}`: starting text is allowed only at creation |
| `open_project` | id | `{id,title}` |
| `read_draft` | id?, chapter?, beat? | `{text}` |
| `leave_note` | quote, text | `{note_id}` |
| `reply_to_note` | note_id, text | `{note_id}`: answers the writer; shown as a card and kept under the note |
| `look_up_word` | word | `{word, sound, senses}` or `{found: false}` |
| `propose_edit` | quote, replacement, why | `{note_id}`: waits in the margin, the writer decides |
| `list_notes` | status? | `{notes:[...]}` |
| `list_voice_notes` | | `{voice_notes:[{id,text,tags,quote,seconds,created}]}` |
| `tag_voice_note` | voice_id, tags | `{tags}`: replaces the tags; the words and the recording stay |
| `point_at` | quote, label | `{}`: a coloured marker in the agent's colour for ~12 s |
| `use_lens` | lens, quote?, ask? | `{result}`: also shown to the writer as a card |
| `list_panels` | | `{panels:[{id,beat,style,quote,alt,mood,artist}]}` |
| `draw_panel` | beat, style? | `{panel_id}` |
| `set_panel_art` | beat, image_path or svg{back,mid,front}, alt, mood?, quote? | `{panel_id}`: for agents with their own image or video models |
| `make_reel` | chapter | `{path}` |
| `look_at_app` | | `{png_path}`: the app renders its own window |
| `set_agent_view` | on | `{}`: labels every control with its id, for agents that see the screen |
| `wait_for_event` | names?, timeout_seconds? | `{event?, payload?}` (served by the bridge itself) |

Socket protocol: one JSON object per line. Request `{"id":1,"agent":"Codex","method":"get_state","params":{}}`, reply `{"id":1,"result":{}}` or `{"id":1,"error":"sentence"}`.

Control ids (accessibilityIdentifier == id in `get_state.controls` == Agent-view label): `lens.pov lens.extend lens.factcheck lens.question lens.reader lens.ask`, `card.close card.keep card.insert`, `strip.toggle strip.draw strip.style strip.reel`, `drawer.open drawer.new drawer.row.<id>`, `editor.text editor.title`, `view.focus view.agent`, `history.open`, `sync.now`.

## Look: Apple designs the app, nostalgia lives in the page
The app should feel as if Apple's own design team made it: a first-party Mac app with one delightful idea carried all the way through. The frame is modern macOS and never changes. The *page* is a place people remember writing, chosen like a watch face. Where this and an older wording disagree, this wins.

### The frame (same for every page)
- Native window: real traffic lights, unified transparent titlebar, full-height content, system toolbar, menus, sheets, popovers, Settings scene, inspector-style strip that slides. Use the standard component whenever one exists.
- macOS 26: real Liquid Glass (`glassEffect`, `GlassEffectContainer`, glass button styles) behind `if #available(macOS 26, *)`, only on controls that float above content: the lens bar, the lens card, reel controls. Never on content, never glass on glass. macOS 14 and 15 fall back to system materials.
- System font (SF) with the standard text styles for all UI, SF Symbols where a symbol is clearer than a word, system accent, semantic colours, 8 pt rhythm, concentric corner radii, continuous corners. Follows light and dark appearance, Increase Contrast, Reduce Transparency, Reduce Motion, VoiceOver, full keyboard access.
- Deference: while typing, the toolbar and lens bar recede and only the page and the current panel remain. They return on pointer movement.
- Motion explains: springs, interruptible, matched geometry. The drawer's piece grows into its page; a drawn panel develops into its frame; the card comes from the passage it speaks about and returns to it; changing page turns the sheet over in place.
- Restraint: one idea per screen, generous margins, few words, sentence-free labels in Apple's title-style capitalisation for menus and buttons. No settings where a good default will do. No badges, banners or tips.
- The story's light (`MoodColors`) falls softly on the workspace around the page and the strip, like a lamp in the room. Text contrast on the page stays >= 7:1.

### The pages
First run is one quiet screen: "Where did you first write?" with large, live, swipeable page previews and one button. It is also in the View menu and Settings. Changing it keeps caret, scroll and undo.

| id | Page | What makes it |
|---|---|---|
| `office` (default) | Word Processor | A white sheet with a real shadow on a soft grey workspace, a precise ruler with tab stops along its top, page number and line, column at its foot |
| `exercisebook` | Exercise Book | Ruled lines the text sits exactly on, a red margin rule where notes live, stitched fold; pieces are covers with a handwritten-label field |
| `bluescreen` | Blue Screen | Deep blue page, pale monospaced text, bold white headings, block caret, one status line |
| `typewriter` | Typewriter | Sheet rising from a dark platen, typing line at a fixed height, faint per-letter variation in ink, optional key and bell sounds, off at first |
| `onebit` | One Bit | Black on white with pixel-exact dither and hairline frames; panels dithered until hovered |

A page supplies: surface, type, text metrics, caret, ruler or status line, margin, panel frame and finish, sound, and how a piece looks in the drawer. It does not supply window chrome, toolbars, buttons, cards, menus or dialogs. No fake bevelled buttons, fake title bars or drawn dialogs.

Rules
- Period detail is precise and quiet: materials suggested by proportion, edge and light, never by heavy texture. If a detail would look like a costume, remove it.
- Original drawing only. No Apple logo or Apple-owned artwork, and no other real product names, logos or icons.
- Old limits are never re-created as inconvenience.
- The writing column and strip are on every page, scroll-synchronised, and every control keeps its id, label and shortcut.
- The world writes in every script: Arabic and Hebrew run right to left, and Devanagari, Bengali, Tamil, Thai, Chinese, Japanese, Korean and Cyrillic look right on every page. Font cascades (a period face for Latin, a fitting system face for the rest); no letter effects that break joined scripts. Models answer in the language of the draft.
- Every page has a light and a dark appearance that still reads as itself (`bluescreen` may be the same in both).

### Kept
- The drawer (home): unfinished work is led by its *last written line*, large, with a blinking caret after it, then title, words, when it was left, and its latest panels. Clicking puts the caret right after that line. A piece can be played as a reel from here.
- The lens card: just under the passage, never takes keyboard focus. Esc closes. Goes away about 25 s after arriving unless hovered, or once ~40 characters are typed after it arrives. Cmd-0 recalls. Keep puts it in the margin; Insert (explicit only) puts text on a new line after the passage.
- UI text is plain words, 11 pt or larger (system styles).
- Turn off on the text view: inline predictions, text completion, Writing Tools.

## The living story
While the writer writes, the app comes to understand the piece: who is in it, where, what has happened, what is still unanswered. Nobody fills in forms. **The app never silently takes ownership of the author's imagination.**

- `ATCore/Story.swift` is the fixed model. Every statement has a `Standing`: *established* (the writer's words say so; code checks the quote is in the draft), *inferred*, *open*, *possible*. A model may propose a standing but code decides: no verified quote, no "established". Only the writer moves an entry out of inferred or possible. Dismissed things are remembered and never offered again. Names and lines the writer edited are theirs.
- It evolves: each settled beat is read once and yields changes (new element, new entry, answered question, changed relationship, clash), never a rewrite. If the words an entry rests on are edited out, it is marked "no longer on the page", not deleted.
- **ATStory** module: `StoryStore` (load/save `story.json`), `StoryReader` (model calls through ATStudio, incremental), `StoryMerge` (pure, deterministic), `StoryModel` (@MainActor ObservableObject), `StoryView` (SwiftUI). The app hosts it with `StoryModel(folder:project:settings:)`, `model.textChanged(_:chapters:beats:)`, `model.settle(beat:)`, `StoryView(model:, show: (String) -> Void)` where `show` scrolls the draft to a quote.
- Where it appears: the inspector on the right switches between **Strip** and **Story** (Cmd-Option-1 / Cmd-Option-2). When something new is noticed, a single quiet line appears at the foot of the page ("Unknown woman, new here"), and goes away by itself. It never covers text, never makes a sound, never takes focus.
- Articles: people, claims, sources and open questions in place of characters and plot.
- The mentor is part of this, never a separate chat: what is working (specific, with the quote), one question worth asking, clashes with both quotes, possibilities only when asked.
- Panels take the look of people from confirmed or established entries only.
- Agent tools: `get_story`, `suggest_for_story` {element?, kind?, name?, text, standing: inferred|open|possible, quote?}. Agents cannot establish, confirm or dismiss.

## The typeface
"And Then" is the app's own typeface: a text face for writing all day, with a faint memory of a broad pen. Built from source in `fonts/` by script, original outlines only. It is the default for writing on the Word Processor page and for large lines in the drawer, reels and first run; interface controls stay in the system font. Scripts it does not cover fall back as described above.

## The dictionary
Open English WordNet (128,000 words with synonyms and opposites) ships in `Resources/Words`; `WordBook.shared.look(word)` in ATCore reads it offline. "Look Up Word" (Cmd-D) shows it for the word at the caret in a card like the lens card. For other languages, `WordBook.system(word)` asks the Mac's own dictionaries. Rebuild with `scripts/words.py`. NOTICE.txt and the Princeton licence must ship with it, and About credits it.

## Working with agents, both ways
An agent never needs to see or control the screen: everything goes through MCP, the command line tool or hooks. In the other direction the writer can ask a connected agent from inside the app. Ask Anything (Cmd-K) has a quiet "to" choice: Claude, or any agent now connected (one that is calling in or waiting in `wait_for_event`). Asking an agent leaves a note by "you" with `to` set, and emits `writer.asked`. The agent answers with `reply_to_note`, which shows on the lens card in the agent's colour and stays under the note. If no answer has come after two minutes the note simply says "Waiting for Codex". Any note can be replied to in the same way.
