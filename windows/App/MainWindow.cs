using Microsoft.UI.Input;
using Microsoft.UI.Windowing;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Automation.Peers;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.ApplicationModel.DataTransfer;
using Windows.Graphics;
using Windows.Storage.Pickers;
using Windows.System;

namespace AndThen;

/// The window: its title bar, whichever room one is in, and what floats over both.
partial class MainWindow : Window {
  readonly Model model = new();
  readonly Grid root = new(), room = new(), tools = new();
  readonly TitleBar bar = new() { IsPaneToggleButtonVisible = false };
  readonly StackPanel notices = new() { Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Top, Margin = new(24, 8, 24, 0) };
  readonly TextBox title = new() { MinWidth = 120, MaxWidth = 320, BorderThickness = new(0), PlaceholderText = "Title", VerticalAlignment = VerticalAlignment.Center };
  readonly TextBlock count = new() { VerticalAlignment = VerticalAlignment.Center, Opacity = 0.72, TextTrimming = TextTrimming.CharacterEllipsis };
  /// What stays until one has read it has a place of its own, so that it never covers the writing.
  readonly StackPanel lasting = new() { Spacing = 8, HorizontalAlignment = HorizontalAlignment.Center };
  readonly Border drop = new() { BorderThickness = new(3), CornerRadius = new(8), Margin = new(6), IsHitTestVisible = false, Visibility = Visibility.Collapsed };
  WritingRoom? writing; bool settings, closing;

  public MainWindow(bool background) {
    Title = "And Then"; SystemBackdrop = new MicaBackdrop(); ExtendsContentIntoTitleBar = true;
    root.RowDefinitions.Add(new() { Height = GridLength.Auto }); root.RowDefinitions.Add(new() { Height = GridLength.Auto }); root.RowDefinitions.Add(new() { Height = new(1, GridUnitType.Star) });
    root.Children.Add(bar.At(0)); root.Children.Add(lasting.At(1)); root.Children.Add(room.At(2)); root.Children.Add(notices.At(2)); root.Children.Add(drop); Grid.SetRowSpan(drop, 3);
    Content = root; SetTitleBar(bar);
    if (AppWindow.TitleBar is { } t) t.PreferredHeightOption = TitleBarHeightOption.Tall;
    var icon = Path.Combine(AppContext.BaseDirectory, "AndThen.ico"); if (File.Exists(icon)) { AppWindow.SetIcon(icon); bar.IconSource = new ImageIconSource { ImageSource = new Microsoft.UI.Xaml.Media.Imaging.BitmapImage(new(icon)) }; }
    title.Id("title", "Title"); title.Resources["TextControlBackground"] = new SolidColorBrush(Microsoft.UI.Colors.Transparent);
    title.LostFocus += (_, _) => model.Rename(title.Text); title.KeyDown += (_, e) => { if (e.Key == VirtualKey.Enter) model.FocusText(); else if (e.Key == VirtualKey.Escape) { title.Text = model.Project?.Title ?? ""; model.FocusText(); e.Handled = true; } };
    bar.BackRequested += (_, _) => Back(); bar.RightHeader = tools; count.Id("count");
    AutomationProperties.SetLiveSetting(notices, AutomationLiveSetting.Polite); AutomationProperties.SetLiveSetting(lasting, AutomationLiveSetting.Polite);
    model.Changed += p => { if (closing) return; try { Show(p); } catch (Exception e) { Log.Write("Show " + p, e); } };
    model.Attention = Forward; model.ShowHistory = p => _ = Dialogs.History(this, model, p); model.Picture = Picture; model.Replace = Replace; model.Said = s => Ui.Announce(root, s);
    root.ActualThemeChanged += (_, _) => DispatcherQueue.Later("Theme", () => { if (closing) return; Theme(); Room(); });
    var access = new Windows.UI.ViewManagement.AccessibilitySettings(); model.Strong = access.HighContrast; Theme();
    Shortcuts(); Dropping(); Place(background);
    Activated += (_, e) => { if (e.WindowActivationState == WindowActivationState.Deactivated) model.Settle(); else { model.LookIfDue(); if (model.Project != null && (model.Prefs.LastSync is not { } l || Say.Now - l > 60)) model.Sync(false); } };
    AppWindow.Closing += Closing;
    root.PointerMoved += (_, _) => model.Stir();
    // The page needs a width before words are put on it: without one a long piece is broken into a line for every word, and takes ten seconds instead of one.
    var begun = false; root.Loaded += (_, _) => { if (begun) return; begun = true; DispatcherQueue.Later("Start", () => { root.UpdateLayout(); model.Start(); Show(Part.Screen); }); };
    if (background) AppWindow.Show(false); else Activate();
  }
  public XamlRoot Root => root.XamlRoot;
  public Model Model => model;
  public void Forward() { if (AppWindow.Presenter is OverlappedPresenter { State: OverlappedPresenterState.Minimized } o) o.Restore(); AppWindow.Show(); Activate(); }
  /// The window's own buttons. They are given colours, not a theme: with a theme set, Windows also redraws them from a thread of its own
  /// when light changes to dark, and that ended the app when it met this one. In high contrast they are left to Windows.
  /// Windows will not take the change while it is drawing them, so it is asked again.
  void Caption(int tries) {
    if (closing || model.Strong || AppWindow.TitleBar is not { } t) return;
    static Windows.UI.Color Grey(byte a, byte v) => Windows.UI.Color.FromArgb(a, v, v, v);
    var dark = model.Dark; byte ink = dark ? (byte)255 : (byte)0;
    try {
      t.ButtonBackgroundColor = t.ButtonInactiveBackgroundColor = Grey(0, ink);
      t.ButtonForegroundColor = t.ButtonHoverForegroundColor = t.ButtonPressedForegroundColor = Grey(255, dark ? (byte)255 : (byte)26);
      t.ButtonInactiveForegroundColor = Grey(255, dark ? (byte)120 : (byte)150);
      t.ButtonHoverBackgroundColor = Grey(20, ink); t.ButtonPressedBackgroundColor = Grey(12, ink);
    }
    catch (System.Runtime.InteropServices.COMException e) { if (tries == 0) { Log.Write("Caption", e); return; } var again = DispatcherQueue.CreateTimer(); again.Interval = TimeSpan.FromMilliseconds(50); again.IsRepeating = false; again.Tick += (_, _) => Caption(tries - 1); again.Start(); }
  }
  void Theme() { model.Dark = root.ActualTheme == ElementTheme.Dark; Caption(20); drop.BorderBrush = Ui.Theme("AccentFillColorDefaultBrush"); model.Dress(); }

