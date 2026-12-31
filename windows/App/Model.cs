using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Microsoft.UI.Dispatching;

namespace AndThen;

enum Screen { FirstRun, Drawer, Writing }
enum CardPhase { Loading, Result, Failed }
class Card {
  public readonly string Id = Guid.NewGuid().ToString(); public Lens Lens = Lens.All[0]; public string Ask = "", Passage = "", Problem = ""; public Span Range;
  public CardPhase Phase; public LensResult? Result; public int Pick, Typed; public bool Arrived; public string? By;
  public Card Again() => new() { Lens = Lens, Ask = Ask, Passage = Passage, Problem = Problem, Range = Range, Phase = Phase, Result = Result, Pick = Pick, Arrived = true, By = By };
}
class WordCard { public readonly string Id = Guid.NewGuid().ToString(); public string Text = "", Shown = ""; public Span Range; public JsonNode? Entry; public bool All; public int Typed; public bool Differs => !Shown.Equals(Text, StringComparison.CurrentCultureIgnoreCase); }
class Notice { public readonly string Id = Guid.NewGuid().ToString(); public string Text = ""; public string? Action; public Action? Run; public bool Lasting, Calm; }
/// What a part of the window shows. The model says which has changed and the window draws that one again.
enum Part { Screen, Drawer, Title, Card, Word, Foot, Bar, Notes, Notices, Side, Story, Strip, Page, Sync, Find, Presence, Voice, VoicePlaces, Played }

/// The whole app behind the window. Lives on the window's thread; anything slow happens in the core and comes back.
partial class Model {
  public readonly Prefs Prefs; public readonly string Root;
  public readonly Draft Draft = new();
  readonly DispatcherQueue ui = DispatcherQueue.GetForCurrentThread();
  public event Action<Part>? Changed;
  public void Tell(params Part[] all) { foreach (var p in all) Changed?.Invoke(p); }
  public Action? Attention;                      // brings the window forward
  public Func<byte[]?>? Picture;

  public Screen Screen; public Project? Project;
  public List<Chapter> Chapters = []; public List<Beat> Beats = []; public Dictionary<int, Panel> Matches = []; public HashSet<int> Stale = [];
  public int Words; public List<Panel> Panels = []; public List<Note> Notes = [];
  public List<Piece> Pieces = []; public bool Loaded; public int Trashed;
  public Card? Card, LastCard; public WordCard? Word; public string? Asking, OpenNote, Foot, Greeting, Needs, Presence, PresenceName; public bool Leaving; public string AskTo = "";
  public readonly List<Notice> Notices = [];
  public bool Typing, FocusMode, Syncing, Hovered, Dark, Strong; public string? SyncError;
  int edits, savedEdits, askedAt = -1; bool taughtNow; DateTime lastKey = DateTime.MinValue; string? lastDisk, stuck; Task saving = Task.CompletedTask; bool saveDue;
  CancellationTokenSource? lensStop;

  public Model() {
    var p = Core.Now("paths")!; Root = p.Text("root");
    Prefs = new(Root);
    Screen = Prefs.ChosenPaper && Prefs.Step != Beginning.Page ? Screen.Drawer : Screen.FirstRun;
    Draft.Edited += Edited; Draft.LookUp += () => LookUp();
    Core.Told += (name, o) => ui.TryEnqueue(() => { try { Told(name, o); } catch (Exception e) { Log.Write("Told " + name, e); } });
  }

  // MARK: Time. One named timer each; starting it again replaces the last.
  readonly Dictionary<string, DispatcherQueueTimer> timers = [];
  void After(string name, double seconds, Action run) {
    if (timers.TryGetValue(name, out var old)) old.Stop();
    var t = ui.CreateTimer(); t.Interval = TimeSpan.FromSeconds(seconds); t.IsRepeating = false; timers[name] = t;
    t.Tick += (_, _) => { if (timers.TryGetValue(name, out var now) && now == t) timers.Remove(name); try { run(); } catch (Exception e) { Log.Write("Timer " + name, e); } };
    t.Start();
  }
  void Stop(params string[] names) { foreach (var n in names) if (timers.Remove(n, out var t)) t.Stop(); }
  async void Try(Func<Task> f) { try { await f(); } catch (OperationCanceledException) { } catch (Exception e) { if (e is not CoreError) Log.Write("Try", e); Tell(e); } }
  void Tell(Exception e) => Speak(Say.Plain(e));

