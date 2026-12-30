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

namespace AndThen;

record Mark(string Id, Span Range, Rgb Color, bool Highlight = false);

/// The page and the writer's text on it. The text box is Windows' own, so typing, input methods, spelling and screen readers work as everywhere;
/// the sheet, its lines and its margin are drawn behind it. It never completes, predicts or rewrites.
partial class Draft : Grid {
  public readonly RichEditBox Box = new();
  readonly Canvas paper = new() { IsHitTestVisible = false }, lines = new() { IsHitTestVisible = false };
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
    Children.Add(paper); Children.Add(Box); Children.Add(Over);
    foreach (var e in new UIElement[] { shade, sheet, lines, margin }) paper.Children.Add(e);
    AutomationProperties.SetAutomationId(Box, "draft"); AutomationProperties.SetName(Box, "Draft");
    Box.AcceptsReturn = true; Box.TextWrapping = TextWrapping.Wrap; Box.BorderThickness = new(0); Box.CornerRadius = new(0);
    Box.IsTextPredictionEnabled = false; Box.IsSpellCheckEnabled = way != "nospell"; Box.ClipboardCopyFormat = RichEditClipboardFormat.PlainText;
    Box.DisabledFormattingAccelerators = DisabledFormattingAccelerators.All; Box.SelectionFlyout = null; Box.IsTabStop = true; Box.UseSystemFocusVisuals = false;
    Box.HorizontalAlignment = HorizontalAlignment.Stretch; Box.VerticalAlignment = VerticalAlignment.Stretch;
    var clear = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
    foreach (var k in new[] { "TextControlBackground", "TextControlBackgroundPointerOver", "TextControlBackgroundFocused", "TextControlBackgroundDisabled", "TextControlBorderBrush", "TextControlBorderBrushPointerOver", "TextControlBorderBrushFocused", "TextControlElevationBorderBrush", "TextControlElevationBorderFocusedBrush" }) Box.Resources[k] = clear;
    Box.Resources["TextControlBorderThemeThickness"] = new Thickness(0); Box.Resources["TextControlBorderThemeThicknessFocused"] = new Thickness(0);
    Box.Document.UndoLimit = 0;                       // its own history would also remember every change of colour; see Undo below
    Box.TextChanged += (_, _) => Heard();
    Box.SelectionChanged += (_, _) => { if (quiet) return; var s = Selection; if (Box.Document.GetRange(0, int.MaxValue).EndPosition is var n && (n == Text.Length || n == Text.Length + 1)) before = s;      // else the box is ahead of what was heard, and this caret belongs to the next change
      Selected?.Invoke(); };
    Box.TextCompositionStarted += (_, _) => composing = true;
    Box.TextCompositionEnded += (_, _) => { composing = false; Heard(); Soon(); };
    Box.Paste += (_, e) => { e.Handled = true; _ = Paste(); };
    Box.PreviewKeyDown += Keys;
    Box.Loaded += (_, _) => { Hook(); if (undressed) { undressed = false; Whole(Selection.At); } else if (rest != null && !going) { going = true; Next(); } };
    Box.ContextFlyoutTidy(() => LookUp?.Invoke());
    AllowDrop = true; Box.AllowDrop = true;
    SizeChanged += (_, _) => Arrange();
  }
  void Hook() {
    if (scroller != null) return;
    scroller = Ui.Find<ScrollViewer>(Box);
    if (scroller == null) return;
    scroller.ViewChanged += (_, _) => { Paint(); Moved?.Invoke(); };
    scroller.HorizontalScrollMode = ScrollMode.Disabled;
    scroller.LayoutUpdated += (_, _) => { if (Math.Abs(scroller.ExtentHeight - extent) > 0.5) { extent = scroller.ExtentHeight; Paint(); Moved?.Invoke(); } };
    Arrange();
  }
  double extent;

  // MARK: Text

  static string Clean(string s) => s.Replace("\r\n", "\n").Replace('\r', '\n').Replace('\v', '\n').Replace('\u2028', '\n').Replace('\u2029', '\n');
  string Read() { Box.Document.GetText(TextGetOptions.None, out var t); return (t.EndsWith('\r') ? t[..^1] : t).Replace('\r', '\n').Replace('\v', '\n'); }

  public void Load(string text, bool screenplay, int? caret) {
    var t0 = DateTime.UtcNow; rest = null; late = null; swaps.Clear(); undressed = false;
    this.screenplay = screenplay; styler = new(Spec, screenplay);
    undo.Clear(); redo.Clear(); marks = [];
    Text = Clean(text); quiet = true;
    Box.Document.SetText(TextSetOptions.None, Text.Replace('\n', '\r'));
    Log.Took("SetText", t0); Text = Read(); var at = Math.Clamp(caret ?? Text.Length, 0, Text.Length);
    Whole(at); quiet = false;
    Select(new(at, 0)); Log.Took("Load", t0);
    DispatcherQueue.Later("Page", () => { if (Closed) return; Hook(); Show(Selection.At); Paint(); }, true);
  }
  /// Looks at what the box holds now and works out what changed.
  void Heard() {
    if (quiet) return;
    var now = Read(); var was = Text;
    if (now == was) return;
    var swap = composing || before.Length > 0 || (DateTime.UtcNow - struck).TotalMilliseconds > 1500 ? null : OwnWord(was, now, before.At, Math.Min(Box.Document.Selection.StartPosition, now.Length));
    int a = was.AsSpan().CommonPrefixLength(now), z = 0, room = Math.Min(was.Length, now.Length) - a;
    // Typing the same letter twice looks the same in either place; the caret says which it was.
    var caret = Box.Document.Selection.StartPosition; if (now.Length > was.Length && a > caret - (now.Length - was.Length) && caret - (now.Length - was.Length) >= 0) { a = caret - (now.Length - was.Length); room = Math.Min(was.Length, now.Length) - a; }
    while (z < room && was[^(z + 1)] == now[^(z + 1)]) z++;
    var gone = was[a..(was.Length - z)]; var come = now[a..(now.Length - z)];
    Text = now;
    Remember(a, gone, come, null);
    After(a, gone, come, true); before = Selection;
    if (swap is { } x) { swaps.Add(x); Soon(); }
  }
  /// Windows may swap a word it takes for a mistake once it is followed by a space, such as a British spelling. Nobody asked for that here, so the
  /// writer's own word goes back in the next pause. A spelling chosen from the menu is the writer's own act and stays.
  /// `at` is where the caret was in `was`, `come` where it is in `now`. Null when nothing was swapped, or when it cannot be told apart from what was typed.
  public static (Span Range, string Theirs, string Own)? OwnWord(string was, string now, int at, int come) {
    static bool Letter(char c) => char.IsLetterOrDigit(c) || c is '\'' or '’';
    if (at > was.Length || come > now.Length || !was.AsSpan(at).SequenceEqual(now.AsSpan(come))) return null;          // something after the caret changed too
    int first = was.AsSpan(0, at).CommonPrefixLength(now.AsSpan(0, come)); if (first >= at) return null;          // only typed
    int start = first; while (start > 0 && Letter(was[start - 1])) start--;
    int end = first; while (end < at && Letter(was[end])) end++;
    int stop = start; while (stop < come && Letter(now[stop])) stop++;
    if (start == end || stop <= start) return null;
    var own = was[start..end]; var theirs = now[start..stop]; var tail = now[stop..come]; var had = was[end..at];
    if (theirs == own || tail == "" || !tail.StartsWith(had, StringComparison.Ordinal)) return null;
    if (had == "" && tail.Any(Letter) && own.StartsWith(theirs, StringComparison.Ordinal)) return null;          // one word made two
    return (new(start, theirs.Length), theirs, own);
  }
  /// The box takes keys in on its own time, and may drop one when its text or looks are changed at that moment. So nothing is touched while one types; this runs in the first short pause.
  readonly List<(Span Range, string Theirs, string Own)> swaps = [];
  Microsoft.UI.Dispatching.DispatcherQueueTimer? pause;
  static readonly string way = Environment.GetEnvironmentVariable("ANDTHEN_TRY") ?? "";
  static readonly int rest1 = int.TryParse(way, out var w) ? w : 300;
  void Soon() {
    if (way == "now") { Paused(); return; } if (way == "never") return;
    if (pause == null) { pause = DispatcherQueue.CreateTimer(); pause.Interval = TimeSpan.FromMilliseconds(rest1); pause.IsRepeating = false; pause.Tick += (_, _) => { try { Paused(); } catch (Exception e) { Log.Write("Pause", e); } }; }
    pause.Stop(); pause.Start();
  }
  void Paused() {
    if (Closed || composing) return;
    foreach (var x in swaps.ToList()) {
      if (x.Range.End > Text.Length || Text.Substring(x.Range.At, x.Range.Length) != x.Theirs) continue;
      var s = Selection; if (s.At < x.Range.End) continue;
      swaps.Remove(x); Remember(x.Range.At, x.Theirs, x.Own, "Own word"); undo.Peek().Silent = true;
      var by = x.Own.Length - x.Theirs.Length; Put(x.Range.At, x.Theirs, x.Own); Select(new(s.At + by, s.Length));
    }
    swaps.Clear();
    if (late is { } l) { late = null; Restyle(styler.Reach(new(l.At, Math.Min(l.Length, Text.Length - l.At)), Text), true); }
  }
  DateTime struck = DateTime.MinValue;
  void After(int at, string gone, string come, bool typed = false) {
    if (rest is { } left) rest = Shift(left, at, gone.Length, come.Length);
    marks = [.. marks.Select(m => m with { Range = Shift(m.Range, at, gone.Length, come.Length) ?? new(at, 0) }).Where(m => m.Range.Length > 0)];
    var r = new Span(at, come.Length);
    late = late is { } l ? Shift(l, at, gone.Length, come.Length) : null; for (var i = swaps.Count; i-- > 0;) if (Shift(swaps[i].Range, at, gone.Length, come.Length) is { } x) swaps[i] = swaps[i] with { Range = x }; else swaps.RemoveAt(i);
    if (composing || typed && !Simple(at, gone, come)) { late = late is { } m ? new(Math.Min(m.At, at), Math.Max(m.End, r.End) - Math.Min(m.At, at)) : r; Soon(); }
    else if (typed) { }
    else if (come.Length > Turn * 4) Whole(at);
    else if (!Simple(at, gone, come)) Restyle(styler.Reach(r, Text), true);
    Edited?.Invoke(r, come.Length - gone.Length);
    if (Focused || Spec.Paper == "typewriter") Center(Selection.At, true);
  }
  Span? late;
  /// Ordinary letters in an ordinary paragraph already look as they should.
  bool Simple(int at, string gone, string come) {
    if (screenplay || gone.Contains('\n') || come.Contains('\n') || come.Length > 40) return false;
    var p = Styler.Around(Text, at); if (p.At == 0) return false;
    var one = styler.Style(Text, p); if (one.Count != 1 || !one[0].Plain) return false;
    return plainBefore.Contains(p.At) || plainBefore.Add(p.At) && false;
  }
  readonly HashSet<int> plainBefore = [];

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
    Box.Document.GetRange(at, at + gone.Length).SetText(TextSetOptions.None, come.Replace('\n', '\r'));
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

  class Step { public int At; public string Gone = "", Come = ""; public Span Before; public DateTime Time; public string? Name; public Action? Undone; public bool Silent; }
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
  public void Undo() { if (!undo.TryPop(out var u)) return; Put(u.At, u.Come, u.Gone); Select(u.Before.End <= Text.Length ? u.Before : new(u.At + u.Gone.Length, 0)); Show(Selection.At); redo.Push(u); u.Undone?.Invoke(); if (u.Silent) Undo(); }
  public void Redo() { if (!redo.TryPop(out var u)) return; Put(u.At, u.Gone, u.Come); Select(new(u.At + u.Come.Length, 0)); Show(Selection.At); undo.Push(u); if (redo.TryPeek(out var next) && next.Silent) Redo(); }

  void Keys(object _, KeyRoutedEventArgs e) {
    bool Down(VirtualKey k) => InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
    bool ctrl = Down(VirtualKey.Control), shift = Down(VirtualKey.Shift), alt = Down(VirtualKey.Menu);
    if (!ctrl && !alt && e.Key is not (VirtualKey.Back or VirtualKey.Delete or VirtualKey.Shift)) struck = DateTime.UtcNow; else if (e.Key != VirtualKey.Shift) struck = DateTime.MinValue;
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
    if (all.Length <= Turn * 4) { Restyle(all); return; }
    plainBefore.Clear(); quiet = true; Box.Document.BatchDisplayUpdates(); try { Plain(all); } finally { Log.Took("Plain", t0); Box.Document.ApplyDisplayUpdates(); } Log.Took("Shown", t0);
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
    var whole = Box.Document.GetRange(r.At, r.End + (r.End == Text.Length ? 1 : 0)); var c = whole.CharacterFormat;
    c.Name = Family; c.Size = Points(Spec.Size); c.Bold = FormatEffect.Off; c.Italic = FormatEffect.Off; c.ForegroundColor = Paint(Role.Ink); c.Underline = UnderlineType.None; c.BackgroundColor = Microsoft.UI.Colors.Transparent;
    var p = whole.ParagraphFormat;
    p.SetLineSpacing(LineSpacingRule.Exactly, Points(Spec.Line)); p.SetIndents(0, 0, 0); p.Alignment = ParagraphAlignment.Left; p.RightToLeft = FormatEffect.Off; p.SpaceBefore = 0; p.SpaceAfter = 0;
  }
  void Restyle(Span r, bool next = false) {
    if (r.At == 0) plainBefore.Clear(); else plainBefore.RemoveWhere(x => x >= r.At);
    var d = Box.Document; var was = quiet; quiet = true;
    d.BatchDisplayUpdates();
    try {
      r = Styler.Paragraphs(Text, new(r.At, Math.Min(r.Length, Text.Length - r.At)));
      // The page's own top is room before the first paragraph, which may just have become the second.
      if (next && r.At == 0 && r.End < Text.Length) r = new(0, Styler.Around(Text, r.End).End);
      var all = styler.Style(Text, r);
      Plain(r);
      foreach (var q in all) {
        if (!q.Plain) {
          var f = d.GetRange(q.At, Math.Max(q.At + q.Length, q.At + 1)).ParagraphFormat;
          if (q.Rtl) f.RightToLeft = FormatEffect.On;
          if (q.Left != 0 || q.Right != 0) f.SetIndents(0, Points(q.Left), Points(q.Right));
          if (q.Align != Side.Natural) f.Alignment = q.Align == Side.Center ? ParagraphAlignment.Center : q.Rtl ? ParagraphAlignment.Left : ParagraphAlignment.Right;
          foreach (var u in q.Runs) {
            var x = d.GetRange(u.At, u.At + u.Length).CharacterFormat;
            if (u.Code) x.Name = "Consolas";
            if (u.Bold == true) x.Bold = FormatEffect.On;
            if (u.Italic == true) x.Italic = FormatEffect.On;
            if (u.Size is { } z) x.Size = Points(z);
            if (u.Role is { } o) x.ForegroundColor = Paint(o);
          }
        }
        if (q.At == 0) d.GetRange(0, 1).ParagraphFormat.SpaceBefore = Points(Spec.Top);
      }
      foreach (var m in marks) if (m.Range.At < r.End && m.Range.End > r.At) Draw(m, true);
    } catch (Exception e) { Log.Write("Restyle", e); } finally { d.ApplyDisplayUpdates(); quiet = was; }
  }
  string Family => Spec.Family.Split(',')[0].Trim();

  // MARK: Marks on the writer's words

  List<Mark> marks = [];
  public IReadOnlyList<Mark> Marks {
    get => marks;
    set {
      if (marks.SequenceEqual(value)) return;
      quiet = true; Box.Document.BatchDisplayUpdates();
      foreach (var m in marks.Except(value)) Draw(m, false);
      marks = [.. value]; foreach (var m in marks) Draw(m, true);
      Box.Document.ApplyDisplayUpdates(); quiet = false;
    }
  }
  void Draw(Mark m, bool on) {
    if (m.Range.End > Text.Length) return;
    var c = Box.Document.GetRange(m.Range.At, m.Range.End).CharacterFormat;
    if (m.Highlight) c.BackgroundColor = on ? Colors.Page.Mix(m.Color, 0.25).Color : Microsoft.UI.Colors.Transparent;
    else c.Underline = on ? UnderlineType.Thick : UnderlineType.None;
  }

  // MARK: Places

  public Span Selection { get { var s = Box.Document.Selection; int a = Math.Min(s.StartPosition, Text.Length), b = Math.Min(s.EndPosition, Text.Length); return new(a, b - a); } }
  public void Select(Span r) { Box.Document.Selection.SetRange(r.At, r.End); before = r; }
  /// The box around some words, in this view. Null when they cannot be seen.
  public Rect? Where(Span r) {
    try { Box.Document.GetRange(r.At, Math.Max(r.End, r.At)).GetRect(PointOptions.ClientCoordinates, out var q, out _); return Double(q) ? new Rect(q.X, q.Y, q.Width, q.Height) : null; } catch { return null; }
    static bool Double(Rect q) => !double.IsNaN(q.X) && !double.IsInfinity(q.Y);
  }
  public double Scroll => scroller?.VerticalOffset ?? 0;
  public void ScrollTo(double y) => scroller?.ChangeView(null, y, null, true);
  public void Show(int at) { try { Box.Document.GetRange(at, at).ScrollIntoView(PointOptions.None); } catch { } }
  public void Center(int at, bool still = false) {
    if (scroller == null || Where(new(at, 0)) is not { } r) { Show(at); return; }
    var y = scroller.VerticalOffset + r.Y - ActualHeight * 0.45;
    if (Math.Abs(y - scroller.VerticalOffset) > 4) scroller.ChangeView(null, Math.Max(0, y), null, still && Math.Abs(y - scroller.VerticalOffset) < Spec.Line * 2);
  }
  public double Left { get; private set; } public double Column { get; private set; }
  public double SheetLeft => Left - (narrow ? 24 : Spec.Left); public double SheetRight => Left + Column + (narrow ? 24 : Spec.Right);
  bool narrow;
  /// How much of the bottom belongs to what floats there.
  public double Foot = 76;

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
    paper.Clip = new RectangleGeometry { Rect = new(0, 0, ActualWidth, ActualHeight) };
    Paint(); Moved?.Invoke();
  }
  /// The sheet behind the words, moved along as they scroll.
  void Paint() {
    if (ActualWidth < 1) return;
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
