using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;
using Windows.System;

namespace AndThen;

/// Sticky paper. The first tag decides its colour, so notes of a kind can be told apart at a glance. Colours are given out in the order tags came up.
static class Sticky {
  static readonly int[] papers = [0xFFE680, 0xFFC9D6, 0xBFEBD0, 0xBFE0FA, 0xFFD3A6, 0xDCCFF7];
  public static bool Plain(Model m) => m.Prefs.Paper == "onebit";
  public static Rgb Paper(string? tag, Model m) { if (Plain(m)) return m.Draft.Colors.Page; var c = Rgb.Hex(papers[(tag == null ? 0 : Math.Max(0, m.VoiceTagOrder.IndexOf(tag))) % papers.Length]); return m.Dark ? c.Mix(Rgb.Black, 0.16) : c; }
  public static Rgb Ink(Model m) => Plain(m) ? m.Draft.Colors.Ink : Rgb.Hex(0x2B2616);
  public static double Tilt(string id, Model m) => Plain(m) ? 0 : id.Aggregate(0, (a, c) => (a * 31 + c) & 0xFFFF) % 25 / 10.0 - 1.2;
  public static string Time(double s) { var n = (int)Math.Round(s); return $"{n / 60}:{n % 60:00}"; }
  /// The words, or what is happening instead of them.
  public static (string Text, bool Real) Words(VoiceNote v, Model m) => v.Text is { Length: > 0 } t ? (t, true) : (v.Text != null ? "No words, only sound" : m.Deaf.Contains(v.Id) ? "Could not be written down" : "Writing it down…", false);
}

/// A play button, how far it has come, and how long it is.
partial class Player : Grid {
  readonly Model m; readonly string id; readonly FontIcon icon = Ui.Icon("\uE768", 11); readonly Button play; readonly Grid track = new() { Height = 14 }; readonly Rectangle all = new() { Height = 3, RadiusX = 1.5, RadiusY = 1.5, Opacity = 0.2 }, done = new() { Height = 3, RadiusX = 1.5, RadiusY = 1.5, Opacity = 0.75, HorizontalAlignment = HorizontalAlignment.Left, Width = 0 }; readonly TextBlock time = new() { FontSize = 12, VerticalAlignment = VerticalAlignment.Center, Opacity = 0.8 };
  public Player(Model m, string id, string where) {
    this.m = m; this.id = id; ColumnSpacing = 8; foreach (var w in new[] { GridLength.Auto, new(1, GridUnitType.Star), GridLength.Auto }) ColumnDefinitions.Add(new() { Width = w });
    play = Ui.Subtle(icon, () => m.PlayVoice(id)).Id($"voice.play.{where}{id}"); play.Width = play.Height = 26; play.MinWidth = play.MinHeight = 0; play.Padding = new(0); play.CornerRadius = new(13);
    track.Children.Add(all); track.Children.Add(done); Children.Add(play.At(0, 0)); Children.Add(track.At(0, 1)); Children.Add(time.At(0, 2));
  }
  /// Dark on light, as the paper it is on; or as the window is, when no ink is given.
  public void Show(VoiceNote v, Rgb? ink, Rgb? paper) {
    var on = m.Playing == id; icon.Glyph = on ? "\uE71A" : "\uE768"; AutomationProperties.SetName(play, on ? "Stop" : "Play this voice note"); time.Text = Sticky.Time(v.Seconds);
    var i = ink?.Brush ?? Ui.Theme("TextFillColorPrimaryBrush"); all.Fill = done.Fill = i; time.Foreground = i; icon.Foreground = paper?.Brush ?? Ui.Theme("TextOnAccentFillColorPrimaryBrush");
    var back = ink?.Brush ?? Ui.Theme("AccentFillColorDefaultBrush"); foreach (var k in new[] { "SubtleButtonBackground", "SubtleButtonBackgroundPointerOver", "SubtleButtonBackgroundPressed" }) play.Resources[k] = back; play.Background = back; Follow();
  }
  public void Follow() => done.Width = m.Playing == id ? track.ActualWidth * m.Played : 0;
}

