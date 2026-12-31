using System.Globalization;
using System.Text.RegularExpressions;

namespace AndThen;

partial class Model {
  // MARK: The beginning. The first run is a first piece of writing; each step waits for the writer, and Escape ends it.

  public void Whisper(string text, double? seconds) {
    Foot = text; Tell(Part.Foot); Stop("foot");
    if (seconds is { } s) After("foot", s, () => { if (Foot == text) { Foot = null; Tell(Part.Foot); } });
  }
  void Unwhisper() { Stop("foot"); if (Foot != null) { Foot = null; Tell(Part.Foot); } }

  public void BeginWriting(string paper) { Prefs.Paper = paper; Prefs.ChosenPaper = true; Prefs.StripOn = false; Prefs.Asked = 0; Prefs.Step = Beginning.Question; Begin("story"); }
  public void BringUnfinished(string paper, IEnumerable<string> files) {
    Prefs.Paper = paper; Prefs.StripOn = false; Prefs.Asked = 2; Prefs.Step = Beginning.Going; var was = Project?.Id;
    Import(files);
    if (Project == null || Project.Id == was) { if (Screen == Screen.FirstRun) Prefs.Step = Beginning.Page; return; }
    After("pause", 1.2, Pause);
  }
  public void SkipBeginning() {
    if (Prefs.Step == Beginning.Done) return;
    var start = Prefs.Step == Beginning.Page;
    Prefs.Step = Beginning.Done; Prefs.StripOn = true; Needs = null; Unwhisper();
    if (start) { Prefs.ChosenPaper = true; Screen = Project == null ? Screen.Drawer : Screen.Writing; Refresh(); Tell(Part.Screen); }
    Tell(Part.Bar, Part.Side, Part.Foot);
  }
  public void ShowBeginningAgain() { if (!Leave()) return; Needs = null; Prefs.Step = Beginning.Page; Screen = Screen.FirstRun; Tell(Part.Screen, Part.Title); }

  void BeginningHeard() {
    if (Prefs.Step == Beginning.Question && Draft.Text.Length > 0) { Prefs.Step = Beginning.Going; Tell(Part.Foot); }
    if (Greeting != null) { Greeting = null; Tell(Part.Foot); }
    After("pause", Prefs.Step == Beginning.Done ? 7 : 3, Pause); After("longPause", 50, LongPause);
  }
  void Pause() {
    if (Screen != Screen.Writing || Asking != null) return;
    if (Prefs.Step == Beginning.Going) {
      if (Words >= 40) { FirstHelp(); return; }
      if (Prefs.Asked < 2 && Words >= 4) { Prefs.Asked++; Whisper("And then?", 9); }
    } else if (Prefs.Step == Beginning.Done) Teach();
  }
  /// Enough is on the page for the assistant to be of use. If it is not set up yet, that is said once, in plain words.
  bool checking;
  void FirstHelp() {
    if (Needs != null || checking) return;
    checking = true;
    Try(async () => {
      try {
        var (ready, message) = await Status(default);
        if (Prefs.Step != Beginning.Going || Screen != Screen.Writing) return;
        if (!ready) { Needs = message; Tell(Part.Bar); return; }
        ShowEyes();
      } finally { checking = false; }
    });
  }
  void ShowEyes() { Prefs.Step = Beginning.Eyes; Tell(Part.Bar); Whisper("Press Ctrl+1 to see this through someone else’s eyes.", 60); After("eyesEnd", 61, () => { if (Prefs.Step == Beginning.Eyes) { Prefs.Step = Beginning.Done; Tell(Part.Side); } }); }
  public async Task<(bool, string)> Status(CancellationToken stop) { var s = await Core.Later("status", null, stop); return ((bool)s!["ready"]!, s.Text("message")); }
  public void CheckAgain() => Try(async () => { var (ready, message) = await Status(default); if (Needs == null) return; if (ready) { Needs = null; ShowEyes(); } else Needs = message; Tell(Part.Bar); });
  public void Later() { Needs = null; Prefs.Step = Beginning.Done; Prefs.StripOn = true; Tell(Part.Bar, Part.Side); FocusText(); }