  // MARK: Opening and closing

  public void Start() {
    var crashed = (bool)Core.Now("began")!;
    try { Core.Now("listen"); } catch (Exception e) { Speak(Say.Plain(e)); }
    if (Screen != Screen.FirstRun && Prefs.OpenPiece is { } id && All().Any(p => p.Id == id)) Open(id, Prefs.Caret(id));
    Refresh();
    if (crashed && (Project ?? All().FirstOrDefault()) is { } last) Speak("And Then closed unexpectedly. Your draft is safe.", "Show History", true, () => ShowHistory?.Invoke(last));
    After("sync", 4, () => Sync(false)); WatchForUpdates();
  }
  public Action<Project>? ShowHistory;
  static List<Project> All() => Core.Now("projects").To<List<Project>>();
  /// False when the last words could not be saved anywhere.
  public bool Close() {
    PutVoicesDown(); Flush(); if (!Rescue()) return false;
    RememberPlace(); EndStory(); lensStop?.Cancel(); StopDrawing();
    try { Core.Now("hush"); Core.Now("ended"); } catch (Exception e) { Log.Write("Close", e); }
    return true;
  }
  void RememberPlace() { Prefs.OpenPiece = Screen == Screen.Writing ? Project?.Id : null; if (Project is { } p) Prefs.Caret(p.Id, Draft.Selection.At); }
  public void Settle() { Flush(); RememberPlace(); }

  public void Open(string id, int? caret = null) {
    if (Project?.Id == id && Screen == Screen.Writing) { FocusText(); return; }
    if (!Leave()) return; var t0 = DateTime.UtcNow;
    try {
      var p = All().FirstOrDefault(x => x.Id == id) ?? throw new CoreError("That piece is not in the library any more.");
      var t = (string)Core.Now("text", new { id })!;
      Panels = Core.Now("panels", new { id }).To<List<Panel>>(); Notes = Core.Now("notes", new { id }).To<List<Note>>();
      Project = p; lastDisk = t; Greeting = p.Finished ? null : NextLine(Notes); Beats = []; Chapters = []; Matches = []; Stale = []; Words = 0;
      var page = PaperOf(p); if (page != Prefs.Paper) Prefs.Paper = page;
      if (p.Paper == null && p.Created >= Prefs.PapersSince) { Change(id, q => q.Paper = page); p = Project; }
      Screen = Screen.Writing; Tell(Part.Screen); Draft.UpdateLayout();
      Log.Took("Read", t0); Dress(); Draft.Load(t, p.IsScreenplay, caret); Log.Took("Page", t0); ReadVoices(id);
      BeginStory(p); Log.Took("Story", t0); Study(); Marks(); Log.Took("Study", t0);
      Emit("project.opened", new() { ["id"] = id, ["title"] = p.Title });
      RememberPlace(); FocusText();
      Tell(Part.Title, Part.Bar, Part.Foot, Part.Side, Part.Notes, Part.Card, Part.Word, Part.Voice); Log.Took("Open", t0);
    } catch (Exception e) { Tell(e); }
  }
  public void FocusText() { if (Screen == Screen.Writing && Asking == null) Draft.Box.Focus(Microsoft.UI.Xaml.FocusState.Programmatic); }
  static string? NextLine(List<Note> notes) => notes.LastOrDefault(n => n.Author == "you" && n.Status == "open" && n.Text.StartsWith(NextMark))?.Text[NextMark.Length..];
  public const string NextMark = "And then: ";

