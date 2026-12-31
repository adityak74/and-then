using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Shapes;

namespace AndThen;

/// A small sheet with a few words on it: how each page looks.
static class Sheets {
  public static Border Make(string paper, bool dark, UIElement words, double width = double.NaN, double height = double.NaN) {
    var c = Papers.Colors(paper, dark, null, false); var g = new Grid();
    var b = new Border { Background = c.Page.Brush, CornerRadius = new(paper switch { "bluescreen" => 12, "onebit" => 0, _ => 6 }), BorderBrush = paper == "onebit" ? c.Ink.Brush : Rgb.Black.Faded(0.12), BorderThickness = new(1), Width = width, Height = height, Child = g };
    if (paper == "exercisebook") g.Children.Add(new Rectangle { Width = 1.5, Fill = c.Margin.Brush, HorizontalAlignment = HorizontalAlignment.Left, Margin = new(26, 0, 0, 0) });
    g.Children.Add(words); return b;
  }
  public static TextBlock Voice(string text, string paper, double size, Rgb color, bool italic = false) => new() { Text = text, FontFamily = new(Papers.Voice(paper)), FontSize = size * Papers.VoiceScale(paper), Foreground = color.Brush, TextWrapping = TextWrapping.Wrap, FontStyle = italic ? Windows.UI.Text.FontStyle.Italic : Windows.UI.Text.FontStyle.Normal };
}

/// "Where did you first write?" One question, five pages, one button.
partial class FirstRoom : Grid {
  public FirstRoom(MainWindow w) {
    var m = w.Model; var pick = m.Prefs.Paper;
    var pages = new GridView { SelectionMode = ListViewSelectionMode.Single, HorizontalAlignment = HorizontalAlignment.Center, IsItemClickEnabled = false }.Id("pages", "Pages");
    foreach (var p in Papers.All) {
      var c = Papers.Colors(p, m.Dark, null, m.Strong); var t = Sheets.Voice("She set out two cups before she remembered.", p, p == "exercisebook" ? 15 : 17, c.Ink); t.Margin = new(p == "exercisebook" ? 38 : 22, 20, 14, 12);
      var item = new GridViewItem { Tag = p, Padding = new(8), Content = Ui.Column(8, Sheets.Make(p, m.Dark, t, 176, 132), Center(Ui.Strong(Papers.Label(p))), Center(Ui.Quiet(Papers.Memory(p)))) };
      AutomationProperties.SetName(item, $"{Papers.Label(p)}. {Papers.Memory(p)}"); AutomationProperties.SetAutomationId(item, "page." + p); pages.Items.Add(item);
      if (p == pick) pages.SelectedItem = item;
    }
    pages.SelectionChanged += (_, _) => pick = (string)((pages.SelectedItem as FrameworkElement)?.Tag ?? pick);
    var start = Ui.Accent("Start Writing", () => m.BeginWriting(pick)).Id("start"); start.HorizontalAlignment = HorizontalAlignment.Center; start.MinWidth = 160; start.Padding = new(20, 8, 20, 8);
    var bring = Ui.Link("Bring Something Unfinished", async () => { if (await w.Pick() is { Count: > 0 } f) m.BringUnfinished(pick, f); }).Id("bring"); bring.HorizontalAlignment = HorizontalAlignment.Center;
    var s = Ui.Column(12, Center(Ui.Text("Where did you first write?", "TitleLargeTextBlockStyle")), pages.Pad(0, 24, 0, 20), start, bring); s.Padding = new(24); s.VerticalAlignment = VerticalAlignment.Center;
    Children.Add(new ScrollViewer { Content = s, VerticalContentAlignment = VerticalAlignment.Center });
    KeyDown += (_, e) => { if (e.Key == Windows.System.VirtualKey.Enter && e.OriginalSource is GridViewItem) { m.BeginWriting(pick); e.Handled = true; } else if (e.Key == Windows.System.VirtualKey.Escape) { m.SkipBeginning(); e.Handled = true; } };
    Loaded += (_, _) => { pages.ScrollIntoView(pages.SelectedItem); (pages.ContainerFromItem(pages.SelectedItem) as Control)?.Focus(FocusState.Programmatic); };
  }
  static TextBlock Center(TextBlock t) { t.TextAlignment = TextAlignment.Center; t.HorizontalAlignment = HorizontalAlignment.Center; t.MaxWidth = 900; return t; }
}