  // MARK: One thing at a time, each once ever

  void Learned(string lens) {
    Prefs.Teach(lens);
    if (Prefs.Step == Beginning.Eyes) { Prefs.Step = Beginning.Done; Tell(Part.Side); }
    if (Foot?.StartsWith("Press Ctrl+") == true) Unwhisper();
  }
  bool Calm => !taughtNow && Foot == null && StoryLine == null && Card == null && Word == null;
  [GeneratedRegex(@"\b(1[0-9]{3}|20[0-9]{2})\b|\b[0-9][0-9.,]* ?(%|percent|million|billion|km|miles|metres|meters)")] private static partial Regex Fact();
  void Teach() {
    if (!Calm || Passage() is not { } p) return;
    var t = Draft.Text.Substring(p.At, p.Length);
    if (!Prefs.Taught("factcheck") && Fact().IsMatch(t)) Hint("factcheck", "Press Ctrl+3 to check that against real sources.");
    else if (!Prefs.Taught("pov") && Words > 120) Hint("pov", "Press Ctrl+1 to see this through someone else’s eyes.");
    else if (!Prefs.Taught("reader") && Words > 400) Hint("reader", "Press Ctrl+5 to hear from someone reading this for the first time.");
    else if (!Prefs.Taught("extend") && Words > 200 && t.Length < 120) Hint("extend", "Press Ctrl+2 to stay in this moment a little longer.");
  }
  void LongPause() { if (Prefs.Step == Beginning.Done && Screen == Screen.Writing && Calm && !Prefs.Taught("question") && Words > 60) Hint("question", "Press Ctrl+4 for one question about this."); }
  void Hint(string lens, string text) { taughtNow = true; Prefs.Teach(lens); Whisper(text, 16); }

  // MARK: A line for next time

  /// Going back in the middle of something: one optional line first, only if something was written this time.
  public void GoBack() {
    if (Screen == Screen.Writing && !Leaving && Prefs.Step == Beginning.Done && edits > 0 && edits != askedAt && Words >= 20 && Project?.Finished == false) { askedAt = edits; CloseCard(); CloseWord(); if (FocusMode) SetFocus(false); Leaving = true; Tell(Part.Bar); Draft.ShowEnd(); }
    else { Leaving = false; ShowDrawer(); }
  }
  public void LeaveLine(string text) {
    Leaving = false; var t = text.Trim();
    if (t != "" && Project != null) { Notes.RemoveAll(n => n.Author == "you" && n.Status == "open" && n.Text.StartsWith(NextMark)); AddNote("you", "note", "", NextMark + t); }
    ShowDrawer();
  }

  // MARK: Words

  public void LookUp(string? asked = null) {
    if (Screen != Screen.Writing) return;
    if (asked != null) { if (Word is not { } w) return; Turn(w, asked); return; }
    var r = Draft.Selection; var t = Draft.Text;
    if (r.Length is 0 or > 60) {
      if (t.Length == 0) return;
      var p = Styler.Around(t, r.At); var o = Core.Now("wordAt", new { text = t.Substring(p.At, p.Length), at = r.At - p.At });
      if (o?["start"] is not { } start) return;
      r = new(p.At + (int)start, (int)o["length"]!);
    }
    CloseCard(); Turn(new() { Text = t.Substring(r.At, r.Length).Trim(), Range = r }, t.Substring(r.At, r.Length).Trim());
  }
  void Turn(WordCard w, string word) { w.Shown = word; w.All = false; var e = Core.Now("word", new { word }); w.Entry = e?["found"] != null ? null : e; Word = w; Tell(Part.Word); KeepWord(); }
  public void MoreOfWord() { if (Word is { } w) { w.All = true; Tell(Part.Word); KeepWord(); } }
  void KeepWord() { var id = Word?.Id; After("word", 25, () => { if (Word?.Id != id) return; if (Hovered) KeepWord(); else CloseWord(); }); }
  public void CloseWord() { if (Word != null) { Hovered = false; Word = null; Tell(Part.Word); } }
  /// The writer's own click, and one undo away.
  public void UseWord() {
    if (Word is not { } w || w.Range.End > Draft.Text.Length || Draft.Text.Substring(w.Range.At, w.Range.Length).Trim() != w.Text) { CloseWord(); return; }
    var n = char.IsUpper(w.Text[0]) ? Say.Capital(w.Shown) : w.Shown; CloseWord();
    Draft.Replace(new(w.Range.At, w.Text.Length), n, "Use Word"); FocusText();
  }