  void Place(bool background) {
    var k = Scale; var area = DisplayArea.GetFromWindowId(AppWindow.Id, DisplayAreaFallback.Primary).WorkArea; int w0 = Math.Min((int)(1200 * k), area.Width - 40), h0 = Math.Min((int)(820 * k), area.Height - 40);
    AppWindow.MoveAndResize(new(area.X + (area.Width - w0) / 2, area.Y + (area.Height - h0) / 2, w0, h0));
    if (model.Prefs.Window is { Length: 4 } w && DisplayArea.FindAll() is { } all) {
      var r = new RectInt32(w[0], w[1], w[2], w[3]);
      for (var i = 0; i < all.Count; i++) { var a = all[i].WorkArea; if (r.X + 80 < a.X + a.Width && r.X + r.Width > a.X + 80 && r.Y >= a.Y - 8 && r.Y < a.Y + a.Height - 80) { AppWindow.MoveAndResize(r); break; } }
    }
    if (AppWindow.Presenter is OverlappedPresenter o) { o.PreferredMinimumWidth = (int)(560 * k); o.PreferredMinimumHeight = (int)(420 * k); if (model.Prefs.Maximized && !background) o.Maximize(); }
  }
  [System.Runtime.InteropServices.LibraryImport("user32")] private static partial uint GetDpiForWindow(nint h);
  double Scale => GetDpiForWindow(WinRT.Interop.WindowNative.GetWindowHandle(this)) / 96.0;

  /// Closing never drops words that could not be saved: they go into a piece of their own, or the person decides.
  async void Closing(AppWindow w, AppWindowClosingEventArgs e) {
    if (closing) return;
    RememberWindow(w);
    if (model.Close()) { closing = model.Draft.Closed = true; return; }
    e.Cancel = true;
    if (await Dialogs.Sure(this, "Your last words could not be saved.", "Copy them somewhere safe before you close And Then.", "Close Anyway", "Go Back")) { closing = model.Draft.Closed = true; Close(); }
  }

