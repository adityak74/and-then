using Microsoft.UI;
using Microsoft.UI.Input;
using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.ApplicationModel.DataTransfer;
using Windows.Foundation;
using Windows.System;
using Windows.UI;
using Shape2 = Microsoft.UI.Xaml.Shapes.Shape;

namespace AndThen;

record Mark(string Id, Span Range, Rgb Color, bool Highlight = false);

/// The page and the writer's text on it. The text box is Windows' own, so typing, input methods, spelling and screen readers work as everywhere;
/// the sheet, its lines and its margin are drawn behind it. It never completes, predicts or rewrites.
partial class Draft : Grid {
  public readonly RichEditBox Box = new();
  readonly Canvas paper = new() { IsHitTestVisible = false }, lines = new() { IsHitTestVisible = false };
  /// Under the writer's words that have a note: a faint pencil line, and a clear one while the note is open. Drawn beside the text box, never in it.
  readonly Canvas pencil = new() { IsHitTestVisible = false };
  readonly Rectangle sheet = new(), shade = new(), margin = new() { Width = 1.5 };
  /// Over the text: marks in the margin, cards.
  public readonly Canvas Over = new();
  ScrollViewer? scroller;

  public string Text { get; private set; } = "";
  public TextSpec Spec { get; private set; } = Papers.Text("office", "story", 1, "");
  public PageColors Colors { get; private set; } = new();
  Styler styler = new(Papers.Text("office", "story", 1, ""), false);
  bool screenplay, composing, quiet;
  public bool Focused;

  /// The range that changed, as it is now, and by how much the text grew.
  public event Action<Span, int>? Edited;
  public event Action? Selected, Moved;
  public event Action? LookUp;

  public Draft() {
    Children.Add(paper); Children.Add(pencil); Children.Add(Box); Children.Add(Over);
    foreach (var e in new UIElement[] { shade, sheet, lines, margin }) paper.Children.Add(e);
    AutomationProperties.SetAutomationId(Box, "draft"); AutomationProperties.SetName(Box, "Draft");
    Box.AcceptsReturn = true; Box.TextWrapping = TextWrapping.Wrap; Box.BorderThickness = new(0); Box.CornerRadius = new(0);
    Box.IsTextPredictionEnabled = false; Box.IsSpellCheckEnabled = false; Box.ClipboardCopyFormat = RichEditClipboardFormat.PlainText;
    Box.DisabledFormattingAccelerators = DisabledFormattingAccelerators.All; Box.SelectionFlyout = null; Box.IsTabStop = true; Box.UseSystemFocusVisuals = false;
    Box.HorizontalAlignment = HorizontalAlignment.Stretch; Box.VerticalAlignment = VerticalAlignment.Stretch;
    var clear = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
    foreach (var k in new[] { "TextControlBackground", "TextControlBackgroundPointerOver", "TextControlBackgroundFocused", "TextControlBackgroundDisabled", "TextControlBorderBrush", "TextControlBorderBrushPointerOver", "TextControlBorderBrushFocused", "TextControlElevationBorderBrush", "TextControlElevationBorderFocusedBrush" }) Box.Resources[k] = clear;
    Box.Resources["TextControlBorderThemeThickness"] = new Thickness(0); Box.Resources["TextControlBorderThemeThicknessFocused"] = new Thickness(0);
    Box.Document.UndoLimit = 0;                       // its own history would also remember every change of colour; see Undo below
    Box.TextChanged += (_, _) => Heard();
    Box.SelectionChanged += (_, _) => { if (quiet) return; var s = Selection; if (Peek(0, int.MaxValue).EndPosition is var n && (n == Text.Length || n == Text.Length + 1)) before = s;      // else the box is ahead of what was heard, and this caret belongs to the next change
      Selected?.Invoke(); };
    Box.TextCompositionStarted += (_, _) => composing = true;
    Box.TextCompositionEnded += (_, _) => { composing = false; Heard(); Soon(); };
    Box.Paste += (_, e) => { e.Handled = true; _ = Paste(); };
    Box.PreviewKeyDown += Keys;
    Box.Loaded += (_, _) => { Hook(); if (undressed) { undressed = false; Whole(Selection.At); } else if (rest != null && !going) { going = true; Next(); } };
    Box.ContextFlyoutTidy(() => LookUp?.Invoke(), Spellings);
    AllowDrop = true; Box.AllowDrop = true;
    SizeChanged += (_, _) => Arrange();
  }
  void Hook() {
    if (scroller != null) return;
    scroller = Ui.Find<ScrollViewer>(Box);
    if (scroller == null) return;
    scroller.ViewChanged += (_, _) => { Spell(); Paint(); Moved?.Invoke(); };
    scroller.HorizontalScrollMode = ScrollMode.Disabled;
    scroller.LayoutUpdated += (_, _) => { if (Math.Abs(scroller.ExtentHeight - extent) > 0.5) { extent = scroller.ExtentHeight; Ruled(); Paint(); Moved?.Invoke(); } };
    Arrange();
  }
  double extent;