  /// Puts the open piece away. Its words are on disk before anything else happens; if they cannot be, it stays open and this is false.
  bool Leave() {
    if (Project == null) return true;
    Stir(); FinishVoice(); Flush(); if (!Rescue()) return false;
    CloseVoices(); RememberPlace(); CloseCard(); lensStop?.Cancel(); Word = null; Leaving = false; Needs = null; Foot = null; Greeting = null; edits = savedEdits = 0; askedAt = -1; Asking = null; OpenNote = null; pointers.Clear();
    Stop("study", "quiet", "settled", "pause", "longPause", "foot", "eyes", "eyesEnd", "word", "shown", "save"); saveDue = false;
    StopDrawing(); EndStory(); Project = null;
    return true;
  }
  bool Rescue() {
    if (stuck is not { } words || Project is not { } p) return true;
    if (Say.Blank(words)) { stuck = null; return true; }
    try {
      var n = Core.Now("create", new { title = p.Title, kind = p.Kind, text = words }).To<Project>(); stuck = null; Notices.RemoveAll(x => x.Text.StartsWith("Your words are still here"));
      Speak($"“{n.Title}” could not be saved where it was, so your words are now in a new piece with the same name.", lasting: true); return true;
    } catch (Exception e) { Speak($"Your words are still here, but they could not be saved. {Say.Plain(e)}", lasting: true); return false; }
  }
  public void ShowDrawer() {
    if (Screen == Screen.FirstRun || !Leave()) return;
    if (FocusMode) SetFocus(false);
    Screen = Screen.Drawer; Prefs.OpenPiece = null; Tell(Part.Screen, Part.Title); Refresh();
  }
  /// An empty page nobody wrote on is used again instead of leaving a pile of them. `first` is what was typed to begin with.
  public void Begin(string kind, string first = "") {
    Flush();
    try {
      var id = Core.Now("blank", new { kind }).Text("id");
      if (id == "") id = Core.Now("create", new { title = Say.Untitled(kind), kind, text = first })!.Text("id");
      else if (id != Project?.Id) { var page = Prefs.Paper; Change(id, p => { p.Created = p.Modified = Say.Now; p.Finished = false; p.Ended = null; p.Paper = page; }); if (first != "") Core.Now("saveText", new { id, text = first }); }
      Open(id, first.Length);
    } catch (Exception e) { Tell(e); }
  }
  /// The end, or not yet. On the page the questions and the pencil marks go, and the empty frame closes.
  public void Finish(string id, bool on) {
    Change(id, p => { p.Finished = on; p.Ended = on ? Say.Now : null; });
    if (Project?.Id != id || Project.Finished != on || Screen != Screen.Writing) return;
    CloseCard(); CloseWord(); if (Asking != null) StopAsking(); Leaving = false; Greeting = null; Needs = null; Marks();
    if (on) { Draft.Select(new(Draft.Text.Length, 0)); Draft.Center(Draft.Text.Length); Said?.Invoke("The end."); }
    Tell(Part.Bar, Part.Foot, Part.Strip); FocusText();
  }
  public Action<string>? Said;
  public bool Untitled => Project is { } p && new[] { "story", "article", "script", "screenplay" }.Any(k => Say.Untitled(k) == p.Title);
  public void Rename(string title, string? id = null) { var t = Regex.Replace(title, @"\s*[\r\n]+\s*", " ").Trim(); if (t != "") Change(id ?? Project?.Id, p => p.Title = t); Tell(Part.Title); }
  /// Changes metadata only, starting from what is on disk so two changes never overwrite each other.
  public void Change(string? id, Action<Project> f) {
    if (id == null) return;
    try {
      if (All().FirstOrDefault(x => x.Id == id) is not { } p) return;
      f(p); Core.Now("save", new { project = p });
      if (Project?.Id == id) { Project = p; StoryDo(new { @do = "project", project = p }); }
      if (Pieces.FirstOrDefault(x => x.Project.Id == id) is { } q) { q.Project = p; Tell(Part.Drawer); }
    } catch (Exception e) { Tell(e); }
  }
  public void Trash(string id) {
    if (Project?.Id == id) { ShowDrawer(); if (Project != null) return; }
    try {
      var title = All().FirstOrDefault(p => p.Id == id)?.Title ?? "Untitled";
      Core.Now("trash", new { id }); Pieces.RemoveAll(p => p.Project.Id == id); Tell(Part.Drawer);
      var entry = Core.Now("trashed")!.AsArray().FirstOrDefault(x => x.Text("title") == title)?.Text("entry"); Refresh();
      Speak($"“{title}” is in the trash.", entry == null ? null : "Put Back", false, () => PutBack(entry!));
    } catch (Exception e) { Tell(e); }
  }
  public void PutBack(string entry) { try { var p = Core.Now("putBack", new { entry }).To<Project>(); Notices.RemoveAll(n => n.Text == $"“{p.Title}” is in the trash."); Tell(Part.Notices); Refresh(); After("sync", 5, () => Sync(false)); } catch (Exception e) { Tell(e); } }