  // MARK: Lenses

  /// The selection, or the paragraph with the caret, or the nearest one before it that has words.
  Span? Passage() {
    var t = Draft.Text; var r = Draft.Selection;
    if (r.Length == 0 || Styler.Blank(t, r)) {
      if (t.Length == 0) return null;
      r = Styler.Around(t, r.At); while (Styler.Blank(t, r) && r.At > 0) r = Styler.Around(t, r.At - 1);
      if (Styler.Blank(t, r)) return null;
    }
    int a = r.At, b = r.End; while (a < b && char.IsWhiteSpace(t[a])) a++; while (b > a && char.IsWhiteSpace(t[b - 1])) b--;
    return new(a, b - a);
  }
  string Before(int at) { var a = Math.Max(0, at - 6000); if (a > 0 && char.IsLowSurrogate(Draft.Text[a])) a++; return Draft.Text[a..at]; }

  public void Look(Lens lens, string ask = "") { if (Screen == Screen.Writing) Try(async () => { try { await Run(lens, ask, null, null, default); } catch (CoreError) { } }); }
  public void LookAgain(string person) { if (Card is { } c) Try(async () => { try { await Run(Lens.Of("pov"), person, (c.Passage, c.Range), null, default); } catch (CoreError) { } }); }

  /// Runs a lens and shows its card. Anything already running is let go first.
  async Task<LensResult> Run(Lens lens, string ask, (string, Span)? place, string? agent, CancellationToken outer) {
    lensStop?.Cancel();
    if (Project is not { } p) throw new CoreError("No piece is open. Use open_project first.");
    string text; Span range;
    if (place is { } q) (text, range) = q;
    else if (Passage() is { } r) (text, range) = (Draft.Text.Substring(r.At, r.Length), r);
    else {
      const string m = "There is nothing on the page yet. Write a line, then look again.";
      Card = new() { Lens = lens, Ask = ask, Phase = CardPhase.Failed, Problem = m, Arrived = true }; Tell(Part.Card); Expire(Card); throw new CoreError(m);
    }
    if (FocusMode) SetFocus(false);
    Word = null; Learned(lens.Id); BringIntoView(range);
    var c = Card = new() { Lens = lens, Ask = ask, Passage = text, Range = range }; Tell(Part.Word, Part.Card);
    Emit("lens.opened", new() { ["lens"] = lens.Id, ["passage"] = text[..Math.Min(400, text.Length)], ["by"] = agent ?? "you" });
    var t = Draft.Text; var end = range.End;
    var request = new { lens = lens.Id, passage = text, before = Before(range.At), after = t.Substring(end, Math.Min(1500, t.Length - end)), title = p.Title, kind = p.Kind, ask };
    using var stop = CancellationTokenSource.CreateLinkedTokenSource(outer); lensStop = stop;
    try {
      var result = (await Core.Later("look", new { request }, stop.Token)).To<LensResult>();
      if (Card == c) Finish(c, () => { c.Phase = CardPhase.Result; c.Result = result; });
      Emit("lens.result", new() { ["lens"] = lens.Id, ["headline"] = result.Headline });
      return result;
    } catch (OperationCanceledException) { if (Card == c) CloseCard(); throw new CoreError("The writer moved on before this was ready."); }
    catch (Exception e) { if (Card == c) Finish(c, () => { c.Phase = CardPhase.Failed; c.Problem = Say.Plain(e); }); throw; }
    finally { if (lensStop == stop) lensStop = null; }
  }
  void Finish(Card c, Action f) { f(); c.Arrived = true; c.Typed = 0; Tell(Part.Card); Expire(c); }
  /// The card leaves by itself after about 25 seconds without the pointer or the keyboard in it.
  void Expire(Card c) {
    var left = 50;
    void Tick() { if (Card != c) return; if (!Hovered && --left <= 0) { CloseCard(); return; } After("card", 0.5, Tick); }
    After("card", 0.5, Tick);
  }
  public void CloseCard() {
    if (Card is not { } c) return;
    if (c.Phase == CardPhase.Loading) lensStop?.Cancel(); else LastCard = c;
    Hovered = false; Card = null; Tell(Part.Card);
  }
  void BringIntoView(Span r) { if (Draft.Where(new(r.End, 0)) is not { } q || q.Y < 60 || q.Y > Draft.ActualHeight - 160) Draft.Center(r.End); }
  public void RecallCard() {
    if (Card != null || LastCard is not { } l || Screen != Screen.Writing) return;
    var c = l.Again(); c.Range = Find(c.Passage).Select(x => (Span?)x).FirstOrDefault() ?? new(Math.Min(c.Range.At, Draft.Text.Length), 0);
    Card = c; BringIntoView(c.Range); Tell(Part.Card); Expire(c);
  }
  /// The words Keep and Insert work with: the picked item, or everything the card says.
  static string CardWords(Card c) {
    if (c.Result is not { } r) return ""; if (r.Items.Count == 0) return r.Headline;
    if (c.Lens.Id is "factcheck" or "reader") return string.Join("\n", r.Items.Select(i => string.Join(": ", new[] { i.Label, i.Text }.Where(s => s != ""))));
    return r.Items[Math.Min(c.Pick, r.Items.Count - 1)].Text;
  }
  static string Anchor(string t) => (string)Core.Now("anchor", new { text = t })!;
  public void KeepCard() { if (Card is not { } c) return; AddNote("claude", "note", Anchor(c.Passage), CardWords(c)); CloseCard(); FocusText(); }
  /// Only ever runs from the writer's own click.
  public void InsertCard() {
    if (Card is not { } c) return;
    var t = Draft.Text; var end = Styler.Around(t, Math.Min(c.Range.End, t.Length)).End; var broken = end > 0 && t[end - 1] == '\n'; var words = CardWords(c); CloseCard();
    Draft.Replace(new(end, 0), broken ? "\n" + words + "\n" : "\n\n" + words, "Insert"); FocusText();
  }