/// One note, opened: play it, put its words right, sort it, use it.
partial class VoiceBody : StackPanel {
  readonly Model m; readonly string id; readonly Player player; readonly TextBox text = new() { TextWrapping = TextWrapping.Wrap, AcceptsReturn = true, MaxHeight = 220 }, tags = new() { PlaceholderText = "Tags, with commas" };
  readonly TextBlock waiting = Ui.Text("", quiet: true); readonly Button suggest, insert; readonly ProgressRing busy = new() { Width = 18, Height = 18 }; string wasText = "", wasTags = "";
  public VoiceBody(Model m, string id, Action close) {
    this.m = m; this.id = id; Width = 320; Spacing = 12; player = new(m, id, "open."); text.Id("voice.text", "What was said"); tags.Id("voice.tags", "Tags");
    tags.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) { e.Handled = true; Keep(); } };
    suggest = Ui.Button("Suggest", () => { Keep(); m.Sort(id, null, true); }).Id("voice.suggest", "Have your assistant suggest tags"); insert = Ui.Button("Insert Below", () => { Keep(); close(); m.InsertVoice(id); }).Id("voice.insert", "Insert its words below the line");
    var remove = Ui.Button("Remove", () => { close(); m.RemoveVoice(id); }).Id("voice.remove", "Remove this voice note"); var side = new Grid(); side.Children.Add(suggest); side.Children.Add(busy); var v = Note;
    var row = new Grid { ColumnSpacing = 8 }; row.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); row.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); row.Children.Add(tags.At(0, 0)); row.Children.Add(side.At(0, 1));
    foreach (var e in new UIElement[] { player, waiting, text, row, Ui.Ends(Ui.Quiet(v == null ? "" : Say.When(Say.Date(v.Created))), Ui.Row(8, remove, insert)) }) Children.Add(e); Show();
  }
  VoiceNote? Note => m.Voices.FirstOrDefault(v => v.Id == id);
  static string Line(VoiceNote v) => string.Join(", ", v.Tags ?? []);
  /// What the writer has changed here is left alone; what has arrived meanwhile is shown.
  public void Show() {
    if (Note is not { } v) return; player.Show(v, null, null); var t = v.Text ?? ""; if (text.Text == wasText) text.Text = t; wasText = Same(t); if (tags.Text == wasTags) tags.Text = Line(v); wasTags = Line(v);
    text.Visibility = v.Text == null ? Visibility.Collapsed : Visibility.Visible; waiting.Visibility = v.Text == null ? Visibility.Visible : Visibility.Collapsed; waiting.Text = Sticky.Words(v, m).Text;
    var sorting = m.Sorting.Contains(id); busy.IsActive = sorting; busy.Visibility = sorting ? Visibility.Visible : Visibility.Collapsed; suggest.Visibility = !sorting && t != "" ? Visibility.Visible : Visibility.Collapsed; insert.IsEnabled = t != "";
  }
  static string Same(string s) => s.Replace("\r\n", "\r").Replace('\n', '\r');      // the box has line ends of its own
  public void Follow() => player.Follow();
  public void Keep() {
    if (Note is not { Status: "open" } v) return; var t = text.Text.Replace("\r\n", "\n").Replace('\r', '\n').Trim(); var g = Core.Now("tidyTags", new { tags = tags.Text }).To<List<string>>(); var typed = v.Text != null && text.Text != wasText && t != v.Text; var sorted = tags.Text != wasTags && !g.SequenceEqual(v.Tags ?? []);
    if (!typed && !sorted) return; wasText = text.Text; wasTags = tags.Text; m.ChangeVoice(id, null, x => { if (typed) x.Text = t; if (sorted) x.Tags = g; });
  }
}