  // MARK: Text

  static string Clean(string s) => s.Replace("\r\n", "\n").Replace('\r', '\n').Replace('\v', '\n').Replace('\u2028', '\n').Replace('\u2029', '\n');
  string Read() { Box.Document.GetText(TextGetOptions.None, out var t); return (t.EndsWith('\r') ? t[..^1] : t).Replace('\r', '\n').Replace('\v', '\n'); }

  public void Load(string text, bool screenplay, int? caret) {
    var t0 = DateTime.UtcNow; rest = null; late = null; wrong = []; undressed = false;
    this.screenplay = screenplay; styler = new(Spec, screenplay);
    undo.Clear(); redo.Clear(); marks = [];
    Text = Clean(text); quiet = true;
    Box.Document.SetText(TextSetOptions.None, Text.Replace('\n', '\r'));
    Log.Took("SetText", t0); Text = Read(); Unknown(); var at = Math.Clamp(caret ?? Text.Length, 0, Text.Length);
    Whole(at); quiet = false;
    Select(new(at, 0)); Log.Took("Load", t0);
    DispatcherQueue.Later("Page", () => { if (Closed) return; Hook(); Show(Selection.At); Paint(); Spell(); }, true);
  }
  /// Looks at what the box holds now and works out what changed.
  void Heard() {
    if (quiet) return;
    var now = Read(); var was = Text;
    if (now == was) return;
    int a = was.AsSpan().CommonPrefixLength(now), z = 0, room = Math.Min(was.Length, now.Length) - a;
    // Typing the same letter twice looks the same in either place; the caret says which it was.
    var caret = Caret.StartPosition; if (now.Length > was.Length && a > caret - (now.Length - was.Length) && caret - (now.Length - was.Length) >= 0) { a = caret - (now.Length - was.Length); room = Math.Min(was.Length, now.Length) - a; }
    while (z < room && was[^(z + 1)] == now[^(z + 1)]) z++;
    var gone = was[a..(was.Length - z)]; var come = now[a..(now.Length - z)];
    Text = now;
    Remember(a, gone, come, null);
    After(a, gone, come, true); before = Selection;
  }
  // The box takes keys in on its own time and may drop one when its looks are changed at that very moment. So only what really looks different is touched,
  // which in ordinary writing is nothing, and never while another key is already waiting.
  [System.Runtime.InteropServices.LibraryImport("user32")] private static partial uint GetQueueStatus(uint kinds);
  static bool KeysWaiting => (GetQueueStatus(1) >> 16) != 0;
  Microsoft.UI.Dispatching.DispatcherQueueTimer? pause;
  void Soon() {
    if (pause == null) { pause = DispatcherQueue.CreateTimer(); pause.Interval = TimeSpan.FromMilliseconds(60); pause.IsRepeating = false; pause.Tick += (_, _) => { try { Paused(); } catch (Exception e) { Log.Write("Pause", e); } }; }
    pause.Stop(); pause.Start();
  }
  void Paused() {
    if (Closed || composing || late is not { } l) return; if (KeysWaiting) { Soon(); return; }
    late = null; Restyle(styler.Reach(new(l.At, Math.Min(l.Length, Text.Length - l.At)), Text));
  }
  void After(int at, string gone, string come, bool typed = false) {
    Moves(at, gone, come, typed);
    if (rest is { } left) rest = Shift(left, at, gone.Length, come.Length);
    marks = [.. marks.Select(m => m with { Range = Shift(m.Range, at, gone.Length, come.Length) ?? new(at, 0) }).Where(m => m.Range.Length > 0)];
    wrong = [.. wrong.Where(x => at + gone.Length < x.At || at > x.End).Select(x => Shift(x, at, gone.Length, come.Length) ?? default).Where(x => x.Length > 0)]; Spell();
    var r = new Span(at, come.Length); late = late is { } l ? Shift(l, at, gone.Length, come.Length) : null; if (late is { } m) r = new(Math.Min(m.At, at), Math.Max(m.End, r.End) - Math.Min(m.At, at));
    if (come.Length > Turn * 4) { late = null; Whole(at); }
    else if (composing || typed && KeysWaiting) { late = r; Soon(); }
    else { late = null; Restyle(styler.Reach(r, Text)); }
    if (marks.Count > 0 || wrong.Count > 0) Ruled();
    Edited?.Invoke(new(at, come.Length), come.Length - gone.Length);
    if (Focused || Spec.Paper == "typewriter") Center(Selection.At, true);
  }
  Span? late;
  /// Where a range is once `gone` letters at `at` have become `come`. Null when nothing of it is left.
  public static Span? Shift(Span r, int at, int gone, int come) {
    int a = r.At, b = r.End, end = at + gone, d = come - gone;
    if (end <= a && !(gone == 0 && at == b)) return new(a + d, r.Length);
    if (at >= b) return r;
    if (at <= a && end >= b) return null;
    if (at <= a) return new(at + come, b - end);
    return end >= b ? new(a, at - a) : new(a, r.Length + d);
  }

