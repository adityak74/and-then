using System.Text.Json.Nodes;
using System.Text.RegularExpressions;
using Windows.Graphics.Imaging;
using Windows.Storage.Streams;

namespace AndThen;

/// Everything that is not the page itself: sync, the story, drawings, and agents that ask.
partial class Model {
  void Told(string name, JsonObject o) {
    switch (name) {
      case "browse": _ = Windows.System.Launcher.LaunchUriAsync(new(o.Text("url"))); break;
      case "story": if (Project != null && o["story"] is JsonObject s) { Story = s; NoticeChanged(); Tell(Part.Story, Part.Foot); } break;
      case "agent": Asked(o); break;
      case "agentGone": if (asked.Remove((int)o["number"]!, out var c)) c.Cancel(); break;
    }
  }

  // MARK: Sync. Never holds up writing; failures are one plain line in Settings.

  public void Sync(bool asked) {
    if (asked) Flush();
    StoryDo(new { @do = "flush" });
    if (Syncing) return;
    if (Prefs.Sync == "off") { if (asked) Speak("Saved."); return; }
    Syncing = true; Tell(Part.Sync);
    Try(async () => {
      try {
        var r = (await Core.Later("sync", new { with = Prefs.Sync, folder = Prefs.SyncFolder, client = Prefs.DriveClient }))!;
        Syncing = false; SyncError = null; Prefs.LastSync = Say.Now; Pulled(r["pulled"].To<string[]>());
        if ((int)r["conflicts"]! is > 0 and var n) SaidTwice(n); else if (asked) Speak("Saved and synced.");
      } catch (Exception e) { Syncing = false; SyncError = Say.Plain(e); if (asked) Speak($"Saved on this PC. Sync did not finish: {SyncError}"); }
      Tell(Part.Sync);
    });
  }
  void SaidTwice(int n) => Speak(n == 1 ? "Something changed on two devices at once. Both versions are in your library." : $"{n} things changed on two devices at once. Both versions of each are in your library.", lasting: true);
  /// Brings changes from elsewhere onto the page, unless the writer has words that are not on disk yet.
  void Pulled(string[] ids) {
    if (ids.Length == 0) return; Refresh();
    if (Project is not { } p || !ids.Contains(p.Id)) return;
    StoryDo(new { @do = "reload" });
    if (All().FirstOrDefault(x => x.Id == p.Id) is { } fresh) { Project = fresh; StoryDo(new { @do = "project", project = fresh }); }
    try { Panels = Core.Now("panels", new { id = p.Id }).To<List<Panel>>(); Notes = Core.Now("notes", new { id = p.Id }).To<List<Note>>(); } catch (CoreError) { }
    VoicesPulled(p.Id); Marks(); Tell(Part.Title); if (edits != savedEdits) return;
    var t = (string)Core.Now("text", new { id = p.Id })!; if (t != Draft.Text) { var y = Draft.Scroll; Draft.Load(t, p.IsScreenplay, Draft.Selection.At); Draft.ScrollTo(y); lastDisk = t; Voices.ForEach(Place); Marks(); Tell(Part.VoicePlaces); }
    Study();
  }
  public void Restore(Snapshot s, Project p) {
    try {
      if (Project?.Id != p.Id || Screen != Screen.Writing) Open(p.Id); Flush();
      var t = (string)Core.Now("snapshotText", new { id = p.Id, snapshot = s })!; Core.Now("takeSnapshot", new { id = p.Id, reason = "Before going back" });
      if (t == Draft.Text) return; Draft.Replace(new(0, Draft.Text.Length), t, "Restore Version"); Save(); FocusText();
    } catch (Exception e) { Tell(e); }
  }

  // MARK: The living story