  // MARK: The question field

  public void StartAsking(string what) { if (Screen != Screen.Writing) return; FinishVoice(); Stir(); if (FocusMode) SetFocus(false); Asking = what; Tell(Part.Bar); }
  public void StopAsking() { Asking = null; Tell(Part.Bar); FocusText(); }
  public void Answer(string text) {
    var t = text.Trim(); var what = Asking; StopAsking(); if (t == "") return;
    if (what == "question") { if (AskTo == "") Look(Lens.Of("ask"), t); else Ask(AskTo, t); }
    else if (Passage() is { } p) AddNote("you", "note", Anchor(Draft.Text.Substring(p.At, p.Length)), t); else Speak("Write a line first, so the note has something to stand beside.");
  }

  // MARK: Margin

  public List<Span> Find(string quote) {
    var all = new List<Span>(); if (quote == "") return all; var t = Draft.Text; var from = 0;
    while (from < t.Length && all.Count < 50) { var i = t.IndexOf(quote, from, StringComparison.Ordinal); if (i < 0) break; all.Add(new(i, quote.Length)); from = i + Math.Max(1, quote.Length); }
    return all;
  }
  public IEnumerable<Note> OpenNotes => Notes.Where(n => n.Status == "open");
  public Rgb Color(string author) => Papers.Author(author, author is "you" or "claude" ? 0 : Prefs.Slot(author), Prefs.Paper, Draft.Colors);
  /// Finds every open note's words again and underlines them. A mark that is still in place keeps its place.
  void Marks() {
    var m = new List<Mark>(); var had = Draft.Marks;
    if (Project?.Finished != true) foreach (var n in OpenNotes.Where(n => n.ReplyTo == null && n.Quote != "")) {
      var known = had.FirstOrDefault(x => x.Id == n.Id)?.Range;
      if (known is { } k && k.End <= Draft.Text.Length && Draft.Text.AsSpan(k.At, k.Length).SequenceEqual(n.Quote)) m.Add(new(n.Id, k, Color(n.Author)));
      else if (Find(n.Quote) is { Count: > 0 } f) m.Add(new(n.Id, f.MinBy(x => Math.Abs(x.At - (known?.At ?? x.At))), Color(n.Author)));
    }
    m.AddRange(had.Where(x => x.Highlight && (x.Id == "shown" || pointers.ContainsKey(x.Id))));
    Draft.Marks = m; Tell(Part.Notes);
  }
  Note AddNote(string author, string kind, string quote, string text, string? replacement = null, string? to = null, string? replyTo = null) {
    var n = Core.Now("newNote", new { author, kind, quote, text, replacement, to, replyTo }).To<Note>();
    if (Project is not { } p) return n;
    Notes.Add(n); SaveNotes(); Marks(); Emit("note.added", new() { ["id"] = p.Id, ["note_id"] = n.Id, ["author"] = author, ["kind"] = kind }); return n;
  }
  void SaveNotes() { try { Core.Now("saveNotes", new { id = Project!.Id, notes = Notes }); } catch (Exception e) { Tell(e); } }
  public void Resolve(string id, string status) {
    if (Project is not { } p || Notes.FirstOrDefault(n => n.Id == id) is not { } n) return;
    foreach (var r in Replies(id)) r.Status = status; n.Status = status; OpenNote = null; SaveNotes(); Marks();
    if (status != "open") Emit("note.resolved", new() { ["id"] = p.Id, ["note_id"] = id, ["status"] = status, ["author"] = n.Author });
  }
  public void Accept(string id) {
    if (Notes.FirstOrDefault(n => n.Id == id) is not { Kind: "proposal", Replacement: { } with } n) return;
    var all = Find(n.Quote); var place = Draft.Marks.FirstOrDefault(m => m.Id == id)?.Range;
    Span? r = place is { } k && all.Contains(k) ? k : all.Count == 1 ? all[0] : null;
    if (r is not { } at) { OpenNote = null; Tell(Part.Notes); Speak(all.Count == 0 ? "Those words have changed since, so the edit was not made. The note is still in the margin." : "Those words appear more than once now, so the edit was not made."); return; }
    Draft.Replace(at, with, "Accept Proposal"); Resolve(id, "accepted");
    Draft.OnUndo(() => Resolve(id, "open"));       // taking the edit back puts the proposal back in the margin as well
    FocusText();
  }