  /// Replaces words as one step that can be undone. For the writer's own clicks only.
  public void Replace(Span r, string with, string name) {
    with = Clean(with); if (r.At < 0 || r.End > Text.Length) return;
    var gone = Text.Substring(r.At, r.Length); if (gone == with) return;
    Remember(r.At, gone, with, name);
    Put(r.At, gone, with); Select(new(r.At + with.Length, 0)); Show(r.At + with.Length);
  }
  void Put(int at, string gone, string come) {
    quiet = true;
    Grip(at, at + gone.Length).SetText(TextSetOptions.None, come.Replace('\n', '\r'));
    Text = string.Concat(Text.AsSpan(0, at), come, Text.AsSpan(at + gone.Length)); quiet = false;
    After(at, gone, come);
  }
  async Task Paste() {
    try {
      var d = Clipboard.GetContent(); if (!d.Contains(StandardDataFormats.Text)) return;
      var t = Clean(await d.GetTextAsync()); var s = Selection;
      Remember(s.At, Text.Substring(s.At, s.Length), t, "Paste"); Put(s.At, Text.Substring(s.At, s.Length), t); Select(new(s.At + t.Length, 0)); Show(s.At + t.Length);
    } catch (Exception e) { Log.Write("Paste", e); }
  }

  // MARK: Undo. Steps are made of what one does without stopping, as in other editors.

  class Step { public int At; public string Gone = "", Come = ""; public Span Before; public DateTime Time; public string? Name; public Action? Undone; }
  readonly Stack<Step> undo = new(), redo = new();
  Span before;
  void Remember(int at, string gone, string come, string? name) {
    redo.Clear();
    if (name == null && undo.TryPeek(out var u) && u.Name == null && (DateTime.UtcNow - u.Time).TotalSeconds < 3) {
      var newWord = come.Length > 0 && !char.IsWhiteSpace(come[0]) && u.Come.Length > 0 && char.IsWhiteSpace(u.Come[^1]);
      if (gone.Length == 0 && at == u.At + u.Come.Length && u.Come.Length < 200 && !(newWord && u.Come.Length > 24)) { u.Come += come; u.Time = DateTime.UtcNow; return; }
      if (come.Length == 0 && u.Come.Length == 0 && at + gone.Length == u.At) { u.Gone = gone + u.Gone; u.At = at; u.Time = DateTime.UtcNow; return; }
    }
    undo.Push(new() { At = at, Gone = gone, Come = come, Before = before, Time = DateTime.UtcNow, Name = name });
  }
  /// Runs when the last step is taken back.
  public void OnUndo(Action f) { if (undo.TryPeek(out var u)) u.Undone = f; }
  public bool CanUndo => undo.Count > 0; public bool CanRedo => redo.Count > 0;
  public void Undo() { if (!undo.TryPop(out var u)) return; Put(u.At, u.Come, u.Gone); Select(u.Before.End <= Text.Length ? u.Before : new(u.At + u.Gone.Length, 0)); Show(Selection.At); redo.Push(u); u.Undone?.Invoke(); }
  public void Redo() { if (!redo.TryPop(out var u)) return; Put(u.At, u.Gone, u.Come); Select(new(u.At + u.Come.Length, 0)); Show(Selection.At); undo.Push(u); }

  void Keys(object _, KeyRoutedEventArgs e) {
    bool Down(VirtualKey k) => InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
    bool ctrl = Down(VirtualKey.Control), shift = Down(VirtualKey.Shift), alt = Down(VirtualKey.Menu);
    if (ctrl && !alt && e.Key == VirtualKey.Z) { if (shift) Redo(); else Undo(); e.Handled = true; }
    else if (ctrl && !alt && e.Key == VirtualKey.Y) { Redo(); e.Handled = true; }
    else if (alt && !ctrl && e.Key == VirtualKey.Back) { Undo(); e.Handled = true; }
  }

  // MARK: Looks