  public JsonObject? Story; public string? StoryLine; readonly List<Span> touched = []; bool storyOn;
  void BeginStory(Project p) { Story = null; StoryLine = null; touched.Clear(); storyOn = true; storyWork = storyWork.ContinueWith(_ => Core.Later("storyOpen", new { project = p, readsAlong = Prefs.ReadAlong })).Unwrap(); }
  void EndStory() { if (!storyOn) return; storyOn = false; Story = null; StoryLine = null; touched.Clear(); storyWork = storyWork.ContinueWith(_ => Core.Later("storyClose")).Unwrap(); try { storyWork.Wait(3000); } catch { } }
  Task storyWork = Task.CompletedTask;
  /// Things reach the story in the order the writer did them.
  Task ToStory(string method, object p) { if (!storyOn) return Task.CompletedTask; return storyWork = storyWork.ContinueWith(_ => Core.Later(method, p)).Unwrap().ContinueWith(t => { if (t.Exception is { } e) Log.Write(method, e.InnerException ?? e); }); }
  public void StoryDo(object p) => ToStory("storyDo", p);
  Task StoryText(string text, string kind) => ToStory("storyText", new { text, kind });
  void Touch(Span r, int delta) {
    if (delta >= 4000) return;      // a long paste is not read by itself: Story offers to read it instead
    var i = touched.FindIndex(t => t.At <= r.At && t.End + 1 >= r.At); if (i >= 0) touched[i] = new(touched[i].At, Math.Max(touched[i].End, r.End) - touched[i].At); else touched.Add(r);
  }
  /// Hands over the beats that were worked on: those the caret has left, and after a pause the one it is in.
  void SettleStory(bool paused) {
    if (!storyOn || Prefs.Step != Beginning.Done || touched.Count == 0) return;
    var here = CaretBeat?.Id; var still = new List<Span>();
    foreach (var b in Beats) {
      if (!touched.Any(t => (t.At < b.End && t.End > b.Start) || (t.At >= b.Start && t.At < b.End) || t.At == b.End) && !(paused && Words <= 400)) continue;
      if (paused || b.Id != here) StoryDo(new { @do = "settle", beat = b.Id }); else still.Add(new(b.Start, b.Length));
    }
    touched.Clear(); touched.AddRange(still);
  }
  string? noticed;
  void NoticeChanged() {
    var n = Story?["notice"]; var id = (string?)n?["id"]; if (id == noticed) return; noticed = id;
    StoryLine = n != null && Foot == null && Greeting == null && !Leaving && Needs == null && Prefs.Step == Beginning.Done && !SideShown("story") ? n.Text("text") : null;
  }
  public bool SideShown(string s) => Prefs.StripOn && !FocusMode && Prefs.Side == s && Prefs.Step == Beginning.Done;
  public void Show(string side) { if (FocusMode) SetFocus(false); Prefs.Side = side; Prefs.StripOn = true; Tell(Part.Side, Part.Foot); }
  public void ToggleSide() { Prefs.StripOn = !Prefs.StripOn; Tell(Part.Side); }
  /// Scrolls to words of the draft and marks them for a moment. The caret stays where the writer left it.
  public void ShowWords(string quote) {
    var near = Draft.Selection.At; var f = Find(quote); if (f.Count == 0) { Speak("Those words are no longer in the draft."); return; }
    var r = f.MinBy(x => Math.Abs(x.At - near)); Draft.Center(r.At);
    Draft.Marks = [.. Draft.Marks.Where(m => m.Id != "shown"), new("shown", r, Draft.Colors.Accent, true)];
    After("shown", 4, () => Draft.Marks = [.. Draft.Marks.Where(m => m.Id != "shown")]);
  }

  // MARK: Drawings

