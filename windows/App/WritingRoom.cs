using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.System;

namespace AndThen;

/// The room one writes in: a page, what stands beside it, and controls that step back while words arrive.
partial class WritingRoom : Grid {
  readonly MainWindow w; readonly Model m; readonly Grid page = new(), side = new();
  readonly StackPanel foot = new() { Spacing = 8, VerticalAlignment = VerticalAlignment.Bottom, HorizontalAlignment = HorizontalAlignment.Center, Margin = new(12, 0, 12, 6) };
  readonly Grid needs = new(), bar = new() { HorizontalAlignment = HorizontalAlignment.Center, MinHeight = 44 }, last = new() { Height = 24 }, find = new() { VerticalAlignment = VerticalAlignment.Top, HorizontalAlignment = HorizontalAlignment.Center, Margin = new(0, 8, 0, 0) };
  readonly TextBlock aside = new() { IsHitTestVisible = false, TextWrapping = TextWrapping.Wrap, MaxLines = 2, TextTrimming = TextTrimming.WordEllipsis };
  readonly TextBlock status = new() { HorizontalAlignment = HorizontalAlignment.Center, FontSize = 12 };
  FrameworkElement? card; string? cardFor; readonly List<(string Id, FrameworkElement View)> marks = [];
  readonly Border statusPill; readonly Strip strip; readonly StoryPanel story; readonly Stickies stickies; readonly VoiceList voices; bool left;