/// One note on its paper: beside the page, or in the list.
partial class VoicePaper : Grid {
  readonly Model m; readonly bool listed; public readonly string Id; readonly Border paper = new(); readonly Player player; readonly Button words, small; readonly TextBlock said = new() { TextWrapping = TextWrapping.Wrap, TextTrimming = TextTrimming.CharacterEllipsis }, tags = new() { FontSize = 12, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Opacity = 0.8, TextTrimming = TextTrimming.CharacterEllipsis };
  readonly FontIcon wave = Ui.Icon("\uE767", 13); readonly StackPanel full; readonly RotateTransform tilt = new(); readonly Flyout open; VoiceBody? body;
  public VoicePaper(Model m, string id, bool listed) {
    this.m = m; Id = id; this.listed = listed; Children.Add(paper); var where = listed ? "list." : ""; player = new(m, id, where);
    words = Ui.Subtle(Ui.Column(4, said, tags), Touched).Id((listed ? "voice.show." : "voice.") + id); words.HorizontalAlignment = HorizontalAlignment.Stretch; words.HorizontalContentAlignment = HorizontalAlignment.Left; words.Padding = new(4, 2, 4, 2); words.Margin = new(-4, 0, -4, 0);
    small = Ui.Subtle(wave, Touched).Id("voice." + id); small.Width = small.Height = 30; small.MinWidth = small.MinHeight = 0; small.Padding = new(0);
    full = Ui.Column(5, player, words); full.Padding = new(9, 7, 9, 8); if (listed) words.Tip("Show where this was said");
    if (!listed) { RenderTransformOrigin = new(0.5, 0.5); RenderTransform = tilt; paper.Shadow = new ThemeShadow(); paper.Translation = new(0, 0, 12); said.MaxLines = 4; tags.MaxLines = 1; }
    open = new() { Placement = FlyoutPlacementMode.LeftEdgeAlignedTop }; open.Opening += (_, _) => { open.Content = body = new(m, id, open.Hide); m.KeepVoice = body.Keep; }; open.Closed += (_, _) => { if (body == null) return; body.Keep(); body = null; m.KeepVoice = null; };
    var menu = new MenuFlyout(); menu.Opening += (_, _) => { menu.Items.Clear(); var has = m.Voices.FirstOrDefault(v => v.Id == id)?.Text is { Length: > 0 }; foreach (var i in new MenuFlyoutItemBase[] { Ui.Item(m.Playing == id ? "Stop" : "Play", () => m.PlayVoice(id)), Ui.Item("Edit…", Open), Ui.Item("Insert Below", () => m.InsertVoice(id), on: has), new MenuFlyoutSeparator(), Ui.Item("Remove", () => m.RemoveVoice(id)) }) menu.Items.Add(i); }; ContextFlyout = menu;
  }
  void Touched() { if (listed) { if (m.Voices.FirstOrDefault(v => v.Id == Id) is { } v) m.ShowVoice(v); } else Open(); }
  void Open() => open.ShowAt(this);
  public void Close() => open.Hide();
  public void Show(VoiceNote v, bool wide) {
    Rgb p = Sticky.Paper(v.Tags?.FirstOrDefault(), m), ink = Sticky.Ink(m); var plain = Sticky.Plain(m); RequestedTheme = plain && m.Dark ? ElementTheme.Dark : ElementTheme.Light;      // so that what lights up under the pointer suits the paper
    paper.Background = p.Brush; paper.CornerRadius = new(plain ? 0 : listed ? 6 : 3); paper.BorderBrush = ink.Brush; paper.BorderThickness = new(plain || m.Strong ? 1 : 0); tilt.Angle = Sticky.Tilt(Id, m);
    var (t, real) = Sticky.Words(v, m); said.Text = t; said.FontStyle = real ? Windows.UI.Text.FontStyle.Normal : Windows.UI.Text.FontStyle.Italic; said.Opacity = real ? 1 : 0.8; if (!listed) { said.FontFamily = new(Papers.Hand); said.FontSize = 14; }
    said.Foreground = tags.Foreground = wave.Foreground = ink.Brush; tags.Text = string.Join(" · ", v.Tags ?? []); tags.Visibility = tags.Text == "" ? Visibility.Collapsed : Visibility.Visible;
    wave.Glyph = m.Playing == Id ? "\uE71A" : "\uE720"; var name = $"Voice note: {t} {(tags.Text == "" ? "" : "Tagged " + string.Join(", ", v.Tags!))}".Trim(); AutomationProperties.SetName(words, name); AutomationProperties.SetName(small, name);
    UIElement now = wide ? full : small; if (paper.Child != now) paper.Child = now; player.Show(v, ink, p); body?.Show();
  }
  public void Follow() { player.Follow(); body?.Follow(); }
}