  public record Job(string Id, string Beat, string Style); public readonly List<Job> Jobs = []; public (int Done, int Of)? Queue; CancellationTokenSource? drawStop; readonly HashSet<string> refused = [];
  public bool StripShown => SideShown("strip");
  public List<Beat> Undrawn => [.. Beats.Where(b => !Matches.ContainsKey(b.Id) && !Jobs.Any(j => j.Beat == TextOf(b)))];
  void AutoDraw() {
    if (Prefs.Step != Beginning.Done || !StripShown || !Prefs.AutoDraw || !Prefs.Model.Draws || Screen != Screen.Writing || Jobs.Count > 0 || Queue != null || CaretBeat is not { } b || Matches.ContainsKey(b.Id)) return;
    var t = TextOf(b); if (t.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length < 40 || refused.Contains(t)) return;
    Try(async () => { try { await Draw(b, null, default); } catch (CoreError) { refused.Add(t); } });
  }
  public void DrawBeat(Beat? b, string? style = null) {
    if (b == null) { Speak("Write a few lines first. A panel draws what is already on the page."); return; }
    if (!StripShown) Show("strip"); Try(() => Draw(b, style, default));
  }
  public void DrawEverything() {
    var todo = Undrawn.Select(TextOf).ToList(); if (todo.Count == 0) { Speak("Everything so far is drawn."); return; }
    if (!StripShown) Show("strip"); drawStop?.Cancel(); var stop = drawStop = new();
    Try(async () => {
      try { for (var i = 0; i < todo.Count && !stop.IsCancellationRequested; i++) { Queue = (i, todo.Count); Tell(Part.Strip); if (Beats.FirstOrDefault(b => TextOf(b) == todo[i]) is { } b) await Draw(b, null, stop.Token); } }
      finally { Queue = null; Tell(Part.Strip); }
    });
  }
  public void StopDrawing() { drawStop?.Cancel(); drawAll.Cancel(); drawAll = new(); Queue = null; Jobs.Clear(); Tell(Part.Strip); }
  CancellationTokenSource drawAll = new();
  async Task<Panel> Draw(Beat b, string? style, CancellationToken outer) {
    if (Project is not { } p) throw new CoreError("No piece is open.");
    var t = TextOf(b); if (Jobs.Any(j => j.Beat == t)) throw new CoreError("That beat is being drawn right now.");
    var job = new Job(Guid.NewGuid().ToString(), t, style ?? p.Style); Jobs.Add(job); Tell(Part.Strip);
    using var stop = CancellationTokenSource.CreateLinkedTokenSource(outer, drawAll.Token);
    try {
      var r = (await Core.Later("draw", new { beat = new { id = b.Id, chapter = b.Chapter, text = t }, project = p, before = Before(Math.Min(b.Start, Draft.Text.Length)), style = job.Style }, stop.Token))!;
      var panel = r["panel"].To<Panel>(); Place(panel, t, b.Id, p.Id, r["cast"].To<List<CastEntry>>()); return panel;
    } catch (CoreError e) { Emit("panel.failed", new() { ["id"] = p.Id, ["beat"] = b.Id.ToString(), ["error"] = e.Message }); throw; }
    finally { Jobs.Remove(job); Tell(Part.Strip); }
  }
  /// Files a finished panel with its piece, even if the writer has moved on to another one meanwhile.
  void Place(Panel panel, string text, int beat, string id, List<CastEntry> cast) {
    var open = Project?.Id == id; var all = open ? Panels : Core.Now("panels", new { id }).To<List<Panel>>();
    if (open && Beats.FirstOrDefault(b => TextOf(b) == text) is { } now && Matches.TryGetValue(now.Id, out var old)) all.RemoveAll(q => q.Id == old.Id);
    all.Add(panel); Core.Now("savePanels", new { id, panels = all });
    if (cast.Count > 0) Change(id, p => { foreach (var c in cast) { if (p.Cast.FirstOrDefault(x => x.Name == c.Name) is { } h) h.Look = c.Look; else p.Cast.Add(c); } });
    if (open) { Panels = all; Study(); }
    Emit("panel.drawn", new() { ["id"] = id, ["panel_id"] = panel.Id, ["beat"] = beat.ToString(), ["artist"] = panel.Artist });
  }
  public void RemovePanel(string id) { if (Project is not { } p) return; Panels.RemoveAll(x => x.Id == id); try { Core.Now("savePanels", new { id = p.Id, panels = Panels }); } catch (Exception e) { Tell(e); } Study(); }
  public string PanelFolder(string id) => (string)Core.Now("panelFolder", new { id })!;

  // MARK: Agents. None of what they may ask for can change the draft.

