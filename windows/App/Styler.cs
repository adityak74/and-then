using System.Text.RegularExpressions;

namespace AndThen;

enum Role { Ink, Faint, Accent, Bright, Mark }
enum Side { Natural, Center, Right }

/// How one run of a paragraph looks. Later ones win over earlier ones where they overlap; null leaves a thing as it is.
record struct Run(int At, int Length, bool? Bold = null, bool? Italic = null, double? Size = null, Role? Role = null, bool Code = false);
record struct Para(int At, int Length, Side Align, double Left, double Right, bool Rtl, List<Run> Runs) {
  public readonly int End => At + Length;
  /// Nothing about it differs from ordinary writing.
  public readonly bool Plain => Align == Side.Natural && Left == 0 && Right == 0 && !Rtl && Runs.Count == 0;
}

/// Light styling for Markdown and Fountain, by the same rules as the Mac's Styler. It never changes a character.
partial class Styler(TextSpec spec, bool screenplay) {
  /// The paragraph around a place, with its line end.
  public static Span Around(string s, int at) {
    at = Math.Clamp(at, 0, s.Length);
    var a = at == 0 ? 0 : s.LastIndexOf('\n', at - 1) + 1; var b = at >= s.Length ? -1 : s.IndexOf('\n', at);
    return new(a, (b < 0 ? s.Length : b + 1) - a);
  }
  public static Span Paragraphs(string s, Span r) { var a = Around(s, r.At); var b = Around(s, r.Length > 0 ? r.End - 1 : r.End); return new(a.At, Math.Max(a.End, b.End) - a.At); }
  public static bool Blank(string s, Span r) => s.AsSpan(r.At, r.Length).IsWhiteSpace();

  /// The whole lines that need another look after an edit. A screenplay line depends on its neighbours, so its block comes along.
  public Span Reach(Span edited, string s) {
    var r = Paragraphs(s, edited);
    if (!screenplay) return r;
    int a = r.At, b = r.End;
    for (var i = 0; i < 12 && a > 0; i++) { var p = Around(s, a - 1); if (Blank(s, p)) break; a = p.At; }
    for (var i = 0; i < 12 && b < s.Length; i++) { var n = Around(s, b); if (Blank(s, n)) break; b = n.End; }
    if (a > 0) a = Around(s, a - 1).At;
    return new(a, b - a);
  }

  public List<Para> Style(string s, Span range) {
    var all = new List<Para>(); bool before = true, talking = false;
    if (screenplay && range.At > 0) before = Blank(s, Around(s, range.At - 1));
    bool? way = range.At > 0 ? Rtl(s, Around(s, range.At - 1)) : null;
    var i = range.At;
    do {
      var p = Around(s, i); if (p.Length == 0 && all.Count > 0) break;
      var q = screenplay ? Fountain(s, p, ref before, ref talking) : Markdown(s, p);
      way = Rtl(s, p) ?? way;
      if (way == true) q = q with { Rtl = true };
      all.Add(q); i = p.End;
      if (p.Length == 0) break;
    } while (i < range.End);
    return all;
  }

  /// True for right to left, false for left to right, null when there is no letter to go by.
  public static bool? Rtl(string s, Span r) {
    for (var i = r.At; i < Math.Min(r.End, r.At + 200); i++) {
      var c = s[i];
      if (c is >= '\u0590' and <= '\u08FF' or >= '\uFB1D' and <= '\uFEFC') return true;
      if (char.IsSurrogate(c) || char.IsLetter(c)) return false;
    }
    return null;
  }

  // Letters may not touch the outside of a mark, except in scripts that write without spaces.
  const string W = @"[\w-[\u1100-\u11FF\u3040-\u30FF\u3130-\u318F\u3400-\u4DBF\u4E00-\u9FFF\uAC00-\uD7AF\uF900-\uFAFF\u0E00-\u0E7F]]";
  [GeneratedRegex(@"(?<![\\*]|" + W + @")(\*\*\*)(?=[^\s*])(.+?)(?<=[^\s*])\1(?!\*|" + W + ")")] private static partial Regex Both();
  [GeneratedRegex(@"(?<![\\*]|" + W + @")(\*\*|__)(?=[^\s*])(.+?)(?<=\S)\1(?!\*|" + W + ")")] private static partial Regex Strong();
  [GeneratedRegex(@"(?<![\\*_]|" + W + @")([*_])(?![\s*_])(.+?)(?<![\s*_\\])\1(?![*_]|" + W + ")")] private static partial Regex Slanted();
  [GeneratedRegex(@"\[([^\]\n]+)\](\([^)\n]+\))")] private static partial Regex Link();
  [GeneratedRegex(@"`([^`\n]+)`")] private static partial Regex Code();
  [GeneratedRegex(@"^(\.(?=[^.])|(INT|EXT|EST|INT\.?/EXT|I/E)[. ])", RegexOptions.IgnoreCase | RegexOptions.CultureInvariant)] private static partial Regex Scene();