/// Home. Unfinished work, led by the last thing written in each piece.
partial class DrawerRoom : Grid {
  readonly MainWindow w; readonly Model m; readonly ScrollViewer scroll = new() { HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled };
  public DrawerRoom(MainWindow w) {
    this.w = w; m = w.Model; Children.Add(scroll); Show();
    // The empty library looks like a place to type, so it is one. The first letter goes in with the new page, before the page can be given the next one, so none overtakes another.
    CharacterReceived += (_, e) => { if (begun || m.Pieces.Count > 0 || !m.Loaded || e.Character <= ' ' || char.IsControl(e.Character) || FocusManager.GetFocusedElement(XamlRoot) is TextBox) return; begun = true; e.Handled = true; m.Begin("story", e.Character.ToString()); if (m.Screen == Screen.Drawer) begun = false; };
  }
  bool begun, owed = true;      // the first piece has not had the keyboard yet
  public void Show() {
    if (m.Pieces.Count == 0) { scroll.Content = m.Loaded ? Empty() : null; return; }
    var y = scroll.VerticalOffset; Button? lead = null;
    // Showing the list again takes the keyboard back only if it was here, not from a menu or button one has gone to meanwhile. It goes to the piece that had it.
    var here = owed; string? held = null; for (var x = scroll.XamlRoot == null ? null : FocusManager.GetFocusedElement(scroll.XamlRoot) as DependencyObject; x != null && x != scroll; x = VisualTreeHelper.GetParent(x)) if (x is Button b) held = AutomationProperties.GetAutomationId(b);
    if (scroll.XamlRoot != null && FocusManager.GetFocusedElement(scroll.XamlRoot) is DependencyObject at) for (DependencyObject? x = at; x != null && !here; x = VisualTreeHelper.GetParent(x)) here = x == scroll;
    var s = new StackPanel { Spacing = 14, MaxWidth = 860, Padding = new(32, 12, 32, 48) }; var open = m.Pieces.Where(p => !p.Project.Finished).ToList();
    foreach (var p in open) { var r = Row(p, p == open[0]); lead ??= r; s.Children.Add(r); }
    if (m.Pieces.Count > open.Count) { s.Children.Add(Ui.Text("Finished", "SubtitleTextBlockStyle", true).Pad(4, 18, 0, 0)); foreach (var p in m.Pieces.Where(p => p.Project.Finished)) s.Children.Add(Row(p, false)); }
    if (m.Trashed > 0) { var t = Ui.Link("Trash", () => _ = Dialogs.Trash(w, m)).Id("trash", m.Trashed == 1 ? "Trash, 1 piece" : $"Trash, {m.Trashed} pieces"); s.Children.Add(t.Pad(0, 14, 0, 0)); }
    if (held != null && s.Children.OfType<Button>().FirstOrDefault(q => AutomationProperties.GetAutomationId(q) == held) is { } same) lead = same;
    scroll.Content = s; if (y > 0) scroll.ChangeView(null, y, null, true); if (lead == null || !here) return;
    owed = true; due = lead; if (IsLoaded) Give(); lead.Loaded += (_, _) => Give();
  }
  Button? due;
  /// Gives the piece the keyboard at once, not a moment later: by then one may have gone to a button, and would be pulled away from it.
  public void Give() {
    if (!owed || due == null || XamlRoot == null) return; UpdateLayout();
    if (FocusManager.GetFocusedElement(XamlRoot) is TextBox || due.Focus(FocusState.Programmatic)) owed = false;
  }
  StackPanel Empty() {
    var kinds = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center };
    foreach (var k in new[] { "story", "article", "script", "screenplay" }) { var b = Ui.Button(Say.Kind(k), () => m.Begin(k)).Id("new." + k); b.Padding = new(20, 8, 20, 8); kinds.Children.Add(b); }
    var c = Papers.Colors("office", m.Dark, null, m.Strong); var t = Sheets.Voice("Start with one line", m.Prefs.Paper, 40, c.Ink); t.TextAlignment = TextAlignment.Center; var line = Ui.Subtle(t, () => m.Begin("story")).Id("drawer.first", "Start with one line"); line.HorizontalAlignment = HorizontalAlignment.Center;
    var drop = Ui.Text("Or drop an old draft here.", quiet: true); drop.TextAlignment = TextAlignment.Center;
    var s = Ui.Column(24, line, kinds, drop); s.HorizontalAlignment = HorizontalAlignment.Center; s.Margin = new(24, 160, 24, 40); kinds.Loaded += (_, _) => (kinds.Children[0] as Control)?.Focus(FocusState.Programmatic); return s;
  }
  Button Row(Piece p, bool first) {
    var x = p.Project; var paper = m.PaperOf(x); var c = Papers.Colors(paper, m.Dark, null, m.Strong); double size = x.Finished ? 20 : first ? 32 : 26; var when = $"{Say.Words(p.Words)}, {(x.Finished ? "finished" : Say.Left(x.Modified))}";
    var line = Sheets.Voice(p.LastLine == "" ? "…" : p.LastLine, paper, size, c.Ink); line.MaxLines = 4; line.TextTrimming = TextTrimming.WordEllipsis; line.LineHeight = size * 1.35;
    if (Styler.Rtl(p.LastLine, new(0, p.LastLine.Length)) == true) line.FlowDirection = FlowDirection.RightToLeft;
    var words = Ui.Column(first ? 14 : 10, line); if (p.Next is { } n) words.Children.Add(Sheets.Voice("And then: " + n, paper, 16, c.Faint, true));
    var foot = new TextBlock { TextTrimming = TextTrimming.CharacterEllipsis, Foreground = c.Faint.Brush, FontSize = 14 }; foot.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = x.Title, FontWeight = Microsoft.UI.Text.FontWeights.SemiBold, Foreground = c.Ink.Brush }); foot.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = "   " + when }); words.Children.Add(foot);
    var g = new Grid { ColumnSpacing = 24, Padding = new(paper == "exercisebook" ? 44 : 32, first ? 28 : x.Finished ? 16 : 22, 28, first ? 28 : x.Finished ? 16 : 22) }; g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); g.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); g.Children.Add(words);
    if (p.Panels.LastOrDefault() is { } art) { double h = first ? 140 : x.Finished ? 84 : 108; g.Children.Add(PanelView.Make(art, m.PanelFolder(x.Id), h * 0.75).At(0, 1)); }
    var b = new Button { Content = Sheets.Make(paper, m.Dark, g), Padding = new(0), HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch, BorderThickness = new(0), CornerRadius = new(paper == "bluescreen" ? 12 : paper == "onebit" ? 0 : 6) }.Id("piece." + x.Id, $"{x.Title}, {when}. Last line: {p.LastLine}");
    b.Click += (_, _) => m.Open(x.Id, p.Caret);
    b.ContextFlyout = Ui.Menu(Ui.Item("Continue Writing", () => m.Open(x.Id, p.Caret)), new MenuFlyoutSeparator(), Ui.Item(x.Finished ? "Mark as Unfinished" : "Mark as Finished", () => m.Finish(x.Id, !x.Finished)), Ui.Item("Rename…", async () => { if (await Dialogs.Ask(w, "Rename", "Title", x.Title, "Rename") is { } t) m.Rename(t, x.Id); }), Ui.Item("Show History…", () => _ = Dialogs.History(w, m, x)), new MenuFlyoutSeparator(), Ui.Item("Move to Trash…", () => w.ToTrash(x)));
    return b;
  }
}

