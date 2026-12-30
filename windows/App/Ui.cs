using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Automation;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Controls.Primitives;
using Microsoft.UI.Xaml.Input;
using Microsoft.UI.Xaml.Media;
using Windows.System;

namespace AndThen;

/// Lays things out like text, wrapping to the next line when full.
partial class Wrap : Microsoft.UI.Xaml.Controls.Panel {
  const double Gap = 6;
  Windows.Foundation.Size Run(double w, Action<UIElement, double, double>? put) {
    double x = 0, y = 0, h = 0, wide = 0;
    foreach (var e in Children) { var z = e.DesiredSize; if (x > 0 && x + z.Width > w) { x = 0; y += h + Gap; h = 0; } put?.Invoke(e, x, y); x += z.Width + Gap; h = Math.Max(h, z.Height); wide = Math.Max(wide, x - Gap); }
    return new(Math.Max(0, wide), y + h);
  }
  protected override Windows.Foundation.Size MeasureOverride(Windows.Foundation.Size a) { foreach (var e in Children) e.Measure(new(a.Width, double.PositiveInfinity)); return Run(a.Width, null); }
  protected override Windows.Foundation.Size ArrangeOverride(Windows.Foundation.Size f) { Run(f.Width, (e, x, y) => e.Arrange(new(x, y, e.DesiredSize.Width, e.DesiredSize.Height))); return f; }
}

/// Short words for making Windows' own controls.
static class Ui {
  /// Runs something on the window's thread a little later. WinUI ends the whole app when a slip escapes from there, without asking anyone, so it stops here.
  public static bool Later(this Microsoft.UI.Dispatching.DispatcherQueue q, string what, Action f, bool idle = false) =>
    q.TryEnqueue(idle ? Microsoft.UI.Dispatching.DispatcherQueuePriority.Low : Microsoft.UI.Dispatching.DispatcherQueuePriority.Normal, () => { try { f(); } catch (Exception e) { Log.Write(what, e); } });
  public static T Find<T>(DependencyObject o) where T : DependencyObject => FindAll<T>(o).FirstOrDefault()!;
  public static IEnumerable<T> FindAll<T>(DependencyObject o) where T : DependencyObject {
    for (var i = 0; i < VisualTreeHelper.GetChildrenCount(o); i++) {
      var c = VisualTreeHelper.GetChild(o, i); if (c is T t) yield return t;
      foreach (var x in FindAll<T>(c)) yield return x;
    }
  }
  public static T Id<T>(this T e, string id, string? name = null) where T : FrameworkElement { AutomationProperties.SetAutomationId(e, id); if (name != null) AutomationProperties.SetName(e, name); return e; }
  public static T Tip<T>(this T e, string tip) where T : FrameworkElement { ToolTipService.SetToolTip(e, tip); return e; }
  public static T At<T>(this T e, int row = 0, int column = 0) where T : FrameworkElement { Grid.SetRow(e, row); Grid.SetColumn(e, column); return e; }
  public static T Pad<T>(this T e, double l, double t, double r, double b) where T : FrameworkElement { e.Margin = new(l, t, r, b); return e; }
  static Style Style(string key) => (Style)Application.Current.Resources[key];
  public static Brush Theme(string key) => (Brush)Application.Current.Resources[key];

  public static TextBlock Text(string s, string style = "BodyTextBlockStyle", bool quiet = false, bool select = false) {
    var t = new TextBlock { Text = s, Style = Style(style), TextWrapping = TextWrapping.Wrap, IsTextSelectionEnabled = select };
    if (quiet) t.Opacity = 0.72;
    return t;
  }
  public static TextBlock Quiet(string s) => Text(s, "CaptionTextBlockStyle", true);
  public static TextBlock Strong(string s) => Text(s, "BodyStrongTextBlockStyle");
  public static FontIcon Icon(string glyph, double size = 16) => new() { Glyph = glyph, FontSize = size };

  public static StackPanel Column(double gap, params UIElement?[] all) => Stack(Orientation.Vertical, gap, all);
  public static StackPanel Row(double gap, params UIElement?[] all) => Stack(Orientation.Horizontal, gap, all);
  static StackPanel Stack(Orientation o, double gap, UIElement?[] all) { var s = new StackPanel { Orientation = o, Spacing = gap }; foreach (var e in all) if (e != null) { s.Children.Add(e); if (o == Orientation.Horizontal && e is FrameworkElement f) f.VerticalAlignment = VerticalAlignment.Center; } return s; }
  /// Two things at the two ends of a line.
  public static Grid Ends(FrameworkElement a, FrameworkElement b) {
    var g = new Grid { ColumnSpacing = 12 }; g.ColumnDefinitions.Add(new() { Width = new(1, GridUnitType.Star) }); g.ColumnDefinitions.Add(new() { Width = GridLength.Auto });
    a.VerticalAlignment = b.VerticalAlignment = VerticalAlignment.Center; g.Children.Add(a.At(0, 0)); g.Children.Add(b.At(0, 1)); return g;
  }