  // MARK: Talking with connected agents in the margin

  public string[] AgentsHere { get { try { return Core.Now("listeners").To<string[]>(); } catch { return []; } } }
  Note RootOf(Note n) { var seen = new HashSet<string>(); while (n.ReplyTo is { } up && seen.Add(n.Id) && Notes.FirstOrDefault(x => x.Id == up) is { } p) n = p; return n; }
  public List<Note> Replies(string id) => [.. Notes.Where(n => n.ReplyTo != null && n.Id != id && RootOf(n).Id == id).OrderBy(n => n.Created)];
  /// The name of whoever still owes the writer an answer, once two minutes have gone by.
  public string? WaitingOn(Note n) { var last = Replies(n.Id).LastOrDefault() ?? n; return last.Author == "you" && last.To is { } to && Say.Now - last.Created > 120 ? to : null; }
  public void Ask(string agent, string text, Note? about = null) {
    string quote; if (about != null) quote = about.Quote; else if (Passage() is { } p) quote = Anchor(Draft.Text.Substring(p.At, p.Length)); else { Speak("Write a line first, so the question has something to stand beside."); return; }
    var q = AddNote("you", "note", quote, text, to: agent, replyTo: about?.Id);
    Emit("writer.asked", new() { ["note_id"] = q.Id, ["to"] = agent, ["text"] = text, ["quote"] = quote });
    if (about == null) Whisper($"Asked {agent}", 5);
  }
  /// An agent's answer. It is kept in the margin at once and shown on the card at the next pause.
  Note Answered(Note n, string text, string who) {
    var a = AddNote(who, "note", n.Quote, text, replyTo: n.Id); var piece = Project?.Id;
    Try(async () => {
      for (var i = 0; i < 240 && ((DateTime.UtcNow - lastKey).TotalSeconds < 2 || Hovered || Asking != null || Leaving); i++) await Task.Delay(500);
      if (Card?.Phase == CardPhase.Loading || Project?.Id != piece || Screen != Screen.Writing || OpenNote == RootOf(n).Id) return;
      var at = Find(n.Quote).Select(x => (Span?)x).FirstOrDefault() ?? new(Draft.Selection.At, 0); CloseWord();
      Card = new() { Lens = Lens.Of("ask"), Ask = n.Text, Passage = n.Quote, Range = at, Phase = CardPhase.Result, Result = new() { Headline = n.Text, Items = [new() { Text = text }] }, Arrived = true, By = who };
      Tell(Part.Card); Expire(Card);
    });
    return a;
  }