  public WritingRoom(MainWindow w) {
    this.w = w; m = w.Model; strip = new(m); story = new(m); stickies = new(m); voices = new(m); statusPill = Pill(status);
    ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); ColumnDefinitions.Add(new() { Width = GridLength.Auto });
    Children.Add(page.At(0, 0)); Children.Add(side.At(0, 1));
    page.Children.Add(m.Draft); page.Children.Add(stickies); page.Children.Add(foot); page.Children.Add(find);
    foreach (var e in new[] { needs, bar, last }) foot.Children.Add(e);
    m.Draft.Over.Children.Clear(); m.Draft.Over.Children.Add(aside);
    m.Draft.Moved += Moved; m.Draft.Selected += Selected; m.Draft.Edited += Typed; page.SizeChanged += Sized;
    AutomationProperties.SetLiveSetting(last, AutomationLiveSetting.Polite);
    Loaded += (_, _) => m.FocusText();
    KeyDown += (_, e) => { if (e.Key == VirtualKey.F6) { Around(); e.Handled = true; } };
    m.Draft.Box.PreviewKeyDown += Six;
  }
  /// The page is one and the same for as long as the window lives, so it is taken along.
  public void Leave() { left = true; m.Draft.Moved -= Moved; m.Draft.Selected -= Selected; m.Draft.Edited -= Typed; page.SizeChanged -= Sized; m.Draft.Box.PreviewKeyDown -= Six; m.Draft.Over.Children.Clear(); page.Children.Clear(); }
  void Six(object _, KeyRoutedEventArgs e) { if (e.Key == VirtualKey.F6) { Around(); e.Handled = true; } }
  void Sized(object _, SizeChangedEventArgs e) { Bar(); Moved(); }
  void Typed(Span _, int __) => Moved();

  /// F6 goes from the page to the card, the bar below, the side, and back.
  void Around() {
    var stops = new List<UIElement> { m.Draft.Box }; if (card != null) stops.Add(card); if (bar.Children.Count > 0) stops.Add(bar); if (side.Children.Count > 0) stops.Add(side);
    var now = FocusManager.GetFocusedElement(XamlRoot) as DependencyObject; int at = -1;
    for (var x = now; x != null && at < 0; x = VisualTreeHelper.GetParent(x)) at = stops.FindIndex(s => s == x);
    for (var i = 1; i <= stops.Count; i++) { var s = stops[(at + i + stops.Count) % stops.Count]; if (s == m.Draft.Box) { m.Draft.Box.Focus(FocusState.Keyboard); return; } if (FocusManager.FindFirstFocusableElement(s) is Control c && c.Focus(FocusState.Keyboard)) return; }
  }

  public void Show(Part p) {
    if (left) return;
    switch (p) {
      case Part.Page: Side(); Foot(); Notes(); stickies.Show(); CardOrWord(true); break;
      case Part.Card or Part.Word: CardOrWord(false); break;
      case Part.Voice: stickies.Show(); if (m.SideShown("voice")) voices.Show(); break;
      case Part.VoicePlaces: stickies.Place(); break;
      case Part.Played: stickies.Follow(); voices.Follow(); break;
      case Part.Bar: Bar(); stickies.Show(); Needs(); Foot(); break;
      case Part.Foot: Foot(); break;
      case Part.Notes: Notes(); break;
      case Part.Side: Side(); break;
      case Part.Story: if (m.SideShown("story")) story.Show(); break;
      case Part.Strip: if (m.SideShown("strip")) strip.Show(); break;
      case Part.Find: FindBar(); break;
    }
  }

  // MARK: Following the page

  void Selected() { Status(); if (m.SideShown("strip")) strip.Follow(); }
  void Moved() {
    if (left) return; Place(); Aside(); Status(); stickies.Place();
    foreach (var (id, v) in marks) {
      if (m.Draft.Marks.FirstOrDefault(x => x.Id == id) is not { } k || m.Draft.Where(new(k.Range.At, 0)) is not { } r) { v.Visibility = Visibility.Collapsed; continue; }
      v.Visibility = r.Y > -30 && r.Y < m.Draft.ActualHeight ? Visibility.Visible : Visibility.Collapsed;
      if (v.Tag is "pointer") { Canvas.SetLeft(v, m.Draft.Left); Canvas.SetTop(v, r.Y - 30); } else { Canvas.SetLeft(v, Math.Max(0, m.Draft.Left - 44)); Canvas.SetTop(v, r.Y + r.Height / 2 - 14); }
    }
  }
  void Aside() {
    var d = m.Draft; string? t = m.Prefs.Step == Beginning.Question && d.Text.Length == 0 ? "What happened today that you’d tell a friend?" : m.Greeting is { } g ? "And then: " + g : m.Project?.Finished == true && d.Text.Length > 0 && !m.SideShown("strip") ? "The end." : null;
    var at = t == null ? null : d.Where(new(d.Text.Length, 0)); aside.Visibility = at == null ? Visibility.Collapsed : Visibility.Visible; if (at is not { } r) return;
    aside.Text = t; aside.FontFamily = new(Papers.Voice(m.Prefs.Paper)); aside.FontSize = 17 * Papers.VoiceScale(m.Prefs.Paper); aside.FontStyle = Windows.UI.Text.FontStyle.Italic; aside.Foreground = d.Colors.Faint.Brush; aside.Width = d.Column;
    Canvas.SetLeft(aside, d.Left); Canvas.SetTop(aside, r.Y + d.Spec.Line * 1.2);
  }

  // MARK: The foot of the page

  void Foot() {
    last.Children.Clear(); var c = m.Draft.Colors;
    if (m.Foot is { } t) { var x = Ui.Text(t).Id("page.foot"); x.TextWrapping = TextWrapping.NoWrap; x.HorizontalAlignment = HorizontalAlignment.Center; last.Children.Add(Pill(x)); Ui.Announce(last, t); }
    else if (m.StoryLine is { } s) { var b = Ui.Link(s, () => { m.StoryLine = null; m.StoryDo(new { @do = "openNotice" }); m.Show("story"); }).Id("story.notice", $"Noticed: {s}. Opens the story."); b.HorizontalAlignment = HorizontalAlignment.Center; b.MaxWidth = 460; last.Children.Add(b); After20(s); }
    else if (m.Prefs.Paper is "office" or "bluescreen" && !m.FocusMode) { last.Children.Add(statusPill); Status(); }
    Aside();
  }
  static Border Pill(TextBlock t) { return new() { Child = t, Background = Ui.Theme("SolidBackgroundFillColorBaseBrush"), CornerRadius = new(12), Padding = new(12, 1, 12, 2), HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center }; }
  void After20(string s) { var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromSeconds(12); t.IsRepeating = false; t.Tick += (_, _) => { if (m.StoryLine == s) { m.StoryLine = null; Foot(); } }; t.Start(); }
  void Status() {
    if (last.Children.FirstOrDefault() != statusPill || m.Draft.Where(m.Draft.Selection with { Length = 0 }) is not { } r) return; var d = m.Draft;
    int line = Math.Max(1, (int)Math.Round((d.Scroll + r.Y - d.Spec.Top) / d.Spec.Line) + 1), column = Math.Max(1, (int)Math.Round((r.X - d.Left) / d.Spec.Cell) + 1);
    var t = m.Prefs.Paper == "bluescreen" ? $"Line {line}     Column {column}" : $"Page {(line - 1) / 40 + 1}     Line {line}"; if (status.Text != t) status.Text = t;
  }
  void Needs() {
    needs.Children.Clear(); if (m.Needs is not { } n) return;
    var c = Ui.Column(10, Ui.Strong("Your assistant is not ready yet"), Ui.Text($"Second opinions and drawings use your own Claude or Codex, or a model on this PC. {n}", quiet: true),
      Ui.Row(8, Ui.Button("Check Again", m.CheckAgain).Id("needs.check"), Ui.Button("Later", m.Later).Id("needs.later"), Ui.Link("Settings", w.OpenSettings))); c.Padding = new(20, 16, 20, 16); c.Width = 440;
    needs.Children.Add(Ui.Floating(c)); Ui.Announce(needs, "Your assistant is not ready yet. " + n);
  }

  string? shownBar;
  void Bar() {
    var ready = m.Prefs.Step is Beginning.Done or Beginning.Eyes; var narrow = page.ActualWidth < 700;
    var what = m.Speaking is { } s ? "speaking " + s.Id : m.Leaving ? "leaving" : m.Project?.Finished == true && m.Asking == null ? m.FocusMode ? "" : m.Untitled ? "ended, no name" : "ended" : m.FocusMode && m.Asking == null || !ready ? "" : m.Asking ?? (narrow ? "symbols" : "lenses");
    bar.Opacity = m.Typing && m.Asking == null && !m.Leaving && m.Speaking == null ? 0 : 1; bar.IsHitTestVisible = bar.Opacity > 0; bar.OpacityTransition ??= new();
    if (what == shownBar) return; shownBar = what; bar.Children.Clear(); if (m.Speaking != null) { bar.Children.Add(new SpeakingBar(m)); return; }
    switch (what) {
      case "": return;
      case "leaving": bar.Children.Add(Field("next.field", "And then? Leave a line for next time", m.LeaveLine, "Skip", "Leave It")); return;
      // A finished piece asks for nothing, except a name if it never got one.
      case "ended" or "ended, no name":
        var end = Ui.Row(10); end.Padding = new(8);
        if (m.Untitled) { var name = new TextBox { PlaceholderText = "What is it called?", Width = 220 }.Id("end.title", "What is it called?"); name.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { e.Handled = true; m.Rename(name.Text); m.FocusText(); Bar(); } else if (e.Key == VirtualKey.Escape) { e.Handled = true; m.FocusText(); } }; end.Children.Add(name); }
        end.Children.Add(Ui.Subtle("Keep Writing", () => { if (m.Project is { } p) m.Finish(p.Id, false); }).Id("end.reopen", "Mark as unfinished and keep writing")); bar.Children.Add(Ui.Floating(end, 10)); return;
      case "note": bar.Children.Add(Field("lens.ask.field", "Note to yourself about this passage", m.Answer, "Cancel", "Keep")); return;
      case "question": bar.Children.Add(Field("lens.ask.field", "Ask anything about this passage", m.Answer, "Cancel", "Ask", m.AgentsHere)); return;
    }
    var row = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 2, Padding = new(4) };
    foreach (var l in Lens.All) {
      var key = new TextBlock { Text = l.Key, FontSize = 12, Opacity = 0.72, VerticalAlignment = VerticalAlignment.Center };
      var b = Ui.Subtle(Ui.Row(6, narrow ? Ui.Icon(l.Glyph) : new TextBlock { Text = l.Short }, key), () => w.Look(l)).Id("lens." + l.Id, l.Label).Tip($"{l.Label} (Ctrl+{l.Key})"); b.Padding = new(10, 6, 10, 6); row.Children.Add(b);
    }
    bar.Children.Add(Ui.Floating(row, 10));
  }
  Border Field(string id, string hint, Action<string> done, string empty, string full, string[]? who = null) {
    var t = new TextBox { PlaceholderText = hint, Width = 340 }.Id(id, hint); var go = Ui.Button(empty, () => done(t.Text)).Id(id + ".done"); go.MinWidth = 84;
    t.TextChanged += (_, _) => go.Content = t.Text.Trim() == "" ? empty : full;
    t.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { e.Handled = true; done(t.Text); } };
    var row = Ui.Row(8, t);
    if (who is { Length: > 0 }) {
      var c = new ComboBox { MinWidth = 100 }.Id("lens.ask.to", "Who to ask"); c.Items.Add("Assistant"); foreach (var a in who) c.Items.Add(a); if (!who.Contains(m.AskTo)) m.AskTo = "";
      c.SelectedIndex = m.AskTo == "" ? 0 : 1 + Array.IndexOf(who, m.AskTo); c.SelectionChanged += (_, _) => m.AskTo = c.SelectedIndex <= 0 ? "" : who[c.SelectedIndex - 1]; row.Children.Add(c);
    } else if (who != null) m.AskTo = "";
    row.Children.Add(go); row.Padding = new(8); t.Loaded += (_, _) => t.Focus(FocusState.Programmatic); return Ui.Floating(row, 10);
  }

  void FindBar() {
    if (!m.FindOpen) { find.Children.Clear(); return; }
    if (find.Children.Count == 0 || (string?)find.Tag != (m.Replacing ? "both" : "one")) {
      find.Children.Clear(); find.Tag = m.Replacing ? "both" : "one";
      var t = new TextBox { PlaceholderText = "Find", Width = 240, Text = m.FindText }.Id("find.text", "Find");
      t.TextChanged += (_, _) => { if (t.Text != m.FindText) m.Seek(t.Text); };
      t.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { e.Handled = true; m.Next(Microsoft.UI.Input.InputKeyboardSource.GetKeyStateForCurrentThread(VirtualKey.Shift).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down) ? -1 : 1); } };
      t.Loaded += (_, _) => { t.Focus(FocusState.Programmatic); t.SelectAll(); };
      var said = new TextBlock { MinWidth = 76, FontSize = 12, Opacity = 0.72 }.Id("find.count");
      var both = new CheckBox { Content = "Replace", IsChecked = m.Replacing, MinWidth = 0 }.Id("find.replacing"); both.Click += (_, _) => { m.Replacing = both.IsChecked == true; m.Tell(Part.Find); };
      var c = Ui.Column(6, Ui.Row(6, t, said, Ui.Symbol("\uE70E", "Find Previous (Shift+F3)", () => m.Next(-1)).Id("find.previous"), Ui.Symbol("\uE70D", "Find Next (F3)", () => m.Next(1)).Id("find.next"), both, Ui.Symbol("\uE711", "Close (Esc)", m.CloseFind).Id("find.done")));
      if (m.Replacing) {
        var r = new TextBox { PlaceholderText = "Replace With", Width = 240, Text = m.FindWith }.Id("find.with", "Replace With"); r.TextChanged += (_, _) => m.FindWith = r.Text; r.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { e.Handled = true; m.ReplaceOne(); } };
        c.Children.Add(Ui.Row(6, r, Ui.Button("Replace", m.ReplaceOne).Id("find.replace"), Ui.Button("Replace All", m.ReplaceAll).Id("find.all")));
      }
      c.Padding = new(8); find.Children.Add(Ui.Floating(c));
    }
    var count = Ui.FindAll<TextBlock>(find).FirstOrDefault(x => AutomationProperties.GetAutomationId(x) == "find.count"); var text = m.FindText == "" ? "" : m.Found.Count == 0 ? "Not found" : m.FoundAt >= 0 ? $"{m.FoundAt + 1:N0} of {m.Found.Count:N0}" : $"{m.Found.Count:N0} found";
    if (count != null && count.Text != text) { count.Text = text; Ui.Announce(count, text); }
  }

  // MARK: Cards

  void CardOrWord(bool dress) {
    var id = m.Card is { } c ? c.Id + c.Phase + c.Pick : m.Word is { } x ? x.Id + x.Shown + x.All : null;
    if (id == cardFor && !dress) return; cardFor = id;
    if (card != null) m.Draft.Over.Children.Remove(card); card = null; if (id == null) return;
    var body = m.Card != null ? CardBody(m.Card) : WordBody(m.Word!);
    var f = Ui.Floating(body); f.Id(m.Card != null ? "card" : "word", m.Card?.Lens.Label ?? m.Word!.Shown);
    f.PointerEntered += (_, _) => m.Hovered = true; f.PointerExited += (_, _) => m.Hovered = false; f.GotFocus += (_, _) => m.Hovered = true; f.LostFocus += (_, _) => m.Hovered = false;
    f.SizeChanged += (_, _) => Place(); card = f; m.Draft.Over.Children.Add(f); Place();
    if (!dress && m.Card is { Phase: not CardPhase.Loading } k) Ui.Announce(f, k.Problem != "" ? k.Problem : $"{k.Lens.Label}. {k.Result?.Headline}. " + string.Join(". ", k.Result?.Items.Select(i => i.Label + ". " + i.Text) ?? []) + " Press F6 to reach it.");
  }
  /// Just under the passage; over it when there is no room below; and never outside what can be seen.
  void Place() {
    if (card == null) return; var d = m.Draft; var range = m.Card?.Range ?? m.Word?.Range ?? default;
    double low = d.ActualHeight - 80, top = 12, wide = Math.Min(m.Card != null ? 460 : 400, d.ActualWidth - 40); card.Width = Math.Max(200, wide); card.MaxHeight = Math.Max(140, low - top);
    var h = card.ActualHeight; double under = d.Where(new(range.End, 0)) is { } b ? b.Y + b.Height + 8 : low, over = d.Where(new(range.At, 0)) is { } a ? a.Y - 8 : top;
    var y = under >= top - 40 && under + h <= low ? Math.Max(top, under) : over <= low && over - h >= top ? over - h : Math.Max(top, low - h);
    Canvas.SetLeft(card, Math.Clamp(d.Left + d.Column / 2 - wide / 2, 20, Math.Max(20, d.ActualWidth - wide - 20))); Canvas.SetTop(card, y);
  }
  static Grid Head(FrameworkElement title, Action close) => Ui.Ends(title, Ui.Symbol("\uE711", "Close (Esc)", close).Id("card.close")).Pad(20, 6, 6, 0);
  static Grid Whole(FrameworkElement head, FrameworkElement body, FrameworkElement? foot) {
    var g = new Grid(); g.RowDefinitions.Add(new() { Height = GridLength.Auto }); g.RowDefinitions.Add(new() { Height = new(1, GridUnitType.Star) }); g.RowDefinitions.Add(new() { Height = GridLength.Auto });
    body.Margin = new(20, 0, 20, 16); g.Children.Add(head.At(0)); g.Children.Add(new ScrollViewer { Content = body, IsTabStop = false }.At(1)); if (foot != null) g.Children.Add(foot.Pad(20, 0, 20, 16).At(2)); return g;
  }
  Grid CardBody(Card c) {
    var who = Ui.Quiet(c.By ?? c.Lens.Label); if (c.By is { } by) { who.Opacity = 1; who.FontWeight = Microsoft.UI.Text.FontWeights.SemiBold; }
    var head = Head(who, () => { m.CloseCard(); m.FocusText(); });
    if (c.Phase == CardPhase.Loading) return Whole(head, Ui.Row(12, new ProgressRing { Width = 20, Height = 20 }, Ui.Text(c.Lens.Waiting, quiet: true)), null);
    if (c.Phase == CardPhase.Failed || c.Result is not { } r) return Whole(head, Ui.Text(c.Problem, select: true).Id("card.problem"), null);
    var s = new StackPanel { Spacing = 14 }; var choosing = r.Items.Count > 1 && c.Lens.Id is "extend" or "pov" or "ask" && r.Items.Count > 1;
    if (r.Headline != "" && c.Lens.Id != "question" && !r.Headline.Equals(c.Lens.Label, StringComparison.OrdinalIgnoreCase)) s.Children.Add(Ui.Text(r.Headline, "BodyStrongTextBlockStyle", select: true));
    for (var i = 0; i < r.Items.Count; i++) {
      var it = r.Items[i]; var v = new StackPanel { Spacing = 3 };
      if (it.Verdict is { } q) { var (g, n, k) = q switch { "holds" => ("\uE73E", "Holds", "SystemFillColorSuccessBrush"), "wrong" => ("\uE711", "Wrong", "SystemFillColorCriticalBrush"), _ => ("\uE897", "Unclear", "SystemFillColorCautionBrush") }; var o = Ui.Icon(g, 14); o.Foreground = Ui.Theme(k); v.Children.Add(Ui.Row(6, o, Ui.Strong(n))); }
      if (it.Label != "" && it.Label != r.Headline) v.Children.Add(Ui.Strong(it.Label));
      v.Children.Add(Ui.Text(it.Text, c.Lens.Id == "question" ? "BodyLargeTextBlockStyle" : "BodyTextBlockStyle", select: !choosing));
      foreach (var x in it.Sources ?? []) if (Uri.TryCreate(x.Url, UriKind.Absolute, out var u) && u.Scheme is "http" or "https") { var l = new HyperlinkButton { Content = new TextBlock { Text = x.Title == "" ? u!.Host : x.Title, TextTrimming = TextTrimming.CharacterEllipsis }, NavigateUri = u, Padding = new(0, 2, 0, 2) }.Tip(x.Url); v.Children.Add(l); }
      if (choosing) { var n = i; var b = new RadioButton { Content = v, IsChecked = c.Pick == i, GroupName = c.Id, HorizontalAlignment = HorizontalAlignment.Stretch, VerticalContentAlignment = VerticalAlignment.Top }; AutomationProperties.SetName(b, $"{it.Label}. {it.Text}"); b.Checked += (_, _) => { c.Pick = n; cardFor = c.Id + c.Phase + c.Pick; }; s.Children.Add(b); } else s.Children.Add(v);
    }
    if (r.Others.Count > 0) { s.Children.Add(Ui.Quiet("See it as")); s.Children.Add(Flow([.. r.Others.Select(n => (FrameworkElement)Ui.Button(n, () => m.LookAgain(n)))])); }
    return Whole(head, s, Ui.Row(8, c.By == null ? Ui.Button("Keep in Margin", m.KeepCard).Id("card.keep") : null, Ui.Button("Insert Below", m.InsertCard).Id("card.insert")));
  }
  /// Things one after another, going on to the next line when full.
  static Wrap Flow(FrameworkElement[] all) { var w = new Wrap(); foreach (var e in all) w.Children.Add(e); return w; }

  Grid WordBody(WordCard x) {
    var title = Ui.Row(10, Ui.Text(x.Shown, "SubtitleTextBlockStyle", select: true), x.Entry.Text("sound") is { Length: > 0 } so ? Ui.Text(so, quiet: true) : null); var head = Head(title, () => { m.CloseWord(); m.FocusText(); });
    if (x.Entry?["senses"] is not System.Text.Json.Nodes.JsonArray { Count: > 0 } senses) return Whole(head, Ui.Text("Not in the dictionary", quiet: true), null);
    var s = new StackPanel { Spacing = 10 }; string? part = null; var n = 0;
    foreach (var e in x.All ? senses : senses.Take(3)) {
      if (e.Text("part") != part) { part = e.Text("part"); s.Children.Add(Ui.Quiet(part)); n = 0; }
      var v = Ui.Column(3, Ui.Text($"{++n}. {e.Text("meaning")}", select: true)); foreach (var q in e!["examples"]!.AsArray().Take(1)) v.Children.Add(Ui.Text($"“{(string)q!}”", quiet: true));
      var same = e["synonyms"]!.AsArray().Take(6).Select(q => (string)q!).ToArray(); if (same.Length > 0) v.Children.Add(Flow([.. same.Select(q => (FrameworkElement)Ui.Link(q, () => m.LookUp(q)))])); s.Children.Add(v);
    }
    if (!x.All && senses.Count > 3) s.Children.Add(Ui.Link("More", m.MoreOfWord));
    return Whole(head, s, x.Differs ? Ui.Row(8, Ui.Button("Use This Word", m.UseWord).Id("word.use")) : null);
  }

  // MARK: Margin

  void Notes() {
    foreach (var (_, v) in marks) m.Draft.Over.Children.Remove(v); marks.Clear();
    foreach (var k in m.Draft.Marks) {
      if (m.Pointers.TryGetValue(k.Id, out var p)) {
        var b = new Border { Tag = "pointer", CornerRadius = new(12), Padding = new(10, 4, 10, 4), Background = m.Color(p.Author).Readable(Rgb.White, 4.6).Brush, Child = new TextBlock { Text = $"{p.Author}: {p.Label}", Foreground = Rgb.White.Brush, FontSize = 13 } }; marks.Add((k.Id, b));
      } else if (m.Notes.FirstOrDefault(n => n.Id == k.Id) is { } n) {
        var b = Ui.Subtle(new FontIcon { Glyph = n.Kind == "proposal" ? "\uE70F" : "\uE90A", FontSize = 14, Foreground = m.Color(n.Author).Brush }, () => { }).Id("note." + n.Id, $"{(n.Kind == "proposal" ? "Suggested edit" : "Note")} from {Called(n.Author)}. {n.Text}").Tip(n.Text); b.Width = b.Height = 28; b.Padding = new(0);
        var f = new Flyout { Placement = Microsoft.UI.Xaml.Controls.Primitives.FlyoutPlacementMode.BottomEdgeAlignedLeft }; f.Opening += (_, _) => { f.Content = NoteBody(n, f); m.Draft.Opened = n.Id; }; f.Closed += (_, _) => { if (m.Draft.Opened == n.Id) m.Draft.Opened = null; }; b.Flyout = f; marks.Add((k.Id, b));
      }
    }
    foreach (var (_, v) in marks) m.Draft.Over.Children.Add(v);
    if (card != null) { m.Draft.Over.Children.Remove(card); m.Draft.Over.Children.Add(card); }
    Moved();
  }
  static string Called(string a) => a == "you" ? "you" : a == "claude" ? "your assistant" : a;
  StackPanel NoteBody(Note n, Flyout f) {
    TextBlock By(string a) { var t = Ui.Strong(Say.Capital(Called(a))); t.Foreground = m.Color(a).Readable(m.Dark ? Rgb.Hex(0x2C2C2C) : Rgb.White, 4.6).Brush; return t; }
    void Close(string how) { f.Hide(); if (how == "accept") m.Accept(n.Id); else m.Resolve(n.Id, "dismissed"); m.FocusText(); }
    var s = Ui.Column(10, By(n.Author), Ui.Text(n.Text, select: true)); s.Width = 320;
    if (n.Kind == "proposal") { s.Children.Add(Ui.Column(4, Ui.Quiet("Now"), Ui.Text(n.Quote, quiet: true), Ui.Quiet("Suggested"), Ui.Text(n.Replacement is { Length: > 0 } r ? r : "Cut these words", select: true))); }
    foreach (var a in m.Replies(n.Id)) s.Children.Add(Ui.Column(2, By(a.Author), Ui.Text(a.Text, select: true)));
    if (m.WaitingOn(n) is { } late) s.Children.Add(Ui.Quiet($"{late} has not answered yet."));
    if (n.Author is not ("you" or "claude") && m.AgentsHere.Contains(n.Author)) { var t = new TextBox { PlaceholderText = $"Reply to {n.Author}" }.Id("note.reply", $"Reply to {n.Author}"); t.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter && t.Text.Trim() is { Length: > 0 } q) { e.Handled = true; f.Hide(); m.Ask(n.Author, q, n); } }; s.Children.Add(t); }
    s.Children.Add(n.Kind == "proposal" ? Ui.Row(8, Ui.Accent("Accept", () => Close("accept")).Id("note.accept"), Ui.Button("Dismiss", () => Close("")).Id("note.dismiss")) : Ui.Row(8, Ui.Button("Done", () => Close("")).Id("note.dismiss")));
    return s;
  }

  // MARK: Beside the page

  void Side() {
    var on = m.Prefs.StripOn && !m.FocusMode && m.Prefs.Step == Beginning.Done; if (!on) { side.Children.Clear(); side.Width = 0; return; }
    side.Width = 312;
    if (side.Children.Count == 0) {
      side.RowDefinitions.Clear(); side.RowDefinitions.Add(new() { Height = GridLength.Auto }); side.RowDefinitions.Add(new() { Height = new(1, GridUnitType.Star) });
      var tabs = new SelectorBar { HorizontalAlignment = HorizontalAlignment.Center }.Id("sides", "Beside the page"); foreach (var (id, t) in new[] { ("story", "Story"), ("strip", "Strip"), ("voice", "Voice") }) { var i = new SelectorBarItem { Text = t, Tag = id }.Id("side." + id); tabs.Items.Add(i); if (m.Prefs.Side == id) tabs.SelectedItem = i; }
      tabs.SelectionChanged += (_, _) => { if ((string?)tabs.SelectedItem?.Tag is { } s && s != m.Prefs.Side) m.Show(s); }; side.Children.Add(tabs.At(0));
    }
    if (side.Children[0] is SelectorBar b) foreach (var i in b.Items) if ((string)i.Tag == m.Prefs.Side && b.SelectedItem != i) b.SelectedItem = i;
    FrameworkElement now = m.Prefs.Side switch { "strip" => strip, "voice" => voices, _ => story }; if (side.Children.Count > 1 && side.Children[1] == now) { strip.Dress(); if (now == voices) voices.Show(); return; }
    while (side.Children.Count > 1) side.Children.RemoveAt(1); side.Children.Add(now.At(1)); if (now == strip) strip.Dress(); else if (now == voices) voices.Show(); else story.Show();
  }
}