  bool listing, again;
  public void Refresh() {
    if (Project != null) Flush();
    if (listing) { again = true; return; }
    listing = true;
    Try(async () => {
      try {
        var list = (await Core.Later("pieces", new { open = Project?.Id }))!.AsArray().Select(o => new Piece { Project = o!["project"].To<Project>(), Next = (string?)o["next"], LastLine = o.Text("lastLine"), Caret = (int)o["caret"]!, Words = (int)o["words"]!, PanelCount = (int)o["panelCount"]!, Panels = o["panels"].To<List<Panel>>() }).ToList();
        Trashed = Core.Now("trashed")!.AsArray().Count; Pieces = list; Loaded = true;
      } finally { listing = false; }
      if (again) { again = false; Refresh(); return; }
      Tell(Part.Drawer);
    });
  }

  public static readonly string[] Kinds = [".md", ".markdown", ".txt", ".text", ".fountain"];
  public void Import(IEnumerable<string> files) {
    string? last = null;
    foreach (var f in files) {
      var ext = Path.GetExtension(f).ToLowerInvariant();
      if (!Kinds.Contains(ext)) { Speak($"And Then opens Markdown, plain text and Fountain files. {Path.GetFileName(f)} is something else."); continue; }
      try { last = Core.Now("create", new { title = Path.GetFileNameWithoutExtension(f), kind = ext == ".fountain" ? "screenplay" : "story", text = (string)Core.Now("import", new { path = f })! })!.Text("id"); } catch (Exception e) { Tell(e); }
    }
    if (last == null) return;
    if (!Prefs.ChosenPaper) { Prefs.ChosenPaper = true; if (Prefs.Step == Beginning.Page) Prefs.Step = Beginning.Done; }
    Open(last);
  }
  public void Export(string file) { Flush(); try { File.WriteAllText(file, Draft.Text, new System.Text.UTF8Encoding(false)); Speak($"Saved a copy as {Path.GetFileName(file)}."); } catch (Exception e) { Tell(e); } }

  // MARK: Writing

