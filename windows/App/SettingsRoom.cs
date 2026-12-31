using System.Text.Json.Nodes;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Documents;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;

namespace AndThen;

/// Settings: one page, four short parts, in plain words.
partial class SettingsRoom : Grid {
  readonly MainWindow w; readonly Model m; Prefs P => m.Prefs;
  readonly StackPanel all = new() { Spacing = 6, MaxWidth = 760, Padding = new(32, 12, 32, 48) }, assistant = new() { Spacing = 6 }, sync = new() { Spacing = 6 };
  CancellationTokenSource? asking, browser; bool? signedIn; string? account, inside, page, error; JsonArray? models;

  public SettingsRoom(MainWindow w) {
    this.w = w; m = w.Model; Children.Add(new ScrollViewer { Content = all });
    Head("Writing"); Writing(); Head("Assistant"); all.Children.Add(assistant); Assistant(); Head("Sync"); all.Children.Add(sync); Sync(); if (P.Sync == "drive") Look(); Head("Agents"); Agents();
    Unloaded += (_, _) => { asking?.Cancel(); browser?.Cancel(); };
  }
  void Head(string s) { var t = Ui.Text(s, "SubtitleTextBlockStyle"); AutomationProperties.SetHeadingLevel(t, AutomationHeadingLevel.Level1); all.Children.Add(t.Pad(2, 22, 0, 6)); }
  static Border Card(string title, string? about, FrameworkElement? control) {
    var words = Ui.Column(2, title == "" ? null : Ui.Text(title), about == null ? null : Ui.Quiet(about)); if (control != null && title != "" && AutomationProperties.GetName(control) == "") AutomationProperties.SetName(control, title);
    return new() { Background = Ui.Theme("CardBackgroundFillColorDefaultBrush"), BorderBrush = Ui.Theme("CardStrokeColorDefaultBrush"), BorderThickness = new(1), CornerRadius = new(4), Padding = new(16, 12, 16, 12), MinHeight = 60, Child = control == null ? words : Ui.Ends(words, control) };
  }
  static ToggleSwitch Switch(bool on, Action<bool> set) { var t = new ToggleSwitch { IsOn = on, OnContent = "", OffContent = "", MinWidth = 0 }; t.Toggled += (_, _) => set(t.IsOn); return t; }
  static ComboBox Choice(IEnumerable<(string Id, string Label)> of, string now, Action<string> set) {
    var c = new ComboBox { MinWidth = 180 }; foreach (var (id, l) in of) { c.Items.Add(new ComboBoxItem { Content = l, Tag = id }); if (id == now) c.SelectedIndex = c.Items.Count - 1; }
    c.SelectionChanged += (_, _) => { if (c.SelectedItem is ComboBoxItem i) set((string)i.Tag); }; return c;
  }

  void Writing() {
    all.Children.Add(Card("Page", "What you write on. The app around it follows Windows.", Choice(Papers.All.Select(p => (p, Papers.Label(p))), P.Paper, m.Choose).Id("set.page")));
    all.Children.Add(Card("Font", null, Choice([("", "The Page’s Own"), .. Papers.Faces.Select(f => (f.Family, f.Name))], P.Face, v => { P.Face = v; m.Dress(); }).Id("set.font")));
    var said = Ui.Quiet($"{P.TextScale:P0}"); said.MinWidth = 40; var s = new Slider { Minimum = 80, Maximum = 160, StepFrequency = 10, Value = P.TextScale * 100, Width = 180 }.Id("set.size", "Text size"); s.ValueChanged += (_, e) => { P.TextScale = e.NewValue / 100; said.Text = $"{P.TextScale:P0}"; m.Dress(); };
    all.Children.Add(Card("Text Size", null, Ui.Row(12, s, said)));
    all.Children.Add(Card("Keep Track of the Story", "After a pause, your assistant reads what is new. People, places and open questions gather in Story.", Switch(P.ReadAlong, v => { P.ReadAlong = v; m.StoryDo(new { @do = "readsAlong", on = v }); }).Id("set.story")));
    all.Children.Add(Card("Draw While I Write", "After a pause, draws the passage you are writing while the strip is showing.", Switch(P.AutoDraw, v => P.AutoDraw = v).Id("set.draw")));
    all.Children.Add(Card("Voice Notes In", "Your computer writes them down by itself. The recording is never sent to an assistant.", Choice(Core.Now("languages")!["all"]!.AsArray().Select(l => (l.Text("id"), l.Text("label"))), P.VoiceLanguage, v => P.VoiceLanguage = v).Id("set.voice")));
    all.Children.Add(Card("Tag Voice Notes", "Your assistant reads the words of a voice note and gives it a few tags.", Switch(P.TagVoices, v => P.TagVoices = v).Id("set.tags")));
    all.Children.Add(Card("Look for New Versions", "Asks GitHub for the newest version when And Then opens and once an hour. Nothing is installed until you say so.", Switch(P.Updates, v => P.Updates = v).Id("set.updates")));
  }