  static float Points(double d) => (float)(d * 0.75);
  public void Dress(TextSpec spec, PageColors colors) {
    Spec = spec; Colors = colors; styler = new(spec, screenplay);
    Box.FontFamily = new(spec.Family); Box.FontSize = spec.Size; Box.Foreground = colors.Ink.Brush;
    foreach (var k in new[] { "TextControlForeground", "TextControlForegroundPointerOver", "TextControlForegroundFocused" }) Box.Resources[k] = colors.Ink.Brush;
    Box.SelectionHighlightColor = colors.Accent.Brush;
    // The box picks its caret and scroll bar for a light or a dark ground; the blue screen is dark in either.
    Box.RequestedTheme = colors.Page.Light < 0.25 ? ElementTheme.Dark : ElementTheme.Light;
    if (!Box.IsLoaded && Text.Length > Turn * 4) { undressed = true; return; }
    var y = scroller?.VerticalOffset; var s = Selection;
    quiet = true;
    var f = Box.Document.GetDefaultCharacterFormat(); f.Size = Points(spec.Size); f.ForegroundColor = colors.Ink.Color; f.Bold = FormatEffect.Off; f.Italic = FormatEffect.Off; Box.Document.SetDefaultCharacterFormat(f);
    var p = Box.Document.GetDefaultParagraphFormat(); p.SetLineSpacing(LineSpacingRule.Exactly, Points(spec.Line)); Box.Document.SetDefaultParagraphFormat(p);
    var t0 = DateTime.UtcNow; Whole(s.At); quiet = false; Log.Took("Dress", t0);
    Select(s); Arrange(); if (y is { } o) scroller!.ChangeView(null, o, null, true);
  }
  Color Paint(Role r) => (r switch { Role.Faint => Colors.Faint, Role.Accent => Colors.Accent, Role.Bright => Colors.Bright, Role.Mark => Colors.Faint, _ => Colors.Ink }).Color;