  void Edited(Span r, int delta) {
    edits++; lastKey = DateTime.UtcNow; int gone = r.Length - delta;
    Span Move(Span x) => AndThen.Draft.Shift(x, r.At, gone, r.Length) ?? new(r.At, 0);
    for (var i = 0; i < Beats.Count; i++) { var b = Beats[i]; if (b.End >= r.At) { var m = Move(new(b.Start, b.Length)); Beats[i] = b with { Start = m.At, Length = m.Length }; } }
    for (var i = 0; i < touched.Count; i++) touched[i] = Move(touched[i]);
    Touch(r, delta); MoveVoices(r.At, gone, r.Length);
    if (Card is { } c) { c.Range = Move(c.Range); if (c.Arrived && delta > 0 && (c.Typed += delta) >= 40 && !Hovered) CloseCard(); }
    if (Word is { } w) { w.Range = Move(w.Range); w.Typed += Math.Max(0, delta); if (w.Typed >= 40 && !Hovered) CloseWord(); }
    BeginningHeard();
    if (delta > 0 && r.Length < 3) { if (!Typing) { Typing = true; Tell(Part.Bar); } After("hush", 4, Stir); }
    if (!saveDue) { saveDue = true; After("save", 0.2, Save); }
    After("study", Beats.Count > 200 ? 0.8 : 0.35, Study);
    After("settled", 2, () => { if (Project is not { } p) return; Emit("text.settled", new() { ["id"] = p.Id, ["words"] = Words.ToString() }); AdoptTitle(); SettleStory(true); });
    After("quiet", 8, AutoDraw); After("sync", 20, () => Sync(false));
    if (OpenNote != null) { OpenNote = null; Tell(Part.Notes); }
  }
  public void Stir() { if (Typing) { Typing = false; Tell(Part.Bar); } }

  void Save() {
    saveDue = false; Stop("save");
    if (Project is not { } p || edits == savedEdits) return;
    string text = Draft.Text, id = p.Id; string? was = lastDisk; int n = edits; var watch = Syncing || Prefs.Sync != "off"; lastDisk = text;
    saving = saving.ContinueWith(_ => {
      Exception? failed = null;
      try {
        // A sync brought words from another device while the writer was typing here: they get a piece of their own before this is written.
        if (watch && was != null) {
          string? disk = null; try { disk = (string?)Core.Now("text", new { id }); } catch (CoreError) { }
          if (disk != null && disk != was && disk != text) {
            Core.Now("takeSnapshot", new { id, reason = "From another device" });
            Core.Now("create", new { title = p.Title + " (from another device)", kind = p.Kind, text = disk });
            ui.Later("Saved elsewhere", () => { SaidTwice(1); After("sync", 5, () => Sync(false)); });
          }
        }
        Core.Now("saveText", new { id, text }); stuck = null;
      } catch (Exception e) { stuck = text; failed = e; }
      ui.Later("Wrote", () => Wrote(id, n, failed));
    }, TaskScheduler.Default);
  }
  void Wrote(string id, int n, Exception? failed) {
    if (Project?.Id != id) return;
    if (failed != null) { lastDisk = null; Speak($"Your words are still here, but they could not be saved. {Say.Plain(failed)} Trying again.", lasting: true); After("save", 2, () => { savedEdits = -1; Save(); }); }
    else { savedEdits = Math.Max(savedEdits, n); if (Notices.RemoveAll(x => x.Text.StartsWith("Your words are still here")) > 0) Tell(Part.Notices); }
  }
  /// Waits until every word is on disk.
  public void Flush() { if (Project != null) Save(); try { saving.Wait(); } catch { } }