/// Voice notes stuck beside the lines they were said at, in the free margin. Where that is too narrow, each is a small square that opens.
partial class Stickies : Canvas {
  readonly Model m; readonly RectangleGeometry edge = new(); readonly List<VoicePaper> all = [];
  public Stickies(Model m) { this.m = m; Clip = edge; this.Id("voice.stickies", "Voice notes"); SizeChanged += (_, e) => { edge.Rect = new(0, 0, e.NewSize.Width, e.NewSize.Height); Show(); }; OpacityTransition = new(); }
  double Free => m.Draft.ActualWidth - m.Draft.Left - m.Draft.Column - 26; bool Wide => Free >= 112;
  public void Show() {
    // In focus and once it is finished the page stands alone.
    var now = m.Project == null || m.FocusMode || m.Project.Finished ? [] : m.OpenVoices.ToList();
    foreach (var x in all.Where(x => now.All(v => v.Id != x.Id)).ToList()) { x.Close(); all.Remove(x); Children.Remove(x); }
    foreach (var v in now) { var x = all.FirstOrDefault(x => x.Id == v.Id); if (x == null) { all.Add(x = new(m, v.Id, false)); Children.Add(x); } x.Show(v, Wide); x.Width = Wide ? Math.Min(176, Free) : 30; }
    Place();
  }
  /// Each at its own line, or just under the one before when they would cover each other.
  public void Place() {
    Opacity = m.Typing ? 0.45 : 1; double free = double.NegativeInfinity, left = m.Draft.Left + m.Draft.Column + (Wide ? Math.Max(8, Free + 26 - 12 - Math.Min(176, Free)) : Math.Max(4, (Free + 26 - 30) / 2));
    var spots = new List<(VoicePaper View, double Y)>(); foreach (var x in all) { if (m.Voices.FirstOrDefault(v => v.Id == x.Id) is { } v && m.Draft.Where(new(m.PlaceOf(v), 0)) is { } r) spots.Add((x, r.Y - 4)); else x.Visibility = Visibility.Collapsed; }
    foreach (var (x, at) in spots.OrderBy(s => s.Y)) {
      x.Visibility = Visibility.Visible; x.Measure(new(x.Width, double.PositiveInfinity)); var h = x.DesiredSize.Height; var y = Math.Max(at, free); free = y + h + 8; SetLeft(x, left); SetTop(x, y); if (y > ActualHeight || y + h < 0) x.Visibility = Visibility.Collapsed;
    }
  }
  public void Follow() { foreach (var x in all) x.Follow(); }
}

/// While the writer talks. It stands where the lenses do.
partial class SpeakingBar : Grid {
  public SpeakingBar(Model m) {
    var mic = Ui.Icon("\uE720"); mic.Foreground = Ui.Theme("SystemFillColorCriticalBrush"); var bars = Enumerable.Range(0, 22).Select(_ => new Rectangle { Width = 3, Height = 4, RadiusX = 1.5, RadiusY = 1.5, Fill = Ui.Theme("TextFillColorSecondaryBrush"), VerticalAlignment = VerticalAlignment.Center }).ToArray();
    var meter = Ui.Row(2, bars); meter.Height = 24; AutomationProperties.SetAccessibilityView(meter, AccessibilityView.Raw); var time = new TextBlock { Text = "0:00", MinWidth = 34, Opacity = 0.8 }.Id("voice.time");
    var row = Ui.Row(12, mic, meter, time, Ui.Row(6, Ui.Button("Discard", m.DropVoice).Id("voice.discard", "Throw this recording away"), Ui.Accent("Done", m.FinishVoice).Id("voice.done", "Finish the voice note").Tip("Done (Ctrl+Shift+R)"))); row.Padding = new(16, 8, 8, 8);
    Children.Add(Ui.Floating(row, 10)); var began = m.Speaking?.Began ?? DateTime.Now; var levels = new Queue<double>(new double[bars.Length]);
    var t = DispatcherQueue.CreateTimer(); t.Interval = TimeSpan.FromMilliseconds(70); t.Tick += (_, _) => { levels.Dequeue(); levels.Enqueue(m.Recorder.Level); var i = 0; foreach (var l in levels) bars[i++].Height = 4 + 20 * l; var s = Sticky.Time(Math.Floor((DateTime.Now - began).TotalSeconds)); if (time.Text != s) time.Text = s; };
    Loaded += (_, _) => t.Start(); Unloaded += (_, _) => t.Stop();
  }
}

