using System.Globalization;
using System.Text.Json;
using System.Text.Json.Nodes;
using System.Text.Json.Serialization;

namespace AndThen;

// The same shapes as Sources/ATCore/Models.swift. The core reads and writes the files; these only travel through the door.
// Dates are seconds since 2001, as the core's JSON has them.

class Project {
  public string Id { get; set; } = ""; public string Title { get; set; } = ""; public string Kind { get; set; } = "story";
  public double Created { get; set; } public double Modified { get; set; }
  public string Style { get; set; } = "midnightInk"; public List<CastEntry> Cast { get; set; } = []; public bool Finished { get; set; }
  public string? Paper { get; set; }        // the page it is written on; none until one is chosen or first opened
  public double? Ended { get; set; }        // when it was marked as finished
  [JsonIgnore] public bool IsScreenplay => Kind == "screenplay";
}
class CastEntry { public string Name { get; set; } = ""; public string Look { get; set; } = ""; }

class Note {
  public string Id { get; set; } = ""; public string Author { get; set; } = "you"; public string Kind { get; set; } = "note"; public string Quote { get; set; } = "";
  public string Text { get; set; } = ""; public string? Replacement { get; set; } public string Status { get; set; } = "open"; public double Created { get; set; }
  public string? To { get; set; } public string? ReplyTo { get; set; }
}
/// Something said out loud and left beside the page. The recording is a file of its own.
class VoiceNote {
  public string Id { get; set; } = ""; public string Quote { get; set; } = ""; public int At { get; set; } public string? Text { get; set; } public List<string>? Tags { get; set; }
  public double Seconds { get; set; } public string Status { get; set; } = "open"; public double Created { get; set; }
}
class Panel {
  public string Id { get; set; } = ""; public string BeatText { get; set; } = ""; public string Style { get; set; } = "midnightInk"; public string Quote { get; set; } = "";
  public string Alt { get; set; } = ""; public string Mood { get; set; } = ""; public string Back { get; set; } = ""; public string Mid { get; set; } = ""; public string Front { get; set; } = "";
  public string? ImageFile { get; set; } public string Artist { get; set; } = ""; public double Created { get; set; }
}
class LensSource { public string Title { get; set; } = ""; public string Url { get; set; } = ""; }
class LensItem { public string Label { get; set; } = ""; public string Text { get; set; } = ""; public string? Verdict { get; set; } public List<LensSource>? Sources { get; set; } }
class LensResult { public string Headline { get; set; } = ""; public List<LensItem> Items { get; set; } = []; public List<string> Others { get; set; } = []; }
class ModelSettings {
  public string Provider { get; set; } = "claude"; public string Model { get; set; } = "opus"; public bool? Think { get; set; } public string? Artist { get; set; } public string CustomCommand { get; set; } = "";
  [JsonIgnore] public bool Draws => Provider != "local" || Artist != null;
}
class Snapshot { public string Id { get; set; } = ""; public double Date { get; set; } public int Words { get; set; } public string Reason { get; set; } = ""; }

record Beat(int Id, int Chapter, int Start, int Length) { public int End => Start + Length; }
record Chapter(int Id, string Title, int Start, int Length);
class Piece {
  public Project Project = new(); public string? Next; public string LastLine = ""; public int Caret, Words, PanelCount; public List<Panel> Panels = [];
}
record struct Span(int At, int Length) { public int End => At + Length; }

record Lens(string Id, string Short, string Label, string Menu, string Key, string Waiting, string Glyph) {
  public static readonly Lens[] All = [
    new("pov", "Point of View", "Another point of view", "Another Point of View", "1", "Looking from where someone else stands", "\uE716"),
    new("extend", "Extend", "Extend", "Extend", "2", "Looking for more room in this moment", "\uE740"),
    new("factcheck", "Fact Check", "Fact check", "Fact Check", "3", "Checking the claims and finding sources", "\uE73E"),
    new("question", "Question", "Ask me something", "Ask Me Something", "4", "Thinking of one good question", "\uE9CE"),
    new("reader", "First Reader", "First reader", "First Reader", "5", "Reading it for the first time", "\uE736"),
    new("ask", "Ask", "Ask anything", "Ask Anything…", "K", "Reading the passage", "\uE8F2"),
  ];
  public static Lens Of(string id) => All.First(l => l.Id == id);
}

static class Json {
  public static readonly JsonSerializerOptions Options = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase, DefaultIgnoreCondition = JsonIgnoreCondition.WhenWritingNull, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
  public static T To<T>(this JsonNode? n) => n.Deserialize<T>(Options)!;
  public static string Text(this JsonNode? n, string key) => (string?)n?[key] ?? "";
}

static class Say {
  static readonly DateTime epoch = new(2001, 1, 1, 0, 0, 0, DateTimeKind.Utc);
  public static DateTime Date(double seconds) => epoch.AddSeconds(seconds).ToLocalTime();
  public static double Now => (DateTime.UtcNow - epoch).TotalSeconds;
  public static string Iso(double seconds) => epoch.AddSeconds(seconds).ToString("yyyy-MM-dd'T'HH:mm:ss'Z'", CultureInfo.InvariantCulture);
  public static string Words(int n) => n == 1 ? "1 word" : $"{n:N0} words";
  public static string When(DateTime d) => $"{d:d} {d:t}";
  public static string Left(double modified) {
    DateTime d = Date(modified), now = DateTime.Now;
    if (d.Date == now.Date) return "left today";
    if (d.Date == now.Date.AddDays(-1)) return "left yesterday";
    if ((now - d).TotalDays < 6) return $"left on {d:dddd}";
    return d.Year == now.Year ? $"left in {d:MMMM}" : $"left in {d:MMMM yyyy}";
  }
  /// "Begun June 3, finished December 29", with years only when they differ.
  public static string Span(double begun, double? ended) {
    DateTime a = Date(begun), b = ended is { } e ? Date(e) : DateTime.Now; var form = CultureInfo.CurrentCulture.DateTimeFormat.MonthDayPattern + (a.Year != b.Year ? ", yyyy" : "");
    if (ended == null) return $"Begun {a.ToString(form)}"; return a.Date == b.Date ? $"Begun and finished {b.ToString(form)}" : $"Begun {a.ToString(form)}, finished {b.ToString(form)}";
  }
  public static string Kind(string kind) => char.ToUpperInvariant(kind[0]) + kind[1..];
  public static string Untitled(string kind) => "Untitled " + Kind(kind);
  public static string Capital(string s) => s.Length == 0 ? s : char.ToUpper(s[0]) + s[1..];
  public static string Plain(Exception e) => e is CoreError ? e.Message : e.Message.Split('\n')[0];
  public static bool Blank(string s) => string.IsNullOrWhiteSpace(s);
}