  // MARK: Finding. Capitals and accents make no difference.

  public bool FindOpen, Replacing; public string FindText = "", FindWith = ""; public List<Span> Found = []; public int FoundAt = -1;
  public void OpenFind(bool replace) {
    if (Screen != Screen.Writing) return; var s = Draft.Selection;
    if (s.Length is > 0 and < 200 && !Draft.Text.AsSpan(s.At, s.Length).Contains('\n')) FindText = Draft.Text.Substring(s.At, s.Length);
    FindOpen = true; Replacing = replace; Count(); FoundAt = Found.IndexOf(s); Tell(Part.Find);
  }
  public void CloseFind() { FindOpen = false; Tell(Part.Find); FocusText(); }
  void Count() {
    Found = []; if (FindText == "") return; var i = 0; var t = Draft.Text; var info = CultureInfo.CurrentCulture.CompareInfo;
    while (i < t.Length && Found.Count < 5000) { var k = info.IndexOf(t.AsSpan(i), FindText, CompareOptions.IgnoreCase | CompareOptions.IgnoreNonSpace | CompareOptions.IgnoreWidth, out var n); if (k < 0 || n == 0) break; Found.Add(new(i + k, n)); i += k + n; }
  }
  public void Seek(string text) { FindText = text; Count(); var from = Draft.Selection.At; GoTo(Found.FindIndex(r => r.At >= from) is var i && i < 0 ? 0 : i); }
  public void Next(int step) {
    if (Screen != Screen.Writing) return; if (FindText == "") { OpenFind(false); return; }
    Count(); var s = Draft.Selection; if (Found.Count == 0) { FoundAt = -1; Tell(Part.Find); return; }
    var i = step > 0 ? Found.FindIndex(r => r.At >= (s.Length > 0 ? s.End : s.At)) : Found.FindLastIndex(r => r.End <= s.At); GoTo(i < 0 ? step > 0 ? 0 : Found.Count - 1 : i);
  }
  void GoTo(int i) { FoundAt = i < Found.Count ? i : -1; if (FoundAt >= 0) { Draft.Select(Found[i]); BringIntoView(Found[i]); } Tell(Part.Find); }
  public void ReplaceOne() { var s = Draft.Selection; if (Found.Contains(s)) { Draft.Replace(s, FindWith, "Replace"); } Next(1); }
  public void ReplaceAll() {
    Count(); if (Found.Count == 0) return; var n = Found.Count; var b = new System.Text.StringBuilder(); var at = 0; var t = Draft.Text;
    foreach (var r in Found) { b.Append(t, at, r.At - at).Append(FindWith); at = r.End; }
    int a = Found[0].At, z = Found[^1].End; Draft.Replace(new(a, z - a), b.ToString()[a..], "Replace All"); Count(); FoundAt = -1; Tell(Part.Find); Speak(n == 1 ? "Replaced 1." : $"Replaced {n:N0}.");
  }
}