  void RememberWindow(AppWindow w) { if (AppWindow.Presenter is OverlappedPresenter o) { model.Prefs.Maximized = o.State == OverlappedPresenterState.Maximized; if (o.State == OverlappedPresenterState.Restored) model.Prefs.Window = [w.Position.X, w.Position.Y, w.Size.Width, w.Size.Height]; } }
  /// Makes way for the installer. If the last words cannot be saved, or the installer does not start, this copy stays.
  bool Replace(string setup) {
    model.Settle(); if (!model.Close()) return false; RememberWindow(AppWindow);
    Updates.Install(setup); closing = model.Draft.Closed = true; Close(); return true;
  }

  // MARK: What is shown

  void Show(Part p) {
    switch (p) {
      case Part.Screen: Room(); break;
      case Part.Drawer: if (room.Children.FirstOrDefault() is DrawerRoom d) d.Show(); break;
      case Part.Title or Part.Presence: Titled(); break;
      case Part.Notices: Notices(); break;
      case Part.Sync: if (room.Children.FirstOrDefault() is SettingsRoom s) s.Synced(); break;
      case Part.Side: Tools(); writing?.Show(p); break;
      default: writing?.Show(p); break;
    }
  }
  void Room() {
    writing?.Leave(); writing = null; room.Children.Clear();
    UIElement r = settings ? new SettingsRoom(this) : model.Screen switch { Screen.FirstRun => new FirstRoom(this), Screen.Drawer => new DrawerRoom(this), _ => writing = new WritingRoom(this) };
    room.Children.Add(r);
    bar.IsBackButtonVisible = settings || model.Screen == Screen.Writing; bar.IsBackButtonEnabled = true;
    bar.Title = settings ? "Settings" : model.Screen == Screen.Writing ? "" : "And Then"; bar.Content = model.Screen == Screen.Writing && !settings ? titled : null;
    Titled(); Tools(); (r as DrawerRoom)?.Give();
    if (writing != null) foreach (var p in new[] { Part.Bar, Part.Foot, Part.Side, Part.Card, Part.Word, Part.Notes, Part.Voice, Part.Find }) writing.Show(p);
  }
  readonly Grid titled = new() { ColumnSpacing = 8, HorizontalAlignment = HorizontalAlignment.Left };
  void Titled() {
    if (titled.Children.Count == 0) { titled.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); titled.ColumnDefinitions.Add(new() { Width = GridLength.Auto }); titled.Children.Add(title.At(0, 0)); titled.Children.Add(count.At(0, 1)); }
    var t = model.Project?.Title ?? ""; if (title.FocusState == FocusState.Unfocused && title.Text != t) title.Text = t;
    Title = settings ? "Settings - And Then" : model.Project is { } p && model.Screen == Screen.Writing ? $"{p.Title} - And Then" : "And Then";
    count.Text = model.Presence ?? Say.Words(model.Words); titled.Opacity = tools.Opacity = model.FocusMode ? 0 : 1; titled.IsHitTestVisible = tools.IsHitTestVisible = !model.FocusMode;
  }
  void Notices() {
    notices.Children.Clear(); lasting.Children.Clear(); lasting.Margin = new(24, model.Notices.Any(n => n.Lasting) ? 4 : 0, 24, model.Notices.Any(n => n.Lasting) ? 8 : 0);
    foreach (var n in model.Notices) {
      var i = new InfoBar { IsOpen = true, Message = n.Text, Severity = n.Lasting && !n.Calm ? InfoBarSeverity.Warning : InfoBarSeverity.Informational, MaxWidth = 640, IsIconVisible = n.Lasting };
      if (n.Action is { } a) i.ActionButton = Ui.Button(a, () => { model.Drop(n); n.Run?.Invoke(); });
      i.Closed += (_, _) => model.Drop(n); (n.Lasting ? lasting : notices).Children.Add(i); Ui.Announce(i, n.Text, true);
    }
  }
  public void Back() { if (settings) { settings = false; Room(); if (model.Screen == Screen.Writing) model.FocusText(); } else model.GoBack(); }
  public void OpenSettings() { if (settings || model.Screen == Screen.FirstRun) return; model.FinishVoice(); model.StopPlaying(); model.Flush(); settings = true; Room(); }

  // MARK: Commands

  void Tools() {
    tools.Children.Clear(); var s = new StackPanel { Orientation = Orientation.Horizontal, Spacing = 4, VerticalAlignment = VerticalAlignment.Center }; tools.Children.Add(s);
    if (settings || model.Screen == Screen.FirstRun) return;
    if (model.Screen == Screen.Drawer) {
      var n = new SplitButton { Content = Ui.Row(8, Ui.Icon("\uE70F", 14), new TextBlock { Text = "New" }), Flyout = Ui.Menu(Ui.Item("Story", () => model.Begin("story"), keys: "Ctrl+N"), Ui.Item("Article", () => model.Begin("article")), Ui.Item("Script", () => model.Begin("script")), Ui.Item("Screenplay", () => model.Begin("screenplay")), new MenuFlyoutSeparator(), Ui.Item("Open a File…", OpenFiles, keys: "Ctrl+O")) }.Id("new", "New").Tip("New Story (Ctrl+N)");
      n.Click += (_, _) => model.Begin("story"); s.Children.Add(n);
    } else {
      s.Children.Add(Ui.Symbol("\uE720", "Record a Voice Note (Ctrl+Shift+R)", model.ToggleVoice).Id("voice.record", "Record a voice note"));
      s.Children.Add(Ui.Symbol("\uE81C", "History (Ctrl+H)", () => ShowHistory()).Id("history", "History"));
      var on = model.Prefs.StripOn && !model.FocusMode && model.Prefs.Step == Beginning.Done;
      var b = Ui.Symbol("\uE90D", "Show or Hide What Is Beside the Page (Ctrl+\\)", model.ToggleSide).Id("side", "Story, Strip and Voice"); if (model.Prefs.Step != Beginning.Done) b.IsEnabled = false; else if (on) b.Background = Ui.Theme("SubtleFillColorSecondaryBrush"); s.Children.Add(b);
    }
    var more = Ui.Symbol("\uE712", "More", () => { }).Id("more", "More"); more.Flyout = More(); s.Children.Add(more);
  }
  MenuFlyout More() {
    var m = new MenuFlyout(); m.Opening += (_, _) => {
      m.Items.Clear(); void Add(params MenuFlyoutItemBase[] all) { foreach (var i in all) m.Items.Add(i); }
      if (model.Screen == Screen.Writing && model.Project is { } p) {
        var look = Ui.Sub("Look", [.. Lens.All.Select(l => (MenuFlyoutItemBase)Ui.Item(l.Menu, () => Look(l), keys: "Ctrl+" + l.Key)), new MenuFlyoutSeparator(), Ui.Item("Bring Back Last Card", model.RecallCard, keys: "Ctrl+0", on: model.LastCard != null)]);
        Add(look, Ui.Item("Leave a Note…", () => model.StartAsking("note"), keys: "Ctrl+Shift+M"), Ui.Item(model.Speaking == null ? "Record a Voice Note" : "Finish the Voice Note", model.ToggleVoice, keys: "Ctrl+Shift+R"), Ui.Item("Look Up Word", () => model.LookUp(), keys: "Ctrl+D"), new MenuFlyoutSeparator(),
          Ui.Item("Find…", () => model.OpenFind(false), keys: "Ctrl+F"), Ui.Item("Replace…", () => model.OpenFind(true), keys: "Ctrl+Shift+H"), new MenuFlyoutSeparator(),
          Ui.Check("Focus", model.FocusMode, () => model.SetFocus(!model.FocusMode), "Ctrl+Shift+F"), Ui.Item("Bigger Text", () => model.Bigger(0.1), keys: "Ctrl++"), Ui.Item("Smaller Text", () => model.Bigger(-0.1), keys: "Ctrl+-"), Pages(), new MenuFlyoutSeparator(),
          Ui.Sub("Comic Strip", Ui.Item("Draw This Beat", () => model.DrawBeat(model.CaretBeat), keys: "Ctrl+Shift+D"), Ui.Item(model.Undrawn.Count == 0 ? "Everything So Far Is Drawn" : $"Draw Everything So Far ({model.Undrawn.Count})", DrawAll, on: model.Undrawn.Count > 0), Ui.Item("Stop Drawing", model.StopDrawing, on: model.Queue != null || model.Jobs.Count > 0)), new MenuFlyoutSeparator(),
          Ui.Item("Save and Sync", () => model.Sync(true), keys: "Ctrl+S"), Ui.Item("Save a Copy…", SaveCopy, keys: "Ctrl+Shift+S"), Ui.Item(p.Finished ? "Mark as Unfinished" : "Mark as Finished", () => model.Finish(p.Id, !p.Finished)), Ui.Item("Move to Trash…", () => ToTrash(p)), new MenuFlyoutSeparator());
      } else Add(Ui.Item("Open a File…", OpenFiles, keys: "Ctrl+O"), Pages(), Ui.Item("Show Trash…", () => _ = Dialogs.Trash(this, model)), Ui.Item("Save and Sync", () => model.Sync(true), keys: "Ctrl+S"), new MenuFlyoutSeparator());
      Add(Ui.Item("Settings", OpenSettings, "\uE713", "Ctrl+,"), Ui.Item("Show the Beginning Again", model.ShowBeginningAgain), Ui.Item("Check for Updates…", () => model.LookForUpdate(true)), Ui.Item("About And Then", () => _ = Dialogs.About(this)));
    };
    return m;
  }
  MenuFlyoutItemBase Pages() { var s = new MenuFlyoutSubItem { Text = "Page" }; foreach (var p in Papers.All) { var i = new RadioMenuFlyoutItem { Text = Papers.Label(p), IsChecked = p == model.Prefs.Paper, GroupName = "page" }; i.Click += (_, _) => model.Choose(p); s.Items.Add(i); } return s; }
  public void Look(Lens l) { if (l.Id == "ask") model.StartAsking("question"); else model.Look(l); }
  void ShowHistory() { if (model.Project is { } p) { model.Flush(); _ = Dialogs.History(this, model, p); } }
  public async void ToTrash(Project p) { if (await Dialogs.Sure(this, $"Move “{p.Title}” to the trash?", "You can put it back at any time.", "Move to Trash", "Cancel")) model.Trash(p.Id); }
  async void DrawAll() { var n = model.Undrawn.Count; if (n <= 12 || await Dialogs.Sure(this, $"Draw {n} panels?", "They are drawn one after another with your own AI account. You can keep writing, and stop at any time.", "Draw", "Cancel")) model.DrawEverything(); }

  public async void OpenFiles() { if (await Pick() is { Count: > 0 } f) model.Import(f); }
  public async Task<List<string>> Pick() {
    var o = new FileOpenPicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary }; WinRT.Interop.InitializeWithWindow.Initialize(o, WinRT.Interop.WindowNative.GetWindowHandle(this)); foreach (var k in Model.Kinds) o.FileTypeFilter.Add(k);
    try { return [.. (await o.PickMultipleFilesAsync()).Select(f => f.Path)]; } catch (Exception e) { Log.Write("Pick", e); return []; }
  }
  public async Task<string?> PickFolder() {
    var o = new FolderPicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary }; WinRT.Interop.InitializeWithWindow.Initialize(o, WinRT.Interop.WindowNative.GetWindowHandle(this)); o.FileTypeFilter.Add("*");
    try { return (await o.PickSingleFolderAsync())?.Path; } catch (Exception e) { Log.Write("PickFolder", e); return null; }
  }
  async void SaveCopy() {
    if (model.Project is not { } p) return; var o = new FileSavePicker { SuggestedStartLocation = PickerLocationId.DocumentsLibrary, SuggestedFileName = string.Concat(p.Title.Split(Path.GetInvalidFileNameChars())) }; WinRT.Interop.InitializeWithWindow.Initialize(o, WinRT.Interop.WindowNative.GetWindowHandle(this));
    if (p.IsScreenplay) o.FileTypeChoices.Add("Fountain", [".fountain"]); else o.FileTypeChoices.Add("Markdown", [".md"]); o.FileTypeChoices.Add("Plain text", [".txt"]);
    try { if (await o.PickSaveFileAsync() is { } f) model.Export(f.Path); } catch (Exception e) { Log.Write("SaveCopy", e); }
  }

  /// Looked at before the text box sees them: it has uses of its own for Ctrl+1, Ctrl+L and others, which would change how the page is set.
  /// None needs Ctrl and Alt together, because on many keyboards that is how one types @ or €.
  void Shortcuts() {
    const VirtualKeyModifiers c = VirtualKeyModifiers.Control, cs = c | VirtualKeyModifiers.Shift;
    var all = new Dictionary<(VirtualKey, VirtualKeyModifiers), Func<bool>>();
    root.PreviewKeyDown += (_, e) => {
      static bool Down(VirtualKey k) => InputKeyboardSource.GetKeyStateForCurrentThread(k).HasFlag(Windows.UI.Core.CoreVirtualKeyStates.Down);
      var m = (Down(VirtualKey.Control) ? c : 0) | (Down(VirtualKey.Shift) ? VirtualKeyModifiers.Shift : 0) | (Down(VirtualKey.Menu) ? VirtualKeyModifiers.Menu : 0);
      if (all.TryGetValue((e.Key, m), out var f) && f()) e.Handled = true;
    };
    void On(VirtualKey k, VirtualKeyModifiers m, Action f, bool anywhere = false) => all[(k, m)] = () => { if (!anywhere && (settings || model.Screen != Screen.Writing)) return false; f(); return true; };
    for (var i = 0; i < 5; i++) { var l = Lens.All[i]; On(VirtualKey.Number1 + i, c, () => Look(l)); }
    On(VirtualKey.K, c, () => Look(Lens.All[5])); On(VirtualKey.Number0, c, model.RecallCard); On(VirtualKey.D, c, () => model.LookUp());
    On(VirtualKey.F, c, () => model.OpenFind(false)); On(VirtualKey.H, cs, () => model.OpenFind(true)); On(VirtualKey.H, c, ShowHistory); On(VirtualKey.G, c, () => model.Next(1)); On(VirtualKey.G, cs, () => model.Next(-1)); On(VirtualKey.F3, 0, () => model.Next(1)); On(VirtualKey.F3, VirtualKeyModifiers.Shift, () => model.Next(-1));
    On(VirtualKey.M, cs, () => model.StartAsking("note")); On(VirtualKey.R, cs, model.ToggleVoice); On(VirtualKey.F, cs, () => model.SetFocus(!model.FocusMode)); On(VirtualKey.L, c, model.GoBack); On(VirtualKey.Left, VirtualKeyModifiers.Menu, Back, true); On((VirtualKey)220, c, model.ToggleSide); On(VirtualKey.D, cs, () => model.DrawBeat(model.CaretBeat));
    On(VirtualKey.Number1, cs, () => model.Show("strip")); On(VirtualKey.Number2, cs, () => model.Show("story")); On(VirtualKey.Number3, cs, () => model.Show("voice")); On(VirtualKey.S, cs, SaveCopy);
    On((VirtualKey)187, c, () => model.Bigger(0.1)); On(VirtualKey.Add, c, () => model.Bigger(0.1)); On((VirtualKey)189, c, () => model.Bigger(-0.1)); On(VirtualKey.Subtract, c, () => model.Bigger(-0.1));
    On(VirtualKey.S, c, () => model.Sync(true), true); On((VirtualKey)188, c, OpenSettings, true); On(VirtualKey.O, c, () => { if (model.Screen != Screen.FirstRun) OpenFiles(); }, true);
    On(VirtualKey.N, c, () => { settings = false; if (model.Screen == Screen.FirstRun) model.SkipBeginning(); model.Begin("story"); }, true);
    On(VirtualKey.F2, 0, () => { title.Focus(FocusState.Keyboard); title.SelectAll(); });
    On(VirtualKey.F11, 0, () => AppWindow.SetPresenter(AppWindow.Presenter.Kind == AppWindowPresenterKind.FullScreen ? AppWindowPresenterKind.Overlapped : AppWindowPresenterKind.FullScreen), true);
    all[(VirtualKey.Escape, 0)] = () => { if (AppWindow.Presenter.Kind == AppWindowPresenterKind.FullScreen && !model.FocusMode && model.Card == null && model.Asking == null) { AppWindow.SetPresenter(AppWindowPresenterKind.Overlapped); return true; } if (settings) { Back(); return true; } return model.Screen == Screen.Writing && model.Escape(); };
    foreach (var k in new[] { VirtualKey.E, VirtualKey.R, VirtualKey.J, VirtualKey.T, VirtualKey.B, VirtualKey.I, VirtualKey.U }) { On(k, c, () => { }); }      // plain text has no alignment, bold or underline to set
    On(VirtualKey.L, cs, () => { }); On((VirtualKey)187, cs, () => model.Bigger(0.1));
  }
  void Dropping() {
    root.AllowDrop = true;
    void Over(object s, DragEventArgs e) { if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return; e.AcceptedOperation = DataPackageOperation.Copy; e.DragUIOverride.Caption = "Bring into And Then"; e.Handled = true; drop.Visibility = Visibility.Visible; }
    async void Dropped(object s, DragEventArgs e) { drop.Visibility = Visibility.Collapsed; if (!e.DataView.Contains(StandardDataFormats.StorageItems)) return; e.Handled = true; var all = await e.DataView.GetStorageItemsAsync(); model.Import([.. all.OfType<Windows.Storage.StorageFile>().Select(f => f.Path)]); }
    foreach (var e in new UIElement[] { root, model.Draft.Box }) { e.DragOver += Over; e.Drop += Dropped; e.DragLeave += (_, _) => drop.Visibility = Visibility.Collapsed; }
  }

  // MARK: A picture of the window, for an agent that asks to see it
  [System.Runtime.InteropServices.LibraryImport("user32")] [return: System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)] private static partial bool PrintWindow(nint h, nint dc, uint flags);
  [System.Runtime.InteropServices.LibraryImport("user32")] private static partial nint GetDC(nint h);
  [System.Runtime.InteropServices.LibraryImport("user32")] private static partial int ReleaseDC(nint h, nint dc);
  [System.Runtime.InteropServices.LibraryImport("gdi32")] private static partial nint CreateCompatibleDC(nint dc);
  [System.Runtime.InteropServices.LibraryImport("gdi32")] private static partial nint CreateCompatibleBitmap(nint dc, int w, int h);
  [System.Runtime.InteropServices.LibraryImport("gdi32")] private static partial nint SelectObject(nint dc, nint o);
  [System.Runtime.InteropServices.LibraryImport("gdi32")] private static partial int DeleteDC(nint dc);
  [System.Runtime.InteropServices.LibraryImport("gdi32")] private static partial int DeleteObject(nint o);
  [System.Runtime.InteropServices.LibraryImport("gdi32")] private static unsafe partial int GetDIBits(nint dc, nint b, uint from, uint n, byte* to, int* info, uint use);
  unsafe byte[]? Picture() {
    var h = WinRT.Interop.WindowNative.GetWindowHandle(this); int w = AppWindow.Size.Width, t = AppWindow.Size.Height; if (!AppWindow.IsVisible || w < 10) return null;
    nint screen = GetDC(0), dc = CreateCompatibleDC(screen), bmp = CreateCompatibleBitmap(screen, w, t), was = SelectObject(dc, bmp);
    try {
      if (!PrintWindow(h, dc, 2)) return null; SelectObject(dc, was);
      var px = new byte[w * t * 4]; var info = stackalloc int[12]; info[0] = 40; info[1] = w; info[2] = -t; info[3] = 1 | 32 << 16;
      fixed (byte* p = px) if (GetDIBits(screen, bmp, 0, (uint)t, p, info, 0) == 0) return null;
      return Task.Run(() => Png(px, w, t)).GetAwaiter().GetResult();
    } finally { DeleteObject(bmp); DeleteDC(dc); _ = ReleaseDC(0, screen); }
  }
  static async Task<byte[]> Png(byte[] px, int w, int h) {
    using var m = new Windows.Storage.Streams.InMemoryRandomAccessStream();
    var e = await Windows.Graphics.Imaging.BitmapEncoder.CreateAsync(Windows.Graphics.Imaging.BitmapEncoder.PngEncoderId, m); e.SetPixelData(Windows.Graphics.Imaging.BitmapPixelFormat.Bgra8, Windows.Graphics.Imaging.BitmapAlphaMode.Ignore, (uint)w, (uint)h, 96, 96, px);
    if (w > 1800) { e.BitmapTransform.ScaledWidth = 1800; e.BitmapTransform.ScaledHeight = (uint)(h * 1800.0 / w); e.BitmapTransform.InterpolationMode = Windows.Graphics.Imaging.BitmapInterpolationMode.Fant; }
    await e.FlushAsync(); m.Seek(0); var o = new MemoryStream(); await m.AsStreamForRead().CopyToAsync(o); return o.ToArray();
  }
}
