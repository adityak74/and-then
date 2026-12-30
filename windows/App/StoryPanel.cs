using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Windows.System;

namespace AndThen;

/// The living story: who is in it, what happened, what is still open. The core decides everything it says; this only shows it.
partial class StoryPanel : Grid {
  readonly Model m; readonly ScrollViewer scroll = new() { HorizontalScrollBarVisibility = ScrollBarVisibility.Disabled }; readonly Grid foot = new();
  readonly HashSet<string> quotes = [], open = [], ideas = []; string? editing; string at = "", addAs = "fact"; bool allQuestions, busy, due;
  public StoryPanel(Model m) {
    this.m = m; this.Id("story.panel", "Story"); RowDefinitions.Add(new() { Height = new(1, GridUnitType.Star) }); RowDefinitions.Add(new() { Height = GridLength.Auto }); Children.Add(scroll.At(0)); Children.Add(foot.At(1));
  }
  void Do(object o) => m.StoryDo(o);
  public void Show() {
    if (busy) { due = true; return; }                       // never under someone's fingers
    var o = m.Story; if (o == null) { scroll.Content = null; return; }
    var y = scroll.VerticalOffset; var e = o["element"]; var where = e.Text("id"); if (where != at) { at = where; editing = null; y = 0; }
    var s = new StackPanel { Spacing = 24, Padding = new(20, 14, 20, 24) }; if (e != null) Element(s, o, e); else Overview(s, o);
    scroll.Content = s; if (y > 0) scroll.ChangeView(null, y, null, true); Foot(o);
  }
  void Foot(JsonObject o) {
    foot.Children.Clear(); var a = o.Text("activity"); var problem = o.Text("problem");
    if (a == "catchingUp") { var b = new ProgressBar { Value = (double?)o["done"] ?? 0, Maximum = 1, Width = 70 }; AutomationProperties.SetName(b, "Reading the draft"); foot.Children.Add(Ui.Ends(Ui.Row(10, b, Ui.Quiet("Reading")), Ui.Button("Stop", () => Do(new { @do = "stop" })).Id("story.stop"))); }
    else if (a == "thinking") foot.Children.Add(Ui.Ends(Ui.Row(10, new ProgressRing { Width = 16, Height = 16 }, Ui.Quiet("Thinking")), Ui.Button("Stop", () => Do(new { @do = "stop" })).Id("story.stop")));
    else if (a == "idle" && problem != "") foot.Children.Add(Ui.Ends(Ui.Quiet(problem), Ui.Button("Try Again", () => Do(new { @do = "tryAgain" })).Id("story.retry")));
    foot.Padding = foot.Children.Count > 0 ? new(20, 8, 12, 12) : new(0);
  }
  static StackPanel Part(string title, params IEnumerable<UIElement> all) { var t = Ui.Strong(title); AutomationProperties.SetHeadingLevel(t, AutomationHeadingLevel.Level2); return Ui.Column(12, [t, .. all]); }
  static JsonArray List(JsonNode o, string k) => o[k] as JsonArray ?? [];
  Expander Fold(string title, string id, IEnumerable<UIElement> all) { var x = new Expander { Header = title, IsExpanded = open.Contains(id), HorizontalAlignment = HorizontalAlignment.Stretch, HorizontalContentAlignment = HorizontalAlignment.Stretch, Content = Ui.Column(12, [.. all]) }.Id("story.fold." + id); x.Expanding += (_, _) => open.Add(id); x.Collapsed += (_, _) => open.Remove(id); return x; }