  CancellationTokenSource? studyStop;
  void Study() {
    if (Project is not { } p) return;
    studyStop?.Cancel(); var stop = studyStop = new(); int n = edits; string text = Draft.Text, id = p.Id;
    Try(async () => {
      var o = await Core.Later("study", new { text, kind = p.Kind, panels = Panels }, stop.Token);
      if (Project?.Id != id) return;
      if (edits != n) { if (!timers.ContainsKey("study")) Study(); return; }
      Take(o!); await StoryText(text, p.Kind); SettleStory(false);
    });
  }
  void Take(JsonNode o) {
    Words = (int)o["words"]!;
    Chapters = [.. o["chapters"]!.AsArray().Select(c => new Chapter((int)c!["id"]!, c.Text("title"), (int)c["start"]!, (int)c["length"]!))];
    Beats = [.. o["beats"]!.AsArray().Select(b => new Beat((int)b!["id"]!, (int)b["chapter"]!, (int)b["start"]!, (int)b["length"]!))];
    Matches = o["matches"] is JsonObject m ? m.ToDictionary(x => int.Parse(x.Key), x => Panels.FirstOrDefault(p => p.Id == (string)x.Value!)!).Where(x => x.Value != null).ToDictionary(x => x.Key, x => x.Value) : [];
    Stale = [.. o["stale"]?.AsArray().Select(x => (int)x!) ?? []];
    FollowVoices(); Marks(); Tell(Part.Title, Part.Strip);
  }
  /// Beats as they are this instant, for agents.
  async Task Fresh() { if (Project is { } p) { int n = edits; var o = await Core.Later("study", new { text = Draft.Text, kind = p.Kind, panels = Panels }); if (edits == n && Project?.Id == p.Id) Take(o!); } }
  void AdoptTitle() {
    if (Project is not { } p || p.Title != Say.Untitled(p.Kind)) return;
    var h = Draft.Text.TrimStart('\n').Split('\n')[0]; if (h.StartsWith("# ") && h.Length > 3 && h.Length < 300) Rename(h[2..]);
  }
  public Beat? CaretBeat { get { var at = Draft.Selection.At; return Beats.LastOrDefault(b => b.Start <= at) ?? Beats.FirstOrDefault(); } }
  public string TextOf(Beat b) => Draft.Text.Substring(Math.Min(b.Start, Draft.Text.Length), Math.Min(b.Length, Draft.Text.Length - Math.Min(b.Start, Draft.Text.Length)));

  // MARK: Page

  public PageColors Colors => Papers.Colors(Prefs.Paper, Dark, null, Strong);
  public void Dress() { Draft.Focused = FocusMode; Draft.Dress(Papers.Text(Prefs.Paper, Project?.Kind ?? "story", Prefs.TextScale, Prefs.Face), Colors); Marks(); Tell(Part.Page, Part.Foot); }
  /// Every piece keeps its own page. A new one begins on the page used last.
  public string PaperOf(Project p) => p.Paper is { } own && Papers.All.Contains(own) ? own : p.Created < Prefs.PapersSince ? Prefs.PaperBefore : Prefs.Paper;
  public void Choose(string paper) { if (Project is { } now && now.Paper != paper) Change(now.Id, p => p.Paper = paper); Prefs.Paper = paper; Prefs.ChosenPaper = true; Dress(); Tell(Part.Drawer); }
  public void Bigger(double by) { Prefs.TextScale += by; Dress(); }
  public void SetFocus(bool on) { FocusMode = on; if (on) CloseCard(); Dress(); Tell(Part.Bar, Part.Side, Part.Title); FocusText(); }

  // MARK: Talking to the person

  public void Speak(string text, string? action = null, bool lasting = false, Action? run = null, bool calm = false) {
    Notices.RemoveAll(n => n.Text == text); var x = new Notice { Text = text, Action = action, Run = run, Lasting = lasting, Calm = calm }; Notices.Add(x); if (Notices.Count > 3) Notices.RemoveAt(0);
    Tell(Part.Notices); if (!lasting) After("notice " + x.Id, 8, () => Drop(x));
  }
  public void Drop(Notice n) { if (Notices.Remove(n)) Tell(Part.Notices); }
  void Emit(string name, Dictionary<string, string> payload) { try { Core.Now("emit", new { name, payload }); } catch (Exception e) { Log.Write("Emit", e); } }

  /// Escape puts away the nearest thing: the question field, the card, a note, then focus mode.
  public bool Escape() {
    if (Speaking != null) { FinishVoice(); return true; }
    if (Asking != null) { StopAsking(); return true; }
    if (Leaving) { Leaving = false; Tell(Part.Bar); FocusText(); return true; }
    if (FindOpen) { CloseFind(); return true; }
    if (Word != null) { CloseWord(); FocusText(); return true; }
    if (Card != null) { CloseCard(); FocusText(); return true; }
    if (OpenNote != null) { OpenNote = null; Tell(Part.Notes); return true; }
    if (FocusMode) { SetFocus(false); return true; }
    if (Prefs.Step != Beginning.Done && Screen == Screen.Writing) { SkipBeginning(); return true; }
    return false;
  }
}