/// Windows' own dialogs.
static class Dialogs {
  static bool open; public static bool Open => open;
  static async Task<ContentDialogResult> Show(MainWindow w, ContentDialog d) {
    if (open) return ContentDialogResult.None; open = true;
    d.XamlRoot = w.Root; d.RequestedTheme = ((FrameworkElement)w.Content).ActualTheme; d.Style = (Style)Application.Current.Resources["DefaultContentDialogStyle"];
    try { return await d.ShowAsync(); } finally { open = false; if (w.Model.Screen == Screen.Writing) w.Model.FocusText(); }
  }
  static void Wide(ContentDialog d, double width) { d.Resources["ContentDialogMaxWidth"] = width + 60; d.Resources["ContentDialogMaxHeight"] = 900.0; }
  public static async Task<bool> Sure(MainWindow w, string title, string text, string yes, string no) => await Show(w, new() { Title = title, Content = Ui.Text(text), PrimaryButtonText = yes, CloseButtonText = no, DefaultButton = ContentDialogButton.Close }) == ContentDialogResult.Primary;
  public static async Task<string?> Ask(MainWindow w, string title, string name, string text, string yes) {
    var t = new TextBox { Text = text, Header = name }.Id("ask"); t.Loaded += (_, _) => { t.Focus(FocusState.Programmatic); t.SelectAll(); };
    return await Show(w, new() { Title = title, Content = t, PrimaryButtonText = yes, CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Primary }) == ContentDialogResult.Primary ? t.Text : null;
  }
  public static async Task About(MainWindow w) {
    var v = typeof(Dialogs).Assembly.GetName().Version;
    await Show(w, new() { Title = "And Then", CloseButtonText = "Close", DefaultButton = ContentDialogButton.Close, Content = new ScrollViewer { Content = Ui.Column(10, Ui.Text($"Version {v?.ToString(3)} for Windows"), Ui.Text("Klee One by Fontworks and Nanum Pen Script by Sandoll are included under the SIL Open Font License 1.1. The dictionary is Open English WordNet, CC BY 4.0, which grew from Princeton WordNet. Voice notes are written down by TinyASR, Apache License 2.0, with Silero VAD, MIT. Windows App SDK and .NET are by Microsoft, and the Swift runtime is by the Swift project; their licences are in the Licences folder beside the program.", quiet: true)) } });
  }
  public static async Task Trash(MainWindow w, Model m) {
    var list = new StackPanel { Spacing = 4 };
    void Fill() {
      list.Children.Clear(); var all = Core.Now("trashed")!.AsArray(); if (all.Count == 0) { list.Children.Add(Ui.Text("The trash is empty.", quiet: true)); return; }
      foreach (var t in all) { var entry = t.Text("entry"); var name = t.Text("title"); list.Children.Add(Ui.Ends(Ui.Column(0, Ui.Strong(name), Ui.Quiet($"{Say.Words((int)t!["words"]!)}, moved here {Say.When(Say.Date((double)t["date"]!))}")), Ui.Button("Put Back", () => { m.PutBack(entry); Fill(); }).Id("back." + entry, "Put back " + name)).Pad(0, 6, 0, 6)); }
    }
    Fill(); await Show(w, new() { Title = "Trash", CloseButtonText = "Done", DefaultButton = ContentDialogButton.Close, Content = Ui.Column(12, new ScrollViewer { Content = list, MaxHeight = 380, MinWidth = 420 }, Ui.Quiet("And Then never empties the trash.")) });
  }
  public static async Task History(MainWindow w, Model m, Project p) {
    List<Snapshot> all; try { all = Core.Now("snapshots", new { id = p.Id }).To<List<Snapshot>>(); } catch (CoreError e) { m.Speak(e.Message); return; }
    var c = Papers.Colors(m.PaperOf(p), m.Dark, null, m.Strong); var text = Sheets.Voice("", m.PaperOf(p), 17, c.Ink); text.IsTextSelectionEnabled = true; text.LineHeight = 27;
    var list = new ListView { Width = 230, Height = 440, SelectionMode = ListViewSelectionMode.Single }.Id("versions", "Versions"); Snapshot? pick = null;
    foreach (var s in all) list.Items.Add(new ListViewItem { Tag = s, Padding = new(12, 8, 12, 8), Content = Ui.Column(0, Ui.Text(Say.When(Say.Date(s.Date))), Ui.Quiet(Say.Words(s.Words) + (s.Reason == "" ? "" : ", " + char.ToLower(s.Reason[0]) + s.Reason[1..]))) });
    var g = new Grid { ColumnSpacing = 16 }; g.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); g.Children.Add(list);
    g.Children.Add(new Border { Background = c.Page.Brush, CornerRadius = new(4), BorderBrush = Rgb.Black.Faded(0.12), BorderThickness = new(1), Width = 520, Height = 440, Child = new ScrollViewer { Padding = new(28), Content = text } }.At(0, 1));
    var d = new ContentDialog { Title = $"History of “{p.Title}”", Content = all.Count == 0 ? Ui.Text("There are no earlier versions yet. And Then keeps versions as you write.") : Ui.Column(12, g, Ui.Quiet("Going back keeps the current version here too.")), PrimaryButtonText = all.Count == 0 ? "" : "Restore", CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Primary }; Wide(d, 800);
    list.SelectionChanged += (_, _) => { pick = (list.SelectedItem as FrameworkElement)?.Tag as Snapshot; try { text.Text = pick == null ? "" : (string)Core.Now("snapshotText", new { id = p.Id, snapshot = pick })!; } catch (CoreError e) { text.Text = e.Message; } }; if (all.Count > 0) list.SelectedIndex = 0;
    if (await Show(w, d) == ContentDialogResult.Primary && pick != null) m.Restore(pick, p);
  }
}