  /// What of a long piece still has to be styled. A book would hold the window up for seconds, so the part around the caret comes first and the rest follows in turns.
  Span? rest; bool going, undressed; const int Turn = 6000;
  void Whole(int near) {
    var t0 = DateTime.UtcNow; rest = null; var all = new Span(0, Text.Length);
    var was = quiet; quiet = true; Box.Document.BatchDisplayUpdates(); try { Plain(all); } finally { Log.Took("Plain", t0); Box.Document.ApplyDisplayUpdates(); quiet = was; } Log.Took("Shown", t0);
    foreach (var m in marks) Draw(m, true); if (all.Length <= Turn * 4) { Restyle(all); return; }
    var a = Math.Max(0, near - Turn); Restyle(new(a, Math.Min(Text.Length - a, Turn * 2))); if (a > 0) Restyle(new(0, 1));
    Log.Took("Near", t0); rest = all; if (!going) { going = true; Next(); }
  }
  /// The window is closing: nothing may touch the box from here on.
  public bool Closed;
  void Next() => DispatcherQueue.Later("Styling", () => {
    if (Closed) return; if (!Box.IsLoaded) { going = false; return; }      // away from the window it has no width, and every change would take seconds; Loaded goes on with it
    if (rest is not { Length: > 0 } r || r.At >= Text.Length) { rest = null; going = false; Log.Took("Styled", DateTime.UtcNow); return; }
    if (composing) { var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromMilliseconds(200); t.IsRepeating = false; t.Tick += (_, _) => Next(); t.Start(); return; }
    var part = Styler.Paragraphs(Text, new(r.At, Math.Min(Turn, Math.Min(r.Length, Text.Length - r.At)))); var held = Where(new(Selection.At, 0))?.Y; var y = Scroll;
    Restyle(part); rest = r.End > part.End ? new(part.End, r.End - part.End) : null;
    // A chapter heading above takes more room once it is styled; the line one is looking at stays where it is.
    if (held is { } h && h > 0 && h < ActualHeight && part.At < Selection.At && Where(new(Selection.At, 0))?.Y is { } now && Math.Abs(now - h) > 0.5 && y == Scroll) ScrollTo(y + now - h);
    Next();
  }, true);
  /// Ordinary writing, before anything of its own.
  void Plain(Span r) {
    Grip(r.At, r.End + (r.End == Text.Length ? 1 : 0)); var c = gripLetters!;
    c.Name = Family; c.Size = Points(Spec.Size); c.Bold = FormatEffect.Off; c.Italic = FormatEffect.Off; c.ForegroundColor = Paint(Role.Ink); c.Underline = UnderlineType.None; c.BackgroundColor = Microsoft.UI.Colors.Transparent;
    var p = gripParagraph!;
    p.SetLineSpacing(LineSpacingRule.Exactly, Points(Spec.Line)); p.SetIndents(0, 0, 0); p.Alignment = ParagraphAlignment.Left; p.RightToLeft = FormatEffect.Off; p.SpaceBefore = 0; p.SpaceAfter = 0;
    var end = Math.Min(r.End + 1, faces.Count); for (var i = r.At; i < end; i++) { faces[i] = 0; shapes[i] = 0; }
  }
  /// How each letter and its paragraph look in the box now, as places in the two lists of looks; -1 when that is not known. One more than the text, for its end.
  record struct Face(bool Bold, bool Italic, bool Code, Role Role, double Size); record struct Shape(Side Align, double Left, double Right, bool Rtl, bool Top);
  readonly List<Face> allFaces = [new(false, false, false, Role.Ink, 0)]; readonly List<Shape> allShapes = [default]; List<int> faces = [-1], shapes = [-1];
  static int Of<T>(List<T> all, T one) { var i = all.IndexOf(one); if (i < 0) { i = all.Count; all.Add(one); } return i; }
  void Unknown() { faces = [.. Enumerable.Repeat(-1, Text.Length + 1)]; shapes = [.. faces]; }
  /// How some letters look in the box: one of the looks known here, or -1. Only reads.
  int Seen(int at, int n) {
    Peek(at, at + n); var c = lookLetters!; var bold = c.Bold; var italic = c.Italic; var size = c.Size; var color = c.ForegroundColor; var code = c.Name == "Consolas" && Family != "Consolas";      // the box has names of its own for fonts that come with the app
    for (var i = 0; i < allFaces.Count; i++) { var w = allFaces[i]; if (bold == (w.Bold ? FormatEffect.On : FormatEffect.Off) && italic == (w.Italic ? FormatEffect.On : FormatEffect.Off) && Math.Abs(size - Points(w.Size == 0 ? Spec.Size : w.Size)) < 0.3 && color == Paint(w.Role) && code == (w.Code && Family != "Consolas")) return i; }
    return -1;
  }
  void Wear(ITextCharacterFormat x, Face w) { x.Name = w.Code ? "Consolas" : Family; x.Size = Points(w.Size == 0 ? Spec.Size : w.Size); x.Bold = w.Bold ? FormatEffect.On : FormatEffect.Off; x.Italic = w.Italic ? FormatEffect.On : FormatEffect.Off; x.ForegroundColor = Paint(w.Role); }
  /// Follows a change of the text.
  void Moves(int at, string gone, string come, bool typed) {
    int f = typed && come.Length is > 0 and < 40 && !composing ? Seen(at, come.Length) : -1, s = at < shapes.Count ? shapes[at] : -1;
    faces.RemoveRange(at, gone.Length); shapes.RemoveRange(at, gone.Length);
    if (gone.Contains('\n')) { var p = Styler.Around(Text, at); int a = Math.Min(p.At, at), z = Math.Min(shapes.Count, at + (p.End - Math.Min(p.End, at + come.Length)) + 1); if (shapes.GetRange(a, z - a).Distinct().Count() > 1) { for (var i = a; i < z; i++) shapes[i] = -1; s = -1; } }
    faces.InsertRange(at, Enumerable.Repeat(f, come.Length)); shapes.InsertRange(at, Enumerable.Repeat(typed || come.Length < 200 ? s : -1, come.Length));
  }
  void Restyle(Span r) {
    if (faces.Count != Text.Length + 1) { Log.Write("Restyle", new InvalidOperationException($"{faces.Count} looks for {Text.Length} letters")); Unknown(); }
    r = Styler.Paragraphs(Text, new(r.At, Math.Min(r.Length, Text.Length - r.At)));
    // The page's own top is room before the first paragraph, which may just have become the second.
    if (r.At == 0 && r.End < Text.Length) r = new(0, Styler.Around(Text, r.End).End);
    var d = Box.Document; var was = quiet; var begun = false; void Touch() { if (!begun) { begun = true; quiet = true; d.BatchDisplayUpdates(); } }
    try {
      var all = styler.Style(Text, r); if (r.End == Text.Length && Text.EndsWith('\n') && (all.Count == 0 || all[^1].At < Text.Length)) all.Add(new(Text.Length, 0, Side.Natural, 0, 0, all.Count > 0 && all[^1].Rtl, []));
      foreach (var q in all) {
        var end = q.End == Text.Length && (q.Length == 0 || Text[^1] != '\n') ? q.End + 1 : q.End; var shape = Of(allShapes, new(q.Align, q.Left, q.Right, q.Rtl, q.At == 0)); var different = false; for (var i = q.At; i < end && !different; i++) different = shapes[i] != shape;
        if (different) {
          Touch(); Grip(q.At, end); var f = gripParagraph!; f.RightToLeft = q.Rtl ? FormatEffect.On : FormatEffect.Off; f.SetIndents(0, Points(q.Left), Points(q.Right)); f.SpaceBefore = q.At == 0 ? Points(Spec.Top) : 0;
          f.Alignment = q.Align switch { Side.Center => ParagraphAlignment.Center, Side.Right => q.Rtl ? ParagraphAlignment.Left : ParagraphAlignment.Right, _ => ParagraphAlignment.Left }; for (var i = q.At; i < end; i++) shapes[i] = shape;
        }
        var want = new Face[end - q.At]; Array.Fill(want, allFaces[0]);
        foreach (var u in q.Runs) for (var i = Math.Max(0, u.At - q.At); i < Math.Min(want.Length, u.At + u.Length - q.At); i++) { var w = want[i]; want[i] = new(u.Bold ?? w.Bold, u.Italic ?? w.Italic, u.Code || w.Code, u.Role ?? w.Role, u.Size ?? w.Size); }
        if (end > q.End && q.Length > 0) want[^1] = want[^2];      // the end of the text looks like its last letter, and so will the next one
        for (var i = 0; i < want.Length;) {
          var face = Of(allFaces, want[i]); if (faces[q.At + i] == face) { i++; continue; }
          var j = i + 1; while (j < want.Length && want[j] == want[i] && faces[q.At + j] != face) j++;
          Touch(); Grip(q.At + i, q.At + j); Wear(gripLetters!, want[i]);
          // The caret has a look of its own, which the next letter takes; it does not follow by itself.
          if (Caret is { } at && at.StartPosition == at.EndPosition && at.StartPosition > q.At + i && at.StartPosition <= q.At + j) Wear(caretLetters!, want[i]);
          for (; i < j; i++) faces[q.At + i] = face;
        }
      }
    } catch (Exception e) { Log.Write("Restyle", e); } finally { if (begun) { d.ApplyDisplayUpdates(); quiet = was; Log.Took("Touched", DateTime.UtcNow); } }
  }