  readonly Dictionary<int, CancellationTokenSource> asked = []; readonly Dictionary<string, (string Author, string Label)> pointers = [];
  public IReadOnlyDictionary<string, (string Author, string Label)> Pointers => pointers;
  async void Asked(JsonObject o) {
    var number = (int)o["number"]!; var stop = asked[number] = new(); var method = o.Text("method"); var who = o.Text("agent").Trim(); who = who[..Math.Min(40, who.Length)]; if (who is "" or "you" or "claude") who = "Agent";
    Arrive(who, method);
    try { var r = await Handle(method, o["params"] as JsonObject ?? [], who, stop.Token); Core.Now("agentReply", new { number, result = r ?? new { } }); }
    catch (Exception e) { if (e is not CoreError and not OperationCanceledException) Log.Write("Agent " + method, e); try { Core.Now("agentReply", new { number, error = Say.Plain(e) }); } catch { } }
    finally { asked.Remove(number); After("presence", 6, () => { Presence = PresenceName = null; Tell(Part.Presence); }); }
  }
  void Arrive(string who, string method) {
    if (method == "look_up_word") return;
    var doing = method switch { "leave_note" or "propose_edit" => "is leaving a note", "tag_voice_note" => "is sorting your voice notes", "draw_panel" or "set_panel_art" => "is drawing", "reply_to_note" => "is answering", "suggest_for_story" => "has a thought about the story", "use_lens" => "is taking a look", "point_at" => "is pointing", _ => "is reading" };
    Stop("presence"); PresenceName = who; Presence = $"{who} {doing}"; Tell(Part.Presence);
  }
  async Task<object?> Handle(string method, JsonObject p, string who, CancellationToken stop) {
    string Need(string k) => p[k] is JsonValue v && v.TryGetValue<string>(out var s) && !Say.Blank(s) ? s : throw new CoreError($"{method} needs \"{k}\" as text.");
    int Number(string k) => p[k] is JsonValue v && v.TryGetValue<double>(out var n) && n >= 0 ? (int)n : throw new CoreError($"{method} needs \"{k}\" as a whole number, 0 or more.");
    Project Here() => Screen == Screen.Writing && Project is { } x ? x : throw new CoreError("No piece is open. Use list_projects and open_project first.");
    Beat TheBeat() { var i = Number("beat"); return Beats.FirstOrDefault(b => b.Id == i) ?? throw new CoreError($"There is no beat {i}. The draft has {Beats.Count} beats now; get_state lists them."); }
    Span Only(string q) { var f = Find(q); return f.Count == 1 ? f[0] : throw new CoreError(f.Count == 0 ? "Those words are not in the draft. Read it again with read_draft and copy them exactly." : $"Those words appear {f.Count} times. Quote a few more words around them so there is only one place."); }
    switch (method) {
      case "get_state": {
        var r = new JsonObject { ["controls"] = new JsonArray([.. Controls.Select(c => new JsonObject { ["id"] = c.Id, ["label"] = c.Label, ["shortcut"] = c.Keys })]), ["selection"] = "", ["caret_paragraph"] = "" };
        if (Screen == Screen.Writing && Project is { } x) {
          await Fresh(); var s = Draft.Selection; var par = Styler.Around(Draft.Text, s.At);
          r["open"] = System.Text.Json.JsonSerializer.SerializeToNode(new {
            id = x.Id, title = x.Title, kind = x.Kind, words = Words, chapters = Chapters.Select(c => new { index = c.Id, title = c.Title }),
            beats = Beats.Select(b => { var d = new Dictionary<string, object> { ["index"] = b.Id, ["chapter"] = b.Chapter, ["stale"] = Stale.Contains(b.Id), ["excerpt"] = Cut(TextOf(b), 90).Replace('\n', ' ') }; if (Matches.TryGetValue(b.Id, out var q)) d["panel_id"] = q.Id; return d; }),
          });
          r["selection"] = Draft.Text.Substring(s.At, s.Length); r["caret_paragraph"] = Draft.Text.Substring(par.At, par.Length).Trim('\n');
        }
        if (Card is { } c) {
          var d = new JsonObject { ["lens"] = c.Lens.Id, ["passage"] = c.Passage, ["state"] = c.Phase == CardPhase.Loading ? "loading" : c.Phase == CardPhase.Failed ? "failed" : "ready" };
          if (c.Phase == CardPhase.Failed) d["error"] = c.Problem; if (c.Result is { } res) d["result"] = System.Text.Json.JsonSerializer.SerializeToNode(res, Json.Options); r["card"] = d;
        }
        return r;
      }
      case "list_projects": {
        if (Project != null) Flush(); var list = (await Core.Later("pieces", null, stop))!.AsArray();
        return new { projects = list.Select(o => { var x = o!["project"].To<Project>(); return new { id = x.Id, title = x.Title, kind = x.Kind, words = (int)o["words"]!, modified = Say.Iso(x.Modified), last_line = o.Text("lastLine"), panels = (int)o["panelCount"]!, finished = x.Finished }; }) };
      }
      case "create_project": {
        var kind = p.Text("kind"); if (kind is not ("story" or "article" or "script" or "screenplay")) throw new CoreError("kind must be story, article, script or screenplay.");
        var x = Core.Now("create", new { title = Need("title"), kind, text = p.Text("text") }); if (Screen == Screen.Drawer) Refresh(); return new { id = x.Text("id") };
      }
      case "open_project": {
        var id = Need("id"); var x = All().FirstOrDefault(q => q.Id == id) ?? throw new CoreError("There is no piece with that id. list_projects gives the ids.");
        if (Project?.Id != id && (DateTime.UtcNow - lastKey).TotalSeconds <= 5) throw new CoreError("The writer is in the middle of a sentence. Try again in a few seconds.");
        if (!Prefs.ChosenPaper) Prefs.ChosenPaper = true; Open(id); return new { id, title = x.Title };
      }
      case "read_draft": {
        var id = (string?)p["id"] ?? Project?.Id; var x = All().FirstOrDefault(q => q.Id == id) ?? throw new CoreError(p["id"] == null ? "No piece is open. Give an id from list_projects." : "There is no piece with that id. list_projects gives the ids.");
        var t = id == Project?.Id ? Draft.Text : (string)Core.Now("text", new { id })!; if (p["chapter"] == null && p["beat"] == null) return new { text = t };
        var s = (await Core.Later("study", new { text = t, kind = x.Kind }, stop))!; var what = p["beat"] != null ? "beat" : "chapter"; var list = s[what + "s"]!.AsArray(); var i = Number(what);
        var b = list.FirstOrDefault(q => (int)q!["id"]! == i) ?? throw new CoreError($"There is no {what} {i}. This draft has {list.Count}."); return new { text = t.Substring((int)b["start"]!, (int)b["length"]!) };
      }
      case "leave_note": { Here(); var q = Need("quote"); var body = Need("text"); Only(q); return new { note_id = AddNote(who, "note", q, body).Id }; }
      case "reply_to_note": { Here(); var id = Need("note_id"); var body = Need("text"); return new { note_id = Answered(Notes.FirstOrDefault(n => n.Id == id) ?? throw new CoreError("There is no note with that id on the open piece. list_notes gives the ids."), body, who).Id }; }
      case "get_story" or "suggest_for_story": Here(); await Fresh(); await StoryText(Draft.Text, Project!.Kind); return await Core.Later("storyAgent", new { method, @params = p, agent = who }, stop);
      case "look_up_word": return Core.Now("word", new { word = Need("word") });
      case "propose_edit": {
        Here(); var q = Need("quote"); var why = Need("why"); Only(q); var with = (string?)p["replacement"] ?? throw new CoreError("propose_edit needs \"replacement\". Send empty text to suggest a cut.");
        if (with == q) throw new CoreError("The replacement is the same as the quote."); return new { note_id = AddNote(who, "proposal", q, why, with).Id };
      }
      case "list_notes": {
        Here(); var want = (string?)p["status"]; if (want is not (null or "open" or "accepted" or "dismissed")) throw new CoreError("status must be open, accepted or dismissed.");
        return new { notes = Notes.Where(n => want == null || n.Status == want).Select(n => { var d = new Dictionary<string, string> { ["id"] = n.Id, ["author"] = n.Author, ["kind"] = n.Kind, ["quote"] = n.Quote, ["text"] = n.Text, ["status"] = n.Status, ["created"] = Say.Iso(n.Created) }; if (n.Replacement != null) d["replacement"] = n.Replacement; if (n.To != null) d["to"] = n.To; if (n.ReplyTo != null) d["reply_to"] = n.ReplyTo; return d; }) };
      }
      case "list_voice_notes": Here(); return new { voice_notes = OpenVoices.Select(v => new { id = v.Id, text = v.Text ?? "", tags = v.Tags ?? [], quote = v.Quote, seconds = v.Seconds, created = Say.Iso(v.Created) }) };
      case "tag_voice_note": {
        Here(); var id = Need("voice_id"); var tags = Core.Now("tidyTags", new { tags = Need("tags") }).To<List<string>>(); if (OpenVoices.All(v => v.Id != id)) throw new CoreError("There is no voice note with that id on the open piece. list_voice_notes gives the ids.");
        if (tags.Count == 0) throw new CoreError("tag_voice_note needs at least one tag."); ChangeVoice(id, null, v => v.Tags = tags); return new { tags };
      }
      case "point_at": {
        Here(); var r = Only(Need("quote")); var label = Cut(Need("label"), 80); var id = "point-" + Guid.NewGuid();
        foreach (var k in pointers.Where(x => x.Value.Author == who).Select(x => x.Key).ToList()) pointers.Remove(k);
        pointers[id] = (who, label); Draft.Marks = [.. Draft.Marks.Where(m => !m.Id.StartsWith("point-") || pointers.ContainsKey(m.Id)), new(id, r, Color(who), true)]; Tell(Part.Notes);
        After(id, 12, () => { pointers.Remove(id); Draft.Marks = [.. Draft.Marks.Where(m => m.Id != id)]; Tell(Part.Notes); }); return null;
      }
      case "use_lens": {
        Here(); var lens = Lens.All.FirstOrDefault(l => l.Id == p.Text("lens")) ?? throw new CoreError($"lens must be one of {string.Join(", ", Lens.All.Select(l => l.Id))}."); var ask = p.Text("ask"); if (lens.Id == "ask" && ask == "") throw new CoreError("The ask lens needs \"ask\": the question.");
        (string, Span)? at = p.Text("quote") is { Length: > 0 } q ? (q, Only(q)) : null; return new { result = System.Text.Json.JsonSerializer.SerializeToNode(await Run(lens, ask, at, who, stop), Json.Options) };
      }
      case "list_panels": Here(); await Fresh(); return new { panels = Beats.Where(b => Matches.ContainsKey(b.Id)).Select(b => { var q = Matches[b.Id]; return new { id = q.Id, beat = b.Id, style = q.Style, quote = q.Quote, alt = q.Alt, mood = q.Mood, artist = q.Artist }; }) };
      case "draw_panel": {
        Here(); await Fresh(); var style = (string?)p["style"]; if (style != null && !Styles.Any(s => s.Id == style)) throw new CoreError($"style must be one of {string.Join(", ", Styles.Select(s => s.Id))}.");
        return new { panel_id = (await Draw(TheBeat(), style, stop)).Id };
      }
      case "set_panel_art": {
        var x = Here(); await Fresh(); var b = TheBeat(); var text = TextOf(b); var alt = Need("alt"); var mood = (string?)p["mood"] ?? (Matches.TryGetValue(b.Id, out var old) ? old.Mood : "#8A94A0"); if (!Regex.IsMatch(mood, "^#[0-9A-Fa-f]{6}$")) throw new CoreError("mood must look like #E8A33D.");
        var quote = (string?)p["quote"] ?? (string)Core.Now("caption", new { text })!; if (!text.Contains(quote)) throw new CoreError("The quote is not in this beat. Captions are the writer's own words: copy up to about 14 of them exactly.");
        if (quote.Length > 160 || quote.Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries).Length > 20) throw new CoreError("That caption is too long. Copy at most about 14 words.");
        var panel = new Panel { Id = Guid.NewGuid().ToString(), BeatText = text, Style = x.Style, Quote = quote, Alt = alt, Mood = mood, Artist = who, Created = Say.Now };
        if (p["svg"] is JsonObject svg) {
          if (p["image_path"] != null) throw new CoreError("Send either image_path or svg, not both."); panel.Back = svg.Text("back"); panel.Mid = svg.Text("mid"); panel.Front = svg.Text("front"); if (panel.Back == "") throw new CoreError("svg needs \"back\", a setting that covers the whole panel.");
          foreach (var f in new[] { panel.Back, panel.Mid, panel.Front }) if (f != "") Core.Now("checkSvg", new { svg = f });
        } else { panel.ImageFile = panel.Id + ".png"; await BringIn(Need("image_path"), Path.Combine(PanelFolder(x.Id), panel.ImageFile)); }
        Place(panel, text, b.Id, x.Id, []); return new { panel_id = panel.Id };
      }
      case "make_reel": throw new CoreError("And Then on Windows cannot make reels yet.");
      case "look_at_app": {
        var png = Picture?.Invoke() ?? throw new CoreError("The window is not open. Ask the writer to open And Then."); var dir = Path.Combine(Root, "Looks"); Directory.CreateDirectory(dir);
        foreach (var f in Directory.GetFiles(dir, "look-*.png").Order().SkipLast(19)) try { File.Delete(f); } catch (IOException) { }
        var file = Path.Combine(dir, $"look-{DateTimeOffset.UtcNow.ToUnixTimeMilliseconds()}.png"); File.WriteAllBytes(file, png); return new { png_path = file };
      }
      case "set_agent_view": throw new CoreError("And Then on Windows has no agent view yet. get_state lists the controls.");
      default: throw new CoreError($"And Then has no method called {method}.");
    }
  }
  static string Cut(string s, int n) { if (s.Length <= n) return s; if (char.IsHighSurrogate(s[n - 1])) n--; return s[..n]; }
  public static readonly (string Id, string Label)[] Styles = [("midnightInk", "Midnight ink"), ("gouache", "Gouache"), ("saturdayCartoon", "Saturday cartoon"), ("paperTheatre", "Paper theatre"), ("storyboard", "Storyboard pencil"), ("twoInk", "Two-ink print")];
  static readonly (string Id, string Label, string Keys)[] Controls = [.. Lens.All.Select(l => ("lens." + l.Id, l.Label, "ctrl+" + l.Key.ToLowerInvariant())), ("drawer.open", "All Writing", "ctrl+l"), ("history.open", "History", "ctrl+h"), ("sync.now", "Save and Sync", "ctrl+s"), ("word.lookup", "Look Up Word", "ctrl+d"), ("voice.record", "Record a voice note", "ctrl+shift+r"), ("side.toggle", "Show or hide what is beside the page", "ctrl+\\")];

  /// Copies an agent's picture into the piece as an upright 3:4 PNG, after making sure it really is a picture of a sensible size.
  static async Task BringIn(string path, string to) {
    var f = new FileInfo(path); if (!f.Exists) throw new CoreError($"There is no image at {path}."); if (f.Length > 60_000_000) throw new CoreError("That image is larger than 60 MB. Send a smaller one.");
    try {
      using var s = File.OpenRead(path); var d = await BitmapDecoder.CreateAsync(s.AsRandomAccessStream()); uint w = d.OrientedPixelWidth, h = d.OrientedPixelHeight;
      if (w < 240 || h < 320) throw new CoreError($"That image is {w} x {h}. Send one at least 240 x 320, upright 3:4.");
      uint cw = Math.Min(w, h * 3 / 4), ch = Math.Min(h, w * 4 / 3);
      var px = await d.GetPixelDataAsync(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, new() { Bounds = new() { X = (w - cw) / 2, Y = (h - ch) / 2, Width = cw, Height = ch } }, ExifOrientationMode.RespectExifOrientation, ColorManagementMode.ColorManageToSRgb);
      using var m = new InMemoryRandomAccessStream(); var e = await BitmapEncoder.CreateAsync(BitmapEncoder.PngEncoderId, m); e.SetPixelData(BitmapPixelFormat.Bgra8, BitmapAlphaMode.Premultiplied, cw, ch, 96, 96, px.DetachPixelData());
      if (ch > 2400) { e.BitmapTransform.ScaledHeight = 2400; e.BitmapTransform.ScaledWidth = 1800; e.BitmapTransform.InterpolationMode = BitmapInterpolationMode.Fant; }
      await e.FlushAsync(); Directory.CreateDirectory(Path.GetDirectoryName(to)!); m.Seek(0); using var o = File.Create(to); await m.AsStreamForRead().CopyToAsync(o);
    } catch (System.Runtime.InteropServices.COMException) { throw new CoreError("That file is not an image And Then can read. Send a PNG or JPEG."); }
  }
}