  public static Button Button(object content, Action run, string? style = null) { var b = new Button { Content = content }; if (style != null) b.Style = Style(style); b.Click += (_, _) => run(); return b; }
  public static Button Subtle(object content, Action run) => Button(content, run, "SubtleButtonStyle");
  public static Button Accent(object content, Action run) => Button(content, run, "AccentButtonStyle");
  public static Button Symbol(string glyph, string name, Action run) { var b = Subtle(Icon(glyph), run); b.Width = 40; b.Height = 36; b.Padding = new(0); AutomationProperties.SetName(b, name); ToolTipService.SetToolTip(b, name); return b; }
  public static HyperlinkButton Link(string s, Action run) { var b = new HyperlinkButton { Content = s, Padding = new(4, 2, 4, 2) }; b.Click += (_, _) => run(); return b; }

  public static MenuFlyoutItem Item(string text, Action run, string? glyph = null, string? keys = null, bool on = true) {
    var i = new MenuFlyoutItem { Text = text, IsEnabled = on }; if (glyph != null) i.Icon = Icon(glyph); if (keys != null) i.KeyboardAcceleratorTextOverride = keys; i.Click += (_, _) => run(); return i;
  }
  public static ToggleMenuFlyoutItem Check(string text, bool on, Action run, string? keys = null) { var i = new ToggleMenuFlyoutItem { Text = text, IsChecked = on }; if (keys != null) i.KeyboardAcceleratorTextOverride = keys; i.Click += (_, _) => run(); return i; }
  public static MenuFlyoutSubItem Sub(string text, params MenuFlyoutItemBase[] all) { var s = new MenuFlyoutSubItem { Text = text }; foreach (var i in all) s.Items.Add(i); return s; }
  public static MenuFlyout Menu(params MenuFlyoutItemBase?[] all) { var m = new MenuFlyout(); foreach (var i in all) if (i != null) m.Items.Add(i); return m; }

  /// A surface that floats over the page, the way flyouts do.
  public static Border Floating(UIElement child, double radius = 8) => new() {
    Child = child, CornerRadius = new(radius), BorderThickness = new(1), Background = Theme("AcrylicInAppFillColorDefaultBrush"), BorderBrush = Theme("SurfaceStrokeColorFlyoutBrush"),
    Shadow = new ThemeShadow(), Translation = new(0, 0, 32),
  };
  /// Says something to people who use a screen reader.
  public static void Announce(UIElement from, string text, bool now = false) {
    try { (Microsoft.UI.Xaml.Automation.Peers.FrameworkElementAutomationPeer.FromElement(from) ?? Microsoft.UI.Xaml.Automation.Peers.FrameworkElementAutomationPeer.CreatePeerForElement(from))?.RaiseNotificationEvent(Microsoft.UI.Xaml.Automation.Peers.AutomationNotificationKind.Other, now ? Microsoft.UI.Xaml.Automation.Peers.AutomationNotificationProcessing.ImportantMostRecent : Microsoft.UI.Xaml.Automation.Peers.AutomationNotificationProcessing.MostRecent, text, "andthen"); } catch { }
  }

  /// The box's own menu, with spelling and the clipboard, less the buttons that would format a plain text, and with other spellings on top.
  public static void ContextFlyoutTidy(this RichEditBox box, Action lookUp, Func<List<(string Label, Action Run)>> spellings) {
    box.ContextMenuOpening += (_, _) => {
      if (box.ContextFlyout is not TextCommandBarFlyout f) return;
      void Tidy(object? s, object e) {
        foreach (var list in new[] { f.PrimaryCommands, f.SecondaryCommands })
          for (var i = list.Count - 1; i >= 0; i--) if (list[i] is AppBarToggleButton || (list[i] is AppBarButton b && b.Label is "Undo" or "Redo")) list.RemoveAt(i);
        var l = new AppBarButton { Label = "Look Up Word", Icon = Icon("\uE82D"), KeyboardAcceleratorTextOverride = "Ctrl+D" }; l.Click += (_, _) => { f.Hide(); lookUp(); };
        f.SecondaryCommands.Add(l); f.Opening -= Tidy; var at = 0;
        foreach (var (label, run) in spellings()) { var b = new AppBarButton { Label = label }; b.Click += (_, _) => { f.Hide(); run(); }; f.SecondaryCommands.Insert(at++, b); } if (at > 0) f.SecondaryCommands.Insert(at, new AppBarSeparator());
      }
      f.Opening += Tidy;
    };
  }
}