  // MARK: Spelling. Windows' checker reads what is in sight once the writer pauses; words it does not know get a red line, and nothing is changed.

  List<Span> wrong = []; Microsoft.UI.Dispatching.DispatcherQueueTimer? spelling; int spelt;
  void Spell() {
    if (spelling == null) { spelling = DispatcherQueue.CreateTimer(); spelling.Interval = TimeSpan.FromMilliseconds(700); spelling.IsRepeating = false; spelling.Tick += (_, _) => { try { Look(); } catch (Exception e) { Log.Write("Spelling", e); } }; }
    spelling.Stop(); spelling.Start();
  }
  async void Look() {
    try {
      if (Closed || !Box.IsLoaded || composing) return; int a = At(new(0, 4)), b = At(new(Column, ActualHeight)); var s = Styler.Paragraphs(Text, new(Math.Min(a, b), Math.Abs(b - a))); if (s.Length > 40000) return;
      var parts = new List<Span>(); for (var i = s.At; i < s.End;) { var p = Styler.Around(Text, i); if (p.Length == 0) break; parts.Add(p); i = p.End; }
      var text = Text; var n = ++spelt; var language = Speller.Language; var found = await Task.Run(() => parts.SelectMany(p => Speller.Check(text.Substring(p.At, p.Length), language).Select(x => new Span(p.At + x.At, x.Length))).ToList());
      if (Closed || n != spelt || Text != text) return; var caret = Selection; found.RemoveAll(x => caret.Length == 0 && x.End == caret.At);      // still being typed
      if (!found.SequenceEqual(wrong)) { wrong = found; Ruled(); }
    } catch (Exception e) { Log.Write("Spelling", e); }
  }
  int At(Point p) { try { return Math.Clamp(Under(p), 0, Text.Length); } catch { return Selection.At; } }
  /// What the menu offers for the word one has clicked on.
  List<(string Label, Action Run)> Spellings() {
    var s = Selection; if (wrong.FirstOrDefault(x => x.At <= s.At && s.End <= x.End) is not { Length: > 0 } r) return []; var word = Text.Substring(r.At, r.Length); var language = Speller.Language;
    void Fine(bool forGood) { Speller.Accept(word, language, forGood); Look(); }
    return [.. Speller.Suggest(word, language).Select(w => (w, (Action)(() => { if (r.End <= Text.Length && Text.Substring(r.At, r.Length) == word) Replace(r, w, "Spelling"); }))), ("Add to Dictionary", () => Fine(true)), ("Ignore", () => Fine(false))];
  }

  string Family => Spec.Family.Split(',')[0].Trim();

  // MARK: Marks on the writer's words

