# And Then

A native macOS writing app (SwiftPM, SwiftUI + AppKit, macOS 14+, Command Line Tools only: no Xcode project). Named for what a good listener says: "and then?"

## The promise
1. The writer writes. The app never types into the draft, never autocompletes, never offers the next sentence unasked. There is no API, for the UI's own AI or for agents, that edits the draft. Everything AI-made arrives as a card that goes away, or a margin note/proposal the writer applies.
2. Captions on panels and reels are the writer's own words, verbatim. Panels draw only what is already on the page. Every strip and reel ends on an empty panel: "And then?"
3. Nothing is ever lost: plain text files, saved within 300 ms, snapshots, sync with conflict copies.

## Modules (each owned by one builder; do not edit others' files or Package.swift / ATCore Models+Contracts)
- **ATCore**: `Models.swift`, `Contracts.swift` (fixed). Plus `Beats.swift` and `Mood.swift` (Store builder).
  - `enum Beats { static func split(_ text: String, kind: WorkKind) -> (chapters: [Chapter], beats: [Beat]); static func match(beats: [Beat], panels: [Panel]) -> [Int: Panel]; static func isStale(_ panel: Panel, for beat: Beat) -> Bool }`
  - Chapters: markdown `#`/`##` headings; screenplay: `#` sections if present, else whole text. Beats: break at headings, scene breaks (`***`, `---`, `* * *`), Fountain scene headings; otherwise group paragraphs until about 120 words. Headings alone are not beats. Ranges are UTF-16. Matching: identical text first, then greedy best word-overlap above 0.35, each panel used once. Stale when overlap < 0.6. If several panels match a beat equally prefer the newest.
  - `struct MoodColors { init(mood: String?, dark: Bool); ground, ink, faint, accent: (r,g,b) Doubles 0...1 }`: the window takes its light from the latest panel. nil mood = neutral cool white / near-black. Fixed lightness per role so ink on ground is always >= 7:1, faint >= 4.5:1, accent >= 4.5:1.
- **ATStore**: `DiskStore`, `CrashGuard`, `SyncEngine`, `FolderRemote`, `DriveRemote`, `Keychain`.
- **ATStudio**: `Studio` (lenses, drawing), `CommandRunner` (claude/codex/custom), `PanelArt` (SVG -> CGImage layers, style finish), `ReelRenderer` (MP4).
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
| `propose_edit` | quote, replacement, why | `{note_id}`: waits in the margin, the writer decides |
| `list_notes` | status? | `{notes:[...]}` |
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

## Look
The question the window answers is "what did I just say, and what is next". No sidebar, no card grid, no toolbar of icons.
- **Writing window**: text column (Charter 19 for story/article/script, Courier New 16 for screenplay), and to its right the strip: 3:4 comic panels standing beside the beat they draw, scrolling with it. Bottom edge: the lenses written out as quiet words with their number keys. They fade while typing.
- **Light**: ground, ink and accent come from `MoodColors` of the panel for the current beat, animated over ~2 s. A new draft is plain; the page takes on the story's light as it is written. This is the one bold move; keep all else calm.
- **The drawer** (home): unfinished work listed by its *last written line*, set very large, each trailing into a blinking caret, with its latest panels at the right edge in a short overlap, and "Mara and the kettle, 412 words, left in March". Clicking puts the caret right after that line. An unfinished piece can be played as a reel from here.
- **Lens card**: appears just under the passage, inverted (ink ground, ground-coloured text), never takes keyboard focus. Esc closes. Goes away on its own ~25 s after arriving unless hovered, or once ~40 characters are typed after it arrives. Cmd-0 brings the last one back. Keep puts it in the margin; Insert (explicit only) puts text on a new line after the passage.
- Respect Reduce Motion, both appearances, VoiceOver labels. UI text is sentence case, plain words, 12 pt or larger.
- Turn off on the text view: inline predictions, text completion, Writing Tools.