/// All voice notes of the piece beside the page, to go through them when looking for ideas.
partial class VoiceList : Grid {
  readonly Model m; readonly Wrap chips = new(); readonly StackPanel notes = new() { Spacing = 12 }, empty; readonly List<VoicePaper> all = []; readonly Button record; string shown = "";
  public VoiceList(Model m) {
    this.m = m; this.Id("voice.list", "Voice notes"); RowDefinitions.Add(new() { Height = new(1, GridUnitType.Star) }); RowDefinitions.Add(new() { Height = GridLength.Auto });
    empty = Ui.Column(8, Ui.Strong("Say it before it’s gone"), Ui.Text("Press Ctrl+Shift+R, talk, and press it again. The note sticks beside the line you were on, with your words written down.", quiet: true)); var s = Ui.Column(12, chips, notes, empty); s.Padding = new(20, 14, 20, 24);
    Children.Add(new ScrollViewer { Content = s, HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled }.At(0)); record = Ui.Button(Ui.Row(8, Ui.Icon("\uE720", 14), new TextBlock { Text = "Record" }), m.ToggleVoice).Id("voice.record.list", "Record a voice note"); record.HorizontalAlignment = HorizontalAlignment.Center; Children.Add(record.Pad(0, 8, 0, 14).At(1));
  }
  public void Show() {
    record.Visibility = m.Speaking == null ? Visibility.Visible : Visibility.Collapsed; var tags = m.VoiceTags; var ink = Sticky.Ink(m);
    var key = string.Join("|", tags) + "/" + m.VoiceTag + "/" + m.Prefs.Paper + m.Dark + string.Join("|", m.VoiceTagOrder);
    if (key != shown) {
      var had = chips.Children.OfType<Button>().FirstOrDefault(b => b.FocusState != FocusState.Unfocused)?.Tag as string; shown = key; chips.Children.Clear();
      foreach (var t in tags) {
        var on = m.VoiceTag == t; var b = Ui.Button(new TextBlock { Text = t, FontSize = 13, Foreground = ink.Brush, FontWeight = on ? Microsoft.UI.Text.FontWeights.SemiBold : Microsoft.UI.Text.FontWeights.Normal }, () => { m.VoiceTag = m.VoiceTag == t ? null : t; Show(); }).Id("voice.tag." + t, on ? "Show every voice note" : "Show only " + t);
        var paper = Sticky.Paper(t, m).Brush; foreach (var k in new[] { "ButtonBackground", "ButtonBackgroundPointerOver", "ButtonBackgroundPressed" }) b.Resources[k] = paper; foreach (var k in new[] { "ButtonBorderBrush", "ButtonBorderBrushPointerOver", "ButtonBorderBrushPressed" }) b.Resources[k] = ink.Brush;
        b.Tag = t; b.Background = paper; b.BorderBrush = ink.Brush; b.BorderThickness = new(on ? 2 : Sticky.Plain(m) ? 1 : 0); b.CornerRadius = new(13); b.Padding = new(10, 3, 10, 4); b.MinHeight = 26; b.Opacity = on || m.VoiceTag == null ? 1 : 0.55; chips.Children.Add(b);
        if (t == had) b.Loaded += (_, _) => b.Focus(FocusState.Programmatic);
      }
    }
    chips.Visibility = tags.Length > 0 ? Visibility.Visible : Visibility.Collapsed;
    var now = m.OpenVoices.Where(v => m.VoiceTag is not { } t || v.Tags?.Contains(t) == true).OrderByDescending(v => v.Created).ToList(); empty.Visibility = now.Count == 0 ? Visibility.Visible : Visibility.Collapsed;
    foreach (var x in all.Where(x => now.All(v => v.Id != x.Id)).ToList()) { x.Close(); all.Remove(x); notes.Children.Remove(x); }
    for (var i = 0; i < now.Count; i++) { var x = all.FirstOrDefault(x => x.Id == now[i].Id); if (x == null) all.Add(x = new(m, now[i].Id, true)); var at = notes.Children.IndexOf(x); if (at != i) { if (at >= 0) notes.Children.RemoveAt(at); notes.Children.Insert(i, x); } x.Show(now[i], true); }
  }
  public void Follow() { foreach (var x in all) x.Follow(); }
}