  List<Mark> marks = [];
  public IReadOnlyList<Mark> Marks {
    get => marks;
    set {
      if (marks.SequenceEqual(value)) return;
      if (!marks.Concat(value).Any(m => m.Highlight)) { marks = [.. value]; Ruled(); return; }
      quiet = true; Box.Document.BatchDisplayUpdates();
      foreach (var m in marks.Except(value)) Draw(m, false);
      marks = [.. value]; foreach (var m in marks) Draw(m, true);
      Box.Document.ApplyDisplayUpdates(); quiet = false; Ruled();
    }
  }
  string? opened; public string? Opened { get => opened; set { opened = value; Ruled(); } }
  List<(Shape2 Line, double X, double Y)> ruled = []; bool ruling;
  /// Works out again where the pencil lines go, once things have come to rest.
  void Ruled() { if (ruling) return; ruling = true; DispatcherQueue.Later("Pencil", () => { ruling = false; if (!Closed) Rule(); }, true); }
  void Rule() {
    pencil.Children.Clear(); ruled = []; if (!Box.IsLoaded || scroller == null) return;
    foreach (var m in marks.Where(m => !m.Highlight && m.Range.End <= Text.Length)) { var open = opened == m.Id; Under(m.Range, w => new Rectangle { Width = w, Height = open ? 2 : 1, Fill = open ? m.Color.Brush : m.Color.Faded(0.4) }); }
    var red = (Colors.Page.Light < 0.25 ? Rgb.Hex(0xFF8A80) : Rgb.Hex(0xC42B1C)).Brush;
    foreach (var x in wrong.Where(x => x.End <= Text.Length)) Under(x, w => { var l = new Polyline { Stroke = red, StrokeThickness = 1 }; for (var i = 0; i * 2 <= w; i++) l.Points.Add(new(i * 2, i % 2 * 2)); return l; });
    Follow();
  }
  /// A line under some words, one piece for each line of the page they are on.
  void Under(Span r, Func<double, Shape2> make) {
    for (int at = r.At, end = r.End, n = 0; at < end && n < 60; n++) {
      if (Where(new(at, 0)) is not { } a) break;
      // The last letter on the same line, by halves.
      int lo = at, hi = end; while (lo < hi) { var mid = (lo + hi + 1) / 2; if (Where(new(mid, 0)) is { } q && Math.Abs(q.Y - a.Y) < 2) lo = mid; else hi = mid - 1; }
      var stop = lo; while (stop > at && char.IsWhiteSpace(Text[stop - 1])) stop--;
      if (stop > at && Where(new(stop, 0)) is { } z && z.X - a.X > 1) { var l = make(z.X - a.X); ruled.Add((l, a.X, a.Y + Scroll + Spec.Line * 0.80 + 3)); pencil.Children.Add(l); }
      at = Math.Max(lo, at) + 1;
    }
  }
  void Follow() { foreach (var (l, x, y) in ruled) { Canvas.SetLeft(l, x); Canvas.SetTop(l, y - Scroll); } }
  void Draw(Mark m, bool on) {
    if (!m.Highlight || m.Range.End > Text.Length) return;
    var r = on ? m.Range : Styler.Paragraphs(Text, m.Range); Grip(r.At, r.End); var c = gripLetters!;      // letters typed at its edge took the colour along
    c.BackgroundColor = on ? Colors.Page.Mix(m.Color, 0.25).Color : Microsoft.UI.Colors.Transparent;
  }

  // MARK: Places

  // The box keeps a list of every range handed out and walks it at each change. .NET lets go of a used range on another thread, at any moment,
  // and Windows ends the app when that happens during such a walk. So there are only these few, kept as long as the box, and moved to where they are needed.
  ITextRange? grip, look; ITextSelection? caret; ITextCharacterFormat? gripLetters, lookLetters, caretLetters; ITextParagraphFormat? gripParagraph;
  /// For changing: some words, whose looks are then in gripLetters and gripParagraph.
  ITextRange Grip(int a, int b) { if (grip == null) { grip = Box.Document.GetRange(0, 0); gripLetters = grip.CharacterFormat; gripParagraph = grip.ParagraphFormat; } grip.SetRange(a, b); return grip; }
  /// For reading only, so that it never takes away what is being changed.
  ITextRange Peek(int a, int b) { if (look == null) { look = Box.Document.GetRange(0, 0); lookLetters = look.CharacterFormat; } look.SetRange(a, b); return look; }
  int Under(Point p) { var l = Peek(0, 0); l.SetPoint(p, PointOptions.ClientCoordinates, false); return l.StartPosition; }
  ITextSelection Caret { get { if (caret == null) { caret = Box.Document.Selection; caretLetters = caret.CharacterFormat; } return caret; } }

