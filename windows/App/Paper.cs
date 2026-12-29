using Microsoft.UI.Xaml.Media;
using Windows.UI;

namespace AndThen;

readonly record struct Rgb(double R, double G, double B) {
  public static Rgb Hex(int h) => new((h >> 16 & 255) / 255.0, (h >> 8 & 255) / 255.0, (h & 255) / 255.0);
  public static Rgb? Parse(string? s) => s is { Length: 7 } && s[0] == '#' && int.TryParse(s.AsSpan(1), System.Globalization.NumberStyles.HexNumber, null, out var h) ? Hex(h) : null;
  public static readonly Rgb White = Hex(0xFFFFFF), Black = Hex(0);
  public Rgb Mix(Rgb o, double t) => new(R + (o.R - R) * t, G + (o.G - G) * t, B + (o.B - B) * t);
  static double Linear(double v) => v <= 0.04045 ? v / 12.92 : Math.Pow((v + 0.055) / 1.055, 2.4);
  public double Light => 0.2126 * Linear(R) + 0.7152 * Linear(G) + 0.0722 * Linear(B);
  public double Contrast(Rgb o) { double a = Light, b = o.Light; return (Math.Max(a, b) + 0.05) / (Math.Min(a, b) + 0.05); }
  /// The nearest shade of it that can be read on `on`.
  public Rgb Readable(Rgb on, double least) {
    var end = White.Contrast(on) > Black.Contrast(on) ? White : Black; var c = this;
    for (var i = 1; i <= 40 && c.Contrast(on) < least; i++) c = Mix(end, i / 40.0);
    return c;
  }
  public Color Color => Color.FromArgb(255, (byte)Math.Round(R * 255), (byte)Math.Round(G * 255), (byte)Math.Round(B * 255));
  public SolidColorBrush Brush => new(Color);
  public SolidColorBrush Faded(double a) => new(Color.FromArgb((byte)(a * 255), Color.R, Color.G, Color.B));
}

class PageColors { public Rgb Page, Ink, Faint, Rule, Margin, Accent, Bright, Body; }

/// How the page sets text. Sizes are in the screen's own units; the editor turns them into points.
record TextSpec(string Paper, string Family, double Size, double Line, double Column, double Top, double Left, double Bottom, double Right, bool Mono) {
  public double Cell => Size * 0.6;
  public double Heading(int level) => Mono ? Size : Math.Min(Size * (level == 1 ? 1.35 : level == 2 ? 1.18 : 1.05), Line * 0.8);
}

/// The page one writes on. It supplies surface, type and metrics. The window around it is always Windows' own.
static class Papers {
  public static readonly string[] All = ["office", "exercisebook", "bluescreen", "typewriter", "onebit"];
  public static string Label(string p) => p switch { "exercisebook" => "Exercise Book", "bluescreen" => "Blue Screen", "typewriter" => "Typewriter", "onebit" => "One Bit", _ => "Word Processor" };
  public static string Memory(string p) => p switch { "exercisebook" => "Ruled lines and a red margin", "bluescreen" => "Pale letters on deep blue", "typewriter" => "Plain type on plain paper", "onebit" => "Black, white and nothing between", _ => "A white sheet" };

  // And Then and Klee One come with the app. The others are part of Windows, and where one is missing the next is used.
  public const string Own = "ms-appx:///Fonts/AndThen.ttc#And Then", Hand = "ms-appx:///Fonts/KleeOne-Regular.ttf#Klee One";
  const string mono = "Cascadia Mono, Consolas", typed = "Courier New", bits = "Lucida Sans Unicode, Tahoma";
  public static readonly (string Name, string Family)[] Faces = [("And Then", Own), ("Klee One", Hand), ("Sitka Text", "Sitka Text"), ("Georgia", "Georgia"), ("Times New Roman", "Times New Roman"), ("Segoe UI", "Segoe UI"), ("Consolas", "Consolas")];

  public static string Voice(string p) => p switch { "exercisebook" => Hand, "bluescreen" => mono, "typewriter" => typed, "onebit" => bits, _ => Own };
  public static double VoiceScale(string p) => p is "bluescreen" or "onebit" ? 0.84 : p == "typewriter" ? 0.94 : 1;