  void Overview(StackPanel s, JsonObject o) {
    var article = (bool)o["article"]!; var unread = (int)o["unread"]!; var idle = o.Text("activity") == "idle";
    var unreadPart = Ui.Column(8, Ui.Text($"{unread:N0} words here haven’t been read yet.", quiet: true), Ui.Button("Read the Draft", () => Do(new { @do = "catchUp" })).Id("story.catchup", "Read the whole draft"));
    if ((bool)o["empty"]!) { s.Children.Add(unread > 400 && idle ? unreadPart : Ui.Text(article ? "Keep writing. The people, claims and open questions in your piece will gather here." : "Keep writing. The people, places and open questions in your story will gather here.", quiet: true)); s.Children.Add(AddElement(o)); return; }
    if (unread > 400 && idle) s.Children.Add(unreadPart);
    foreach (var k in List(o, "kinds")) { var some = List(o, "cast").Where(e => e.Text("kind") == k.Text("id")).ToList(); if (some.Count > 0) s.Children.Add(Part(k.Text("plural"), Ui.Column(2, [.. some.Select(e => Who(e!))]))); }
    s.Children.Add(AddElement(o));
    if (List(o, "events") is { Count: > 0 } ev) s.Children.Add(Part(article ? "What Happened" : "Events", ev.Select(e => Row(e!))));
    JsonArray q = List(o, "questions"), done = List(o, "answered");
    if (q.Count + done.Count > 0) {
      var p = Part("Open Questions", (allQuestions ? q : q.Take(6)).Select(e => Row(e!))); if (q.Count == 0) p.Children.Add(Ui.Text("Nothing is open.", quiet: true)); if (!allQuestions && q.Count > 6) p.Children.Add(Ui.Link($"Show All {q.Count}", () => { allQuestions = true; Show(); }).Id("story.questions.all"));
      if (done.Count > 0) p.Children.Add(Fold("Answered", "answered", done.Select(e => Row(e!)))); s.Children.Add(p);
    }
    if (List(o, "whole") is { Count: > 0 } whole) s.Children.Add(Part("The Whole Piece", whole.Select(e => Row(e!))));
    if (ideas.Contains("") && List(o, "ideas") is { Count: > 0 } id) s.Children.Add(Part("Possibilities", id.Select(e => Row(e!))));
    if (List(o, "clashes") is { Count: > 0 } clash) s.Children.Add(Part("Doesn’t Agree", clash.Select(c => (UIElement)Ui.Column(6, Ui.Text(c.Text("text")), Quote(c.Text("first")), Quote(c.Text("second")), Ui.Button("It’s Intended", () => Do(new { @do = "dismiss", id = c.Text("id") }))))));
    var works = List(o, "working"); var ask = o["mentor"]; var none = works.Count == 0 && ask == null; var mentor = Part("Second Reader"); if (none) mentor.Children.Add(Ui.Text("What is working, one question, and anything that doesn’t agree.", quiet: true));
    foreach (var x in works) mentor.Children.Add(Ui.Column(6, Quote(x.Text("quote")), Ui.Text(x.Text("text"), select: true))); if (ask != null) mentor.Children.Add(Row(ask));
    var read = Ui.Button(none ? "Ask for a Reading" : "Read Again", () => Do(new { @do = "mentor" })).Id("story.mentor.ask", none ? "Ask for a reading" : "Read the draft again"); var maybe = Ui.Button("Possibilities", () => { if (List(o, "ideas").Count == 0) Do(new { @do = "possibilities" }); ideas.Add(""); Show(); }).Id("story.ideas", "Ask for possibilities for the whole piece"); read.IsEnabled = maybe.IsEnabled = idle; mentor.Children.Add(Ui.Row(8, read, maybe)); s.Children.Add(mentor);
    if (List(o, "gone") is { Count: > 0 } gone) s.Children.Add(Fold("No Longer on the Page", "gone", gone.Select(e => Who(e!))));
    if (List(o, "aside") is { Count: > 0 } away) s.Children.Add(Fold("Put Aside", "aside", away.Select(x => (UIElement)Ui.Ends(Ui.Text(x.Text("text"), quiet: true), Ui.Link("Bring Back", () => Do(new { @do = "restore", id = x.Text("id") }))))));
  }
  FrameworkElement AddElement(JsonObject o) {
    if (editing?.StartsWith("new:") == true) { var kind = editing[4..]; return Field("Name", "", t => Do(new { @do = "addElement", kind, text = t })); }
    var b = new DropDownButton { Content = "Add" }.Id("story.add", "Add someone or something"); b.Flyout = Ui.Menu([.. List(o, "kinds").Select(k => (MenuFlyoutItemBase)Ui.Item(k.Text("title"), () => { editing = "new:" + k.Text("id"); Show(); }))]); return b;
  }
  Button Who(JsonNode e) {
    var id = e.Text("id"); var kept = (bool)e["kept"]!; var name = Ui.Strong(e.Text("name")); var line = Ui.Quiet(e.Text("line")); line.MaxLines = 2; line.TextTrimming = TextTrimming.CharacterEllipsis;
    FrameworkElement pic = e.Text("kind") == "person" ? new PersonPicture { Width = 32, Height = 32, Initials = e.Text("initials"), DisplayName = "" } : new Border { Width = 32, Height = 32, Child = Ui.Icon(Glyph(e.Text("kind"))) }; AutomationProperties.SetAccessibilityView(pic, AccessibilityView.Raw);
    var g = new Grid { ColumnSpacing = 12 }; g.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); g.Children.Add(pic.At()); g.Children.Add(Ui.Column(0, name, line.Text == "" ? null : line).At(0, 1));
    var b = Ui.Subtle(g, () => Do(new { @do = "select", to = id })).Id("story.element." + id, $"{e.Text("name")}. {e.Text("line")}"); b.HorizontalAlignment = HorizontalAlignment.Stretch; b.HorizontalContentAlignment = HorizontalAlignment.Stretch; b.Padding = new(8, 6, 8, 6); b.Margin = new(-8, 0, -8, 0);
    b.ContextFlyout = Ui.Menu(kept ? null : Ui.Item("Keep", () => Do(new { @do = "keep", id })), Ui.Item("Put Aside", () => Do(new { @do = "putAside", id }))); return b;
  }
  static string Glyph(string kind) => kind switch { "place" => "\uE707", "thing" => "\uE7B8", "idea" => "\uEA80", _ => "\uE77B" };

  void Element(StackPanel s, JsonObject o, JsonNode e) {
    var id = e.Text("id"); var name = e.Text("name"); var kept = (bool)e["kept"]!; var others = List(e, "others");
    var more = Ui.Symbol("\uE712", "More", () => { });
    more.Flyout = Ui.Menu(Ui.Item("Rename…", () => { editing = "name"; Show(); }), Ui.Item("Edit Description…", () => { editing = "line"; Show(); }), others.Count > 0 ? Ui.Sub("Merge Into", [.. others.Select(x => (MenuFlyoutItemBase)Ui.Item(x.Text("name"), () => Merge(id, name, x.Text("id"), x.Text("name"))))]) : null, new MenuFlyoutSeparator(), kept ? null : Ui.Item("Keep", () => Do(new { @do = "keep", id })), Ui.Item("Put Aside", () => Do(new { @do = "putAside", id })));
    s.Children.Add(Ui.Ends(Ui.Subtle(Ui.Row(6, Ui.Icon("\uE72B", 12), new TextBlock { Text = "Story" }), () => Do(new { @do = "select" })).Id("story.back", "Back to the story"), more).Pad(-10, 0, 0, 0));
    var top = Ui.Column(8, editing == "name" ? Field("Name", name, t => Do(new { @do = "rename", id, text = t })) : Ui.Text(name, "SubtitleTextBlockStyle", select: true), editing == "line" ? Field("Description", e.Text("line"), t => Do(new { @do = "describe", id, text = t })) : e.Text("line") is { Length: > 0 } l ? Ui.Text(l, quiet: true, select: true) : null);
    if (List(e, "aliases") is { Count: > 0 } al) top.Children.Add(Ui.Quiet("Also " + string.Join(", ", al.Select(x => (string)x!)))); if (!kept) top.Children.Add(Ui.Row(8, Ui.Button("Keep", () => Do(new { @do = "keep", id })).Id("story.keep", "Keep " + name), Ui.Button("Put Aside", () => Do(new { @do = "putAside", id })).Id("story.aside", $"Put {name} aside"))); s.Children.Add(top);
    foreach (var x in List(e, "same")) s.Children.Add(Ui.Column(8, Ui.Strong("Perhaps the same as " + x.Text("other")), x.Text("text") == "" ? null : Ui.Text(x.Text("text"), quiet: true), x.Text("quote") == "" ? null : Quote(x.Text("quote")), Ui.Row(8, Ui.Button("Same", () => Do(new { @do = "confirm", id = x.Text("id") })).Id("story.same.yes"), Ui.Button("Not the Same", () => Do(new { @do = "dismiss", id = x.Text("id") })).Id("story.same.no"))));
    if (List(e, "ties") is { Count: > 0 } ties) s.Children.Add(Part("Relationships", ties.Select(t => { var b = Who(t!["other"]!); AutomationProperties.SetName(b, $"{t["other"].Text("name")}. {t.Text("text")}"); return (UIElement)Ui.Column(0, b, Ui.Quiet(((bool)t["certain"]! ? "" : "Perhaps ") + t.Text("text")).Pad(44, 0, 0, 0)); })));
    var add = new TextBox { PlaceholderText = addAs == "question" ? "Add a question" : addAs == "look" ? "Add how it looks" : "Add something you know" }.Id("story.addition", "Add"); add.KeyDown += (_, k) => { if (k.Key == VirtualKey.Enter && add.Text.Trim() is { Length: > 0 } t) { k.Handled = true; add.Text = ""; Do(new { @do = "add", @as = addAs, to = id, text = t }); } }; Guard(add);
    var kind = new ComboBox { MinWidth = 100 }.Id("story.addition.kind", "What kind"); foreach (var (v, t) in new[] { ("fact", "Fact"), ("look", "Look"), ("question", "Question") }) { kind.Items.Add(new ComboBoxItem { Content = t, Tag = v }); if (v == addAs) kind.SelectedIndex = kind.Items.Count - 1; } kind.SelectionChanged += (_, _) => { addAs = (string)((ComboBoxItem)kind.SelectedItem).Tag; add.PlaceholderText = addAs == "question" ? "Add a question" : addAs == "look" ? "Add how it looks" : "Add something you know"; };
    s.Children.Add(Part("History", [.. List(e, "history").Select(x => Row(x!)), add, kind]));
    var id2 = List(e, "ideas"); if (ideas.Contains(id) && id2.Count > 0) s.Children.Add(Part("Possibilities", id2.Select(x => Row(x!)))); else { var b = Ui.Button("Show Possibilities", () => { ideas.Add(id); if (id2.Count == 0) Do(new { @do = "possibilities", to = id }); Show(); }).Id("story.ideas"); b.IsEnabled = o.Text("activity") == "idle"; s.Children.Add(b); }
  }
  async void Merge(string id, string name, string into, string other) {
    var d = new ContentDialog { XamlRoot = XamlRoot, RequestedTheme = ActualTheme, Style = (Style)Application.Current.Resources["DefaultContentDialogStyle"], Title = $"Merge {name} into {other}?", Content = Ui.Text("Everything known about both comes together under one name. This can’t be undone."), PrimaryButtonText = "Merge", CloseButtonText = "Cancel", DefaultButton = ContentDialogButton.Close };
    if (await d.ShowAsync() == ContentDialogResult.Primary) Do(new { @do = "merge", id, to = into });
  }

  /// One statement. Its mark and its words say how sure it is; colour only repeats it.
  UIElement Row(JsonNode e) {
    var id = e.Text("id"); var quote = e.Text("quote"); var text = e.Text("text"); var s = new StackPanel { Spacing = 5 }; if (e.Text("caption") is { Length: > 0 } c) s.Children.Add(Ui.Quiet(c));
    if (editing == id) s.Children.Add(Field("Text", text, t => Do(new { @do = "edit", id, text = t }))); else {
      var t = Ui.Text(text, quiet: (bool)e["quiet"]!); if (quote == "") s.Children.Add(t); else { var b = Ui.Subtle(t, () => { if (!quotes.Remove(id)) quotes.Add(id); Show(); }).Id("story.entry." + id, (e.Text("label") is { Length: > 0 } l ? l + ". " : "") + text).Tip(quotes.Contains(id) ? "Hide the words this rests on" : "Show the words this rests on"); b.Padding = new(6, 3, 6, 3); b.Margin = new(-6, -3, -6, -3); b.HorizontalAlignment = HorizontalAlignment.Stretch; b.HorizontalContentAlignment = HorizontalAlignment.Left; s.Children.Add(b); }
    }
    if (quotes.Contains(id) && quote != "") s.Children.Add(Quote(quote, (bool)e["onPage"]!)); if (e["answer"] is { } a) { s.Children.Add(Ui.Text(a.Text("text"))); if (a.Text("quote") is { Length: > 0 } q) s.Children.Add(Quote(q)); }
    if (e.Text("decide") is { Length: > 0 } yes) s.Children.Add(Ui.Row(8, Ui.Button(yes, () => Do(new { @do = "confirm", id })).Id("story.confirm." + id, $"{yes}: {text}"), Ui.Button("Dismiss", () => Do(new { @do = "dismiss", id })).Id("story.dismiss." + id, $"Dismiss: {text}")));
    var mark = Ui.Icon(e.Text("mark") switch { "open" => "\uE9CE", "answered" => "\uE73E", "guess" => "\uEA3A", "yours" => "\uE70F", _ => "\uE915" }, 11); mark.VerticalAlignment = VerticalAlignment.Top; mark.Margin = new(0, 5, 0, 0); mark.Opacity = 0.72; AutomationProperties.SetAccessibilityView(mark, AccessibilityView.Raw);
    var g = new Grid { ColumnSpacing = 10, Background = new Microsoft.UI.Xaml.Media.SolidColorBrush(Microsoft.UI.Colors.Transparent) }; g.ColumnDefinitions.Add(new() { Width = new(14) }); g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); g.Children.Add(mark.At()); g.Children.Add(s.At(0, 1));
    var about = e["about"]; g.ContextFlyout = Ui.Menu(quote != "" ? Ui.Item("Show in Draft", () => m.ShowWords(quote), on: (bool)e["onPage"]!) : null, about != null ? Ui.Item("Open " + about.Text("name"), () => Do(new { @do = "select", to = about.Text("id") })) : null, Ui.Item("Edit…", () => { editing = id; Show(); }), new MenuFlyoutSeparator(), Ui.Item("Dismiss", () => Do(new { @do = "dismiss", id })));
    return e.Text("chapter") is { Length: > 0 } ch ? Ui.Column(12, Ui.Quiet(ch), g) : g;
  }
  FrameworkElement Quote(string words, bool there = true) {
    var t = Ui.Text($"“{words}”"); t.FontStyle = Windows.UI.Text.FontStyle.Italic; if (!there) { t.Opacity = 0.72; return t; }
    var b = Ui.Subtle(t, () => m.ShowWords(words)).Tip("Show in Draft"); AutomationProperties.SetName(b, $"Show in draft: {words}"); b.Padding = new(8, 4, 8, 4); b.HorizontalContentAlignment = HorizontalAlignment.Left; return b;
  }
  TextBox Field(string name, string text, Action<string> done) {
    var t = new TextBox { Text = text, TextWrapping = TextWrapping.Wrap }.Id("story.field", name); void End(bool keep) { var v = t.Text.Trim(); editing = null; busy = false; if (keep && v != "" && v != text) done(v); Show(); }
    t.KeyDown += (_, e) => { if (e.Key is VirtualKey.Enter or VirtualKey.Escape) { e.Handled = true; End(e.Key == VirtualKey.Enter); } }; t.Loaded += (_, _) => { t.Focus(FocusState.Programmatic); t.SelectAll(); }; Guard(t); return t;
  }
  void Guard(TextBox t) { t.GotFocus += (_, _) => busy = true; t.LostFocus += (_, _) => { busy = false; if (due) { due = false; DispatcherQueue.Later("Story", Show); } }; }
}