  public Span Selection { get { var s = Caret; int a = Math.Min(s.StartPosition, Text.Length), b = Math.Min(s.EndPosition, Text.Length); return new(a, b - a); } }
  public void Select(Span r) { Caret.SetRange(r.At, r.End); before = r; }
  /// The box around some words, in this view. Null when they cannot be seen. The text box counts from its own words, inside the room left at the sides.
  public Rect? Where(Span r) {
    try { Peek(r.At, Math.Max(r.End, r.At)).GetRect(PointOptions.ClientCoordinates, out var q, out _); return Double(q) ? new Rect(q.X + Left, q.Y, q.Width, q.Height) : null; } catch { return null; }
    static bool Double(Rect q) => !double.IsNaN(q.X) && !double.IsInfinity(q.Y);
  }
  /// Where the line at a place begins. The box of the very first line starts at the top of the sheet, with the room above the words in it.
  public double? LineTop(int at) => Where(new(at, 0)) is not { } r ? null : r.Y + Scroll < Spec.Top / 2 ? r.Y + Spec.Top : r.Y;
  public double Scroll => scroller?.VerticalOffset ?? 0;
  public void ScrollTo(double y) => scroller?.ChangeView(null, y, null, true);
  public void Show(int at) { try { Peek(at, at).ScrollIntoView(PointOptions.None); } catch { } }
  public void Center(int at, bool still = false) {
    if (scroller == null || Where(new(at, 0)) is not { } r) { Show(at); return; }
    var y = scroller.VerticalOffset + r.Y - ActualHeight * 0.45;
    if (Math.Abs(y - scroller.VerticalOffset) > 4) scroller.ChangeView(null, Math.Max(0, y), null, still && Math.Abs(y - scroller.VerticalOffset) < Spec.Line * 2);
  }
  public double Left { get; private set; } public double Column { get; private set; }
  public double SheetLeft => Left - (narrow ? 24 : Spec.Left); public double SheetRight => Left + Column + (narrow ? 24 : Spec.Right);
  bool narrow;
  /// How much of the bottom belongs to what floats there.
  public double Foot = 132;
  /// Lifts the last line clear of what floats at the bottom, if it is down there.
  public void ShowEnd() { if (scroller != null && Where(new(Text.Length, 0)) is { } r && r.Y < ActualHeight && r.Y + Spec.Line > ActualHeight - 124) scroller.ChangeView(null, scroller.VerticalOffset + r.Y + Spec.Line - ActualHeight + 124, null, true); }

  void Arrange() {
    if (ActualWidth < 1) return;
    double side = 40, w = ActualWidth - side * 2;
    narrow = w < Spec.Left + Spec.Right + 320;
    var pads = narrow ? 48 : Spec.Left + Spec.Right;
    Column = Math.Max(160, Math.Min(Spec.Column, w - pads));
    Left = Math.Round((ActualWidth - Column - pads) / 2 + (narrow ? 24 : Spec.Left));
    var foot = Focused || Spec.Paper == "typewriter" ? Math.Max(Foot, ActualHeight * 0.42) : Foot;
    var p = new Thickness(Left, 0, Math.Max(0, ActualWidth - Left - Column), foot);
    if (Box.Padding != p) Box.Padding = p;
    paper.Clip = new RectangleGeometry { Rect = new(0, 0, ActualWidth, ActualHeight) }; pencil.Clip = new RectangleGeometry { Rect = new(0, 0, ActualWidth, ActualHeight) };
    Settle(); if (settling) return; settling = true;
    // The text box breaks its lines anew only in the layout that follows, and a short text does not change its height by that, so nothing else would tell.
    DispatcherQueue.Later("Settle", () => { settling = false; if (!Closed && Box.IsLoaded) Settle(); }, true);
  }
  bool settling; void Settle() { Ruled(); Paint(); Moved?.Invoke(); }
  /// The sheet behind the words, moved along as they scroll.
  void Paint() {
    if (ActualWidth < 1) return; Follow();
    double y = -Scroll, top = 12, line = Spec.Line, a = SheetLeft, b = SheetRight, bottom = Math.Max(ActualHeight + 40, y + extent + Spec.Bottom);
    void Put(FrameworkElement e, double x, double at, double w, double h) { Canvas.SetLeft(e, x); Canvas.SetTop(e, at); e.Width = Math.Max(0, w); e.Height = Math.Max(0, h); }
    var t = Math.Max(-40, y + top);
    Put(sheet, a, t, b - a, bottom - t);
    sheet.Fill = Colors.Page.Brush; sheet.Stroke = Spec.Paper == "onebit" ? Colors.Ink.Brush : Rgb.Black.Faded(0.10); sheet.StrokeThickness = Spec.Paper == "bluescreen" ? 0 : 1;
    sheet.RadiusX = sheet.RadiusY = Spec.Paper switch { "bluescreen" => 12, "exercisebook" => 6, "onebit" => 0, _ => 4 };
    Put(shade, a + 1, t + 3, b - a - 2, bottom - t); shade.RadiusX = shade.RadiusY = 6; shade.Fill = Rgb.Black.Faded(Spec.Paper == "onebit" ? 0 : 0.05); 
    var ruled = Spec.Paper == "exercisebook"; margin.Visibility = lines.Visibility = ruled ? Visibility.Visible : Visibility.Collapsed;
    if (!ruled) return;
    Put(margin, a + 64, t, 1.5, bottom - t); margin.Fill = Colors.Margin.Brush;
    var n = (int)(ActualHeight / line) + 3; while (lines.Children.Count < n) lines.Children.Add(new Rectangle());
    // A line stands just under the feet of the letters.
    double zero = y + Spec.Top + line * 0.80, from = zero + Math.Ceiling(Math.Max(0, -zero) / line) * line;
    for (var i = 0; i < lines.Children.Count; i++) { var l = (Rectangle)lines.Children[i]; Put(l, a, Math.Round(from + i * line), b - a, 1); l.Fill = Colors.Rule.Brush; l.Visibility = i < n ? Visibility.Visible : Visibility.Collapsed; }
  }
}
