using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Media;
using Microsoft.UI.Xaml.Media.Imaging;
using Windows.Storage.Streams;

namespace AndThen;

/// One panel. The drawing is plain shapes that the core has already checked, and Windows draws them.
static class PanelView {
  static readonly Dictionary<string, ImageSource?[]> known = [];
  public static Border Make(Panel p, string folder, double width) {
    var g = new Grid { Width = width, Height = Math.Round(width * 4 / 3), Background = (Rgb.Parse(p.Mood) ?? Rgb.Hex(0x8A94A0)).Brush };
    var key = p.Id + (width > 200 ? "" : "s");
    if (!known.TryGetValue(key, out var all)) { if (known.Count > 300) known.Clear(); known[key] = all = p.ImageFile is { } f ? [Photo(Path.Combine(folder, Path.GetFileName(f)), width)] : [.. new[] { p.Back, p.Mid, p.Front }.Where(s => s != "").Select(s => Shapes(s, width))]; }
    foreach (var s in all) if (s != null) g.Children.Add(new Image { Source = s, Stretch = Stretch.UniformToFill });
    if (all.All(s => s == null)) g.Children.Add(new TextBlock { Text = "This picture is missing", FontSize = 12, TextWrapping = TextWrapping.Wrap, HorizontalAlignment = HorizontalAlignment.Center, VerticalAlignment = VerticalAlignment.Center });
    var b = new Border { Child = g, CornerRadius = new(6), BorderThickness = new(1), BorderBrush = Rgb.Black.Faded(0.15), HorizontalAlignment = HorizontalAlignment.Center }; AutomationProperties.SetName(g, p.Alt); return b;
  }
  static BitmapImage? Photo(string file, double width) => File.Exists(file) ? new(new(file)) { DecodePixelWidth = (int)(width * 2) } : null;
  static SvgImageSource Shapes(string fragment, double width) {
    var s = new SvgImageSource { RasterizePixelWidth = width * 2, RasterizePixelHeight = width * 8 / 3 };
    async void Load() {
      try {
        using var m = new InMemoryRandomAccessStream(); using (var w = new DataWriter(m)) { w.WriteString($"<svg xmlns=\"http://www.w3.org/2000/svg\" viewBox=\"0 0 900 1200\" width=\"900\" height=\"1200\">{fragment}</svg>"); await w.StoreAsync(); w.DetachStream(); }
        m.Seek(0); var r = await s.SetSourceAsync(m); if (r != SvgImageSourceLoadStatus.Success) throw new IOException($"A drawing could not be shown: {r}.");
      } catch (Exception e) { Log.Write("PanelView", e); }
    }
    Load(); return s;
  }
}

/// The comic beside the text: a panel for each beat that has one, in the order of the draft.
partial class Strip : Grid {
  readonly Model m; readonly ScrollViewer scroll = new(); readonly Dictionary<int, FrameworkElement> slots = []; const double W = 236; int followed = -1;
  public Strip(Model m) { this.m = m; Children.Add(scroll); }
  public void Dress() { followed = -1; Show(); }
  public void Show() {
    var y = scroll.VerticalOffset; var s = new StackPanel { Spacing = 22, Padding = new(20, 16, 20, 40), HorizontalAlignment = HorizontalAlignment.Center }; slots.Clear();
    if (m.Queue is { } q) s.Children.Add(Ui.Ends(Ui.Quiet($"Drawing {q.Done + 1} of {q.Of}"), Ui.Button("Stop", m.StopDrawing).Id("strip.stop")));
    foreach (var b in m.Beats) {
      var t = m.TextOf(b); if (m.Jobs.Any(j => j.Beat == t)) { var g = new Grid { Width = W, Height = W * 4 / 3, Background = Ui.Theme("ControlFillColorSecondaryBrush"), CornerRadius = new(6) }; g.Children.Add(Ui.Column(12, new ProgressRing { HorizontalAlignment = HorizontalAlignment.Center }, Ui.Quiet("Drawing"))); ((FrameworkElement)g.Children[0]).VerticalAlignment = VerticalAlignment.Center; ((FrameworkElement)g.Children[0]).HorizontalAlignment = HorizontalAlignment.Center; AutomationProperties.SetName(g, "Drawing a panel"); slots[b.Id] = g; s.Children.Add(g); }
      else if (m.Matches.TryGetValue(b.Id, out var p)) { var v = Slot(b, p); slots[b.Id] = v; s.Children.Add(v); }
    }
    if (m.Undrawn.Count > 0 && m.Jobs.Count == 0) {
      if (m.Prefs.Model.Draws) { s.Children.Add(Ui.Column(8, slots.Count == 0 ? Ui.Text("Each passage can have a panel, drawn from what is already on the page.", quiet: true) : null, Ui.Button("Draw This Passage", () => m.DrawBeat(m.CaretBeat)).Id("strip.draw").Tip("Ctrl+Shift+D"))); }
      else s.Children.Add(Ui.Text("The model on this PC writes but does not draw. Settings can choose another for drawings.", quiet: true));
    } else if (m.Beats.Count == 0) s.Children.Add(Ui.Text("Write a few lines first. Panels are drawn from what is already on the page.", quiet: true));
    foreach (var c in s.Children.OfType<StackPanel>()) c.MaxWidth = W; foreach (var c in s.Children.OfType<TextBlock>()) c.MaxWidth = W;
    scroll.Content = s; if (y > 0) scroll.ChangeView(null, y, null, true); Follow();
  }
  StackPanel Slot(Beat b, Panel p) {
    var stale = m.Stale.Contains(b.Id); var paper = m.Prefs.Paper; var words = new TextBlock { Text = p.Quote, FontFamily = new(Papers.Voice(paper)), FontSize = 15 * Papers.VoiceScale(paper), TextWrapping = TextWrapping.Wrap, MaxLines = 3, TextTrimming = TextTrimming.WordEllipsis };
    var more = Ui.Symbol("\uE712", "More", () => { }); more.Width = 34; more.Height = 30;
    more.Flyout = Ui.Menu(Ui.Item("Redraw", () => m.DrawBeat(b)), Ui.Sub("Draw in Another Style", [.. Model.Styles.Select(s => (MenuFlyoutItemBase)Ui.Item(s.Label, () => m.DrawBeat(b, s.Id)))]), Ui.Item("Go to This Passage", () => { m.Draft.Select(new(b.End, 0)); m.Draft.Center(b.Start); m.FocusText(); }), new MenuFlyoutSeparator(), Ui.Item("Remove Panel", () => m.RemovePanel(p.Id)));
    var s = Ui.Column(8, PanelView.Make(p, m.PanelFolder(m.Project!.Id), W), Ui.Ends(words, more), stale ? Ui.Link("Text Changed. Redraw", () => m.DrawBeat(b)) : null); s.Width = W;
    AutomationProperties.SetName(s, $"Panel. {p.Alt} Caption: {p.Quote}{(stale ? " The text has changed since." : "")}"); return s;
  }
  /// Keeps the panel for the passage one is in where it can be seen.
  public void Follow() {
    if (m.CaretBeat is not { } b || b.Id == followed) return; followed = b.Id; var near = slots.Keys.Where(k => k <= b.Id).DefaultIfEmpty(-1).Max(); if (near < 0) return;
    DispatcherQueue.TryEnqueue(Microsoft.UI.Dispatching.DispatcherQueuePriority.Low, () => { if (slots.TryGetValue(near, out var v) && v.IsLoaded) v.StartBringIntoView(new() { VerticalAlignmentRatio = 0.3 }); });
  }
}