  // MARK: Assistant

  static TextBlock Linked(string before, string label, string url, string after) { var t = Ui.Quiet(""); t.Opacity = 1; t.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = before }); var h = new Hyperlink { NavigateUri = new(url) }; h.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = label }); t.Inlines.Add(h); t.Inlines.Add(new Microsoft.UI.Xaml.Documents.Run { Text = after }); return t; }
  void Assistant() {
    var x = P.Model; assistant.Children.Clear();
    assistant.Children.Add(Card("Assistant", "It never types into your draft.", Choice([("claude", "Claude"), ("codex", "Codex"), ("local", "On This PC"), ("custom", "Custom Command")], x.Provider, v => { if (v == x.Provider) return; P.SetModel(s => { s.Provider = v; s.Model = v == "claude" ? "opus" : ""; }); models = null; Assistant(); }).Id("set.assistant")));
    void Typed(string title, string about, string now, string hint, Action<string> set, string id) { var t = new TextBox { Text = now, PlaceholderText = hint, Width = 240 }.Id(id, title); t.LostFocus += (_, _) => { if (t.Text != now) { now = t.Text; set(t.Text.Trim()); Status(); } }; t.KeyDown += (_, e) => { if (e.Key == Windows.System.VirtualKey.Enter) { e.Handled = true; now = t.Text; set(t.Text.Trim()); Status(); } }; assistant.Children.Add(Card(title, about == "" ? null : about, t)); }
    if (x.Provider == "custom") Typed("Command", "It gets the request on standard input and answers with JSON on standard output.", x.CustomCommand, "my-model --json", v => P.SetModel(s => s.CustomCommand = v), "set.command");
    else if (x.Provider == "local") {
      var list = (models ?? []).Select(o => (o.Text("name"), $"{o.Text("name")}  ({(double)o!["size"]! / 1e9:0.0} GB)")).ToList(); if (!list.Any(o => o.Item1 == x.Model)) list.Insert(0, (x.Model, x.Model == "" ? "None" : x.Model));
      assistant.Children.Add(Card("Model", null, Choice(list, x.Model, v => { P.SetModel(s => s.Model = v); Assistant(); }).Id("set.model")));
      if (models?.FirstOrDefault(o => o.Text("name") == x.Model)?["thinks"] is { } th && (bool)th) assistant.Children.Add(Card("Think First", "Slower, and often better.", Switch(x.Think ?? false, v => P.SetModel(s => s.Think = v))));
      assistant.Children.Add(Card("Drawings", "Small models draw poorly.", Choice([("", "None"), ("local", "The Same Model"), ("claude", "Claude"), ("codex", "Codex")], x.Artist ?? "", v => P.SetModel(s => s.Artist = v == "" ? null : v)).Id("set.artist")));
      assistant.Children.Add(Linked("Runs with ", "Ollama", "https://ollama.com/download", ". Your words stay on this PC. A model here cannot look facts up.").Pad(2, 4, 0, 0));
    } else Typed("Model", "Leave it empty for its own default.", x.Model, "Its own default", v => P.SetModel(s => s.Model = v), "set.model");
    status = new Border(); assistant.Children.Add(status); Status();
  }
  Border status = new();
  async void Status() {
    asking?.Cancel(); var stop = asking = new(); var here = status; here.Child = Card("Status", "Looking…", new ProgressRing { Width = 20, Height = 20 });
    try {
      if (P.Model.Provider == "local" && models == null) { try { models = (await Core.Later("models", null, stop.Token))!.AsArray(); } catch (CoreError) { models = []; } if (!stop.IsCancellationRequested && models.Count > 0) { Assistant(); return; } }
      var (ready, message) = await m.Status(stop.Token); if (stop.IsCancellationRequested || here != status) return;
      var i = Ui.Icon(ready ? "\uE73E" : "\uE7BA"); i.Foreground = Ui.Theme(ready ? "SystemFillColorSuccessBrush" : "SystemFillColorCautionBrush");
      var help = ready ? null : P.Model.Provider switch { "claude" => ("Get Claude Code", "https://claude.com/product/claude-code"), "codex" => ("Get Codex", "https://developers.openai.com/codex/cli"), "local" => ("Get Ollama", "https://ollama.com/download"), _ => ((string, string)?)null };
      here.Child = Card(ready ? "Ready" : "Not ready yet", message, Ui.Row(8, i, help is { } h ? new HyperlinkButton { Content = h.Item1, NavigateUri = new(h.Item2) } : null, ready ? null : Ui.Button("Check Again", () => { models = null; Status(); }).Id("set.check"))).Id("set.status"); Ui.Announce(here, message);
    } catch (OperationCanceledException) { } catch (Exception e) { here.Child = Card("Status", Say.Plain(e), null); }
  }

  // MARK: Sync

  bool BuiltIn => (bool)Core.Now("driveBuiltIn")!; bool OwnKey => P.DriveClient != "" || !BuiltIn;
  string Client => P.DriveClient;
  public void Synced() { if (browser == null) Sync(); }
  void Sync() {
    sync.Children.Clear();
    sync.Children.Add(Card("Sync With", "Your writing is always on this PC as plain text files. If two devices change the same thing, both versions are kept.", Choice([("off", "Nothing"), ("folder", "A Folder"), ("drive", "Google Drive")], P.Sync, v => { if (v == P.Sync) return; P.Sync = v; P.LastSync = null; m.SyncError = error = null; signedIn = null; Sync(); if (v == "drive") Look(); }).Id("set.sync")));
    var wait = Ui.Row(10, new ProgressRing { Width = 16, Height = 16 }, Ui.Text("Finish in your browser", quiet: true), Ui.Button("Cancel", () => browser?.Cancel()));
    if (P.Sync == "folder") {
      var f = new DropDownButton { Content = "Choose" }.Id("sync.folder", "Choose a folder"); void Take(string p) { P.SyncFolder = p; m.Sync(false); Sync(); }
      f.Flyout = Ui.Menu([.. Core.Now("syncFolders")!.AsArray().Select(o => (MenuFlyoutItemBase)Ui.Item(o.Text("label"), () => Take(o.Text("path")))), new MenuFlyoutSeparator(), Ui.Item("Other…", async () => { if (await w.PickFolder() is { } p) Take(p); })]);
      sync.Children.Add(Card("Folder", P.SyncFolder == "" ? "None yet. OneDrive and Dropbox folders work well." : P.SyncFolder, f));
    }
    if (P.Sync == "drive" && signedIn == true) {
      sync.Children.Add(Card("Account", account ?? "Connected", Ui.Button("Disconnect", () => { browser?.Cancel(); try { Core.Now("driveSignOut", new { client = Client }); } catch (CoreError e) { error = e.Message; } signedIn = false; account = inside = page = null; Sync(); }).Id("drive.disconnect")));
      var ready = account != null && page != null && !m.Syncing; var choose = Ui.Button("Choose…", () => Browse(async t => { await Core.Later("driveChoose", new { client = Client, account }, t); await Look2(t); })).Id("drive.choose"); choose.IsEnabled = ready;
      sync.Children.Add(Card("Folder in Google Drive", inside == null ? "And Then" : $"{inside} › And Then", browser != null ? wait : Ui.Row(8, page is { } u ? new HyperlinkButton { Content = "Show", NavigateUri = new(u) } : null, choose)));
    } else if (P.Sync == "drive" && signedIn == false) {
      if (!OwnKey) sync.Children.Add(Card("Google Drive", "Opens Google in your browser to sign in. And Then makes a folder of its own there, and can open only its own files and a folder you choose.", browser != null ? wait : Ui.Accent("Connect Google Drive…", SignIn).Id("drive.connect")));
      else {
        var id = new TextBox { Header = "Client ID", Text = P.DriveClient }.Id("drive.client"); var secret = new PasswordBox { Header = "Client Secret", PlaceholderText = P.DriveClient != "" && (bool)Core.Now("driveHasSecret", new { client = Client })! ? "Saved in Credential Manager" : "" }.Id("drive.secret");
        var go = Ui.Accent("Sign In…", () => { P.DriveClient = id.Text.Trim(); try { if (secret.Password != "") Core.Now("driveSecret", new { client = Client, secret = secret.Password.Trim() }); SignIn(); } catch (CoreError e) { error = e.Message; Sync(); } }).Id("drive.connect");
        sync.Children.Add(new Border { Background = Ui.Theme("CardBackgroundFillColorDefaultBrush"), BorderBrush = Ui.Theme("CardStrokeColorDefaultBrush"), BorderThickness = new(1), CornerRadius = new(4), Padding = new(16), Child = Ui.Column(12, Linked("This copy of And Then was built without a Google key, so it needs your own free one. In ", "Google Cloud Console", "https://console.cloud.google.com/apis/credentials", ", create an OAuth client of the type Desktop app, then paste its two values here."), id, secret, browser != null ? wait : go) });
      }
    }
    if (P.Sync == "folder" && P.SyncFolder != "" || P.Sync == "drive" && signedIn == true) {
      var now = Ui.Button("Sync Now", () => m.Sync(false)).Id("sync.now"); now.IsEnabled = !m.Syncing; sync.Children.Add(Card("Last Synced", P.LastSync is { } l ? Say.When(Say.Date(l)) : "Not yet", Ui.Row(10, m.Syncing ? new ProgressRing { Width = 16, Height = 16 } : null, now)));
      if ((error ?? m.SyncError) is { } bad) Bad(bad);
    } else if (error is { } e) Bad(e);
  }
  void Bad(string s) => sync.Children.Add(new InfoBar { IsOpen = true, IsClosable = false, Severity = InfoBarSeverity.Error, Message = s }.Id("sync.error"));
  void Browse(Func<CancellationToken, Task> work) {
    error = null; var stop = browser = new(); Sync();
    async void Go() { try { await work(stop.Token); w.Forward(); } catch (OperationCanceledException) { } catch (Exception e) { error = Say.Plain(e); } if (browser == stop) browser = null; Sync(); } Go();
  }
  void SignIn() => Browse(async t => { await Core.Later("driveSignIn", new { client = Client }, t); signedIn = true; await Look2(t); m.Sync(false); });
  async void Look() {
    try { signedIn = (bool)Core.Now("driveSignedIn", new { client = Client })!; Sync(); if (signedIn == true) await Look2(default); } catch (Exception e) { error = Say.Plain(e); } Sync();
  }
  /// Who is connected and where the library is.
  async Task Look2(CancellationToken t) { account = (string?)await Core.Later("driveAccount", new { client = Client }, t); var o = await Core.Later("drivePlace", new { client = Client }, t); page = (string?)o?["page"]; inside = (string?)o?["inside"]; }

  // MARK: Agents

  void Agents() {
    var tool = Path.Combine(AppContext.BaseDirectory, "andthen-mcp.exe"); all.Children.Add(Ui.Text("Agents can read along, leave notes in the margin and bring their own pictures. They can never write in your draft. Paste a line into Terminal once.", quiet: true).Pad(2, 0, 0, 8));
    foreach (var (name, line) in new[] { ("Claude Code", $"claude mcp add --scope user and-then -- \"{tool}\""), ("Codex", $"codex mcp add and-then -- \"{tool}\"") }) {
      Button copy = null!; copy = Ui.Button("Copy", async () => { var d = new DataPackage(); d.SetText(line); Clipboard.SetContent(d); copy.Content = "Copied"; await Task.Delay(1500); copy.Content = "Copy"; }).Id("copy." + name, "Copy the line for " + name); var c = Card(name, line, copy); all.Children.Add(c);
      foreach (var t in ((c.Child as Grid)!.Children[0] as StackPanel)!.Children.OfType<TextBlock>().Skip(1)) { t.FontFamily = new("Cascadia Mono, Consolas"); t.IsTextSelectionEnabled = true; }
    }
  }
}