  public static TextSpec Text(string p, string kind, double scale, string face) {
    var script = kind == "screenplay";
    var (family, size, line, column) = p switch {
      "exercisebook" => (Hand, script ? 18.0 : 19.5, script ? 33.0 : 34.0, script ? 610.0 : 600.0),
      "bluescreen" => (mono, 16.0, 24.0, 656.0),
      "typewriter" => (typed, 18.0, 28.0, 650.0),
      "onebit" => (script ? "Lucida Console, Consolas" : bits, 15.0, 25.0, 590.0),
      _ => script ? (typed, 17.0, 25.0, 620.0) : (Own, 18.0, 27.0, 612.0),
    };
    if (face != "" && !script && Faces.Any(f => f.Family == face)) family = face;
    size = Math.Round(size * scale * 2) / 2; line = Math.Round(line * scale); column = Math.Min(680, Math.Round(column * scale));
    var (t, l, b, r) = p switch {
      "exercisebook" => (line * 2, 86.0, line * 2, 34.0), "bluescreen" => (32.0, 44.0, 40.0, 44.0), "typewriter" => (line * 2, 60.0, line * 2, 60.0), "onebit" => (44.0, 52.0, 52.0, 52.0), _ => (60.0, 64.0, 72.0, 64.0),
    };
    return new(p, family, size, line, column, t, l, b, r, family is mono or typed || family.StartsWith("Consolas") || family.StartsWith("Lucida Console"));
  }

  public static PageColors Colors(string p, bool dark, string? mood, bool strong) {
    var c = new PageColors(); var glow = Rgb.Parse(mood);
    switch (p) {
      case "exercisebook": c.Page = Rgb.Hex(dark ? 0x232A31 : 0xFCFDFF); c.Ink = Rgb.Hex(dark ? 0xDDE5EC : 0x1D2B50); c.Rule = Rgb.Hex(dark ? 0x3B4C5C : 0xBCD3E8); c.Margin = Rgb.Hex(dark ? 0xA9525A : 0xEE8286); break;
      case "bluescreen": c.Page = Rgb.Hex(dark ? 0x0B1A86 : 0x1022A6); c.Ink = Rgb.Hex(0xD5D9E6); c.Rule = Rgb.Hex(0x5C6FDD); break;
      case "typewriter": c.Page = Rgb.Hex(dark ? 0x2C2D2E : 0xF8F8F5); c.Ink = Rgb.Hex(dark ? 0xE4E2DA : 0x1C1C22); c.Rule = Rgb.Hex(dark ? 0x8C8C88 : 0x9C9C98); break;
      case "onebit": c.Page = dark ? Rgb.Black : Rgb.White; c.Ink = dark ? Rgb.White : Rgb.Black; c.Rule = c.Ink; break;
      default: c.Page = Rgb.Hex(dark ? 0x2A2A2D : 0xFFFFFF); c.Ink = Rgb.Hex(dark ? 0xECECEA : 0x141414); c.Rule = Rgb.Hex(dark ? 0x5C5C61 : 0xB9B9BE); break;
    }
    c.Ink = c.Ink.Readable(c.Page, 7);
    var least = strong ? 7 : 4.6;
    c.Faint = p == "onebit" ? c.Ink : c.Ink.Mix(c.Page, 0.42).Readable(c.Page, least);
    c.Accent = p == "onebit" ? c.Ink : (glow ?? Rgb.Hex(dark || p == "bluescreen" ? 0x7FB2FF : 0x0A60D0)).Readable(c.Page, least);
    c.Bright = p == "bluescreen" ? Rgb.White : c.Ink;
    if (p != "exercisebook") c.Margin = c.Accent;
    if (strong) { c.Rule = c.Rule.Readable(c.Page, 3); c.Margin = c.Margin.Readable(c.Page, 3); }
    c.Body = glow?.Mix(dark ? Rgb.Black : Rgb.White, dark ? 0.45 : 0.12) ?? Rgb.Hex(0x3E6A86);
    return c;
  }
  static readonly int[] voices = [0xC8501E, 0x1F7A5C, 0x7B3FA8, 0xB3235B, 0x2C62B8, 0x8A6A00, 0x0E7C8C, 0x9A3B2A];
  public static Rgb Author(string author, int slot, string paper, PageColors c) => paper == "onebit" ? c.Ink : author == "you" ? c.Accent : Rgb.Hex(voices[slot % voices.Length]).Readable(c.Page, 4.6);
}