  Para Markdown(string s, Span p) {
    var runs = new List<Run>(); var plain = new Para(p.At, p.Length, Side.Natural, 0, 0, false, runs);
    var line = s.AsSpan(p.At, p.Length); var first = 0;
    while (first < line.Length && line[first] is ' ' or '\t' or '\n') first++;
    if (first >= line.Length) return plain;
    var c = line[first];
    if (c == '#') {
      var n = 0; while (first + n < line.Length && line[first + n] == '#') n++;
      if (n <= 6 && first + n < line.Length && line[first + n] == ' ') {
        runs.Add(new(p.At, p.Length, Bold: true, Size: spec.Heading(n), Role: Role.Bright)); runs.Add(new(p.At + first, n, Role: Role.Mark));
        return plain;
      }
    }
    if (c is '*' or '-' && p.Length < 16) {
      var l = string.Concat(line.ToString().Where(x => !char.IsWhiteSpace(x)));
      if (l.Length >= 3 && l.All(x => x == c)) { runs.Add(new(p.At, p.Length, Role: Role.Faint)); return plain with { Align = Side.Center }; }
    }
    if (c == '>') { plain = plain with { Left = spec.Line * 0.7 }; runs.Add(new(p.At, p.Length, Italic: true)); runs.Add(new(p.At + first, 1, Role: Role.Mark)); }
    if (line.IndexOfAny("*_[`") < 0) return plain;
    var text = line.ToString();
    void Dim(int at, int n) => runs.Add(new(p.At + at, n, Role: Role.Mark));
    foreach (var (re, what) in new[] { (Both(), 4), (Strong(), 0), (Slanted(), 1), (Link(), 2), (Code(), 3) })
      foreach (Match m in re.Matches(text)) {
        if (what is 0 or 1 or 4) {
          int k = m.Groups[1].Length; var inner = m.Groups[2];
          runs.Add(new(p.At + inner.Index, inner.Length, Bold: what != 1 ? true : null, Italic: what != 0 ? true : null, Role: what != 1 ? Role.Bright : null));
          Dim(m.Index, k); Dim(m.Index + m.Length - k, k);
        } else if (what == 2) {
          var g = m.Groups[1]; runs.Add(new(p.At + g.Index, g.Length, Role: Role.Accent));
          Dim(m.Groups[2].Index, m.Groups[2].Length); Dim(m.Index, 1); Dim(g.Index + g.Length, 1);
        } else { var g = m.Groups[1]; runs.Add(new(p.At + g.Index, g.Length, Size: spec.Size * 0.9, Code: true)); Dim(m.Index, 1); Dim(m.Index + m.Length - 1, 1); }
      }
    return plain;
  }

  Para Fountain(string s, Span p, ref bool before, ref bool talking) {
    var runs = new List<Run>(); var plain = new Para(p.At, p.Length, Side.Natural, 0, 0, false, runs);
    var line = s.Substring(p.At, p.Length).Trim();
    if (line.Length == 0) { before = true; talking = false; return plain; }
    var was = before; before = false;
    double em = spec.Cell, room = spec.Column;
    if (line[0] is '#' or '=') { runs.Add(new(p.At, p.Length, Bold: line[0] == '#' ? true : null, Italic: line[0] == '=' ? true : null, Role: Role.Faint)); return plain; }
    if (Scene().IsMatch(line)) { runs.Add(new(p.At, p.Length, Bold: true, Role: Role.Bright)); talking = false; return plain; }
    if (line[0] == '>' && line[^1] == '<') return plain with { Align = Side.Center };
    var caps = line.Any(char.IsUpper) && !line.Any(char.IsLower);
    if (line[0] == '>' || (was && caps && line.EndsWith("TO:", StringComparison.Ordinal))) return plain with { Align = Side.Right };
    if (talking) return plain with { Left = Math.Min(line[0] == '(' ? em * 16 : em * 10, room * 0.26), Right = Math.Min(em * 12, room * 0.2) };
    var next = p.End < s.Length && !Blank(s, Around(s, p.End));
    if (was && (line[0] == '@' || (caps && line.Length < 45)) && next) { runs.Add(new(p.At, p.Length, Role: Role.Bright)); talking = true; return plain with { Left = Math.Min(em * 22, room * 0.36) }; }
    return plain;
  }
}
