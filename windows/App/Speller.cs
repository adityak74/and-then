using System.Runtime.InteropServices;
using System.Runtime.InteropServices.ComTypes;

namespace AndThen;

/// Windows' own spelling checker, asked directly. The text box can check too, but then it also changes words by itself
/// ("neighbour" becomes "neighbor" on an American PC), and putting them back while one types can cost a letter. Here a mistake is only underlined.
static class Speller {
  [ComImport, Guid("8E018A9D-2415-4677-BF08-794EA61F94BB"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IFactory { IEnumString SupportedLanguages(); [return: MarshalAs(UnmanagedType.Bool)] bool IsSupported([MarshalAs(UnmanagedType.LPWStr)] string language); IChecker Create([MarshalAs(UnmanagedType.LPWStr)] string language); }
  [ComImport, Guid("B6FD0B71-E2BC-4653-8D05-F197E412770B"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IChecker {
    [return: MarshalAs(UnmanagedType.LPWStr)] string Language(); IErrors Check([MarshalAs(UnmanagedType.LPWStr)] string text); [PreserveSig] int Suggest([MarshalAs(UnmanagedType.LPWStr)] string word, out IEnumString all);
    void Add([MarshalAs(UnmanagedType.LPWStr)] string word); void Ignore([MarshalAs(UnmanagedType.LPWStr)] string word);
  }
  [ComImport, Guid("803E3BD4-2828-4410-8290-418D1D73C762"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IErrors { [PreserveSig] int Next(out IError? error); }
  [ComImport, Guid("B7C82D61-FBE8-4B47-9B27-6C0D2E0DE0A3"), InterfaceType(ComInterfaceType.InterfaceIsIUnknown)] interface IError { uint Start(); uint Length(); }

  static readonly Lock gate = new(); static readonly Dictionary<string, IChecker?> made = []; static readonly Dictionary<(string, string), Span[]> known = [];
  static IChecker? For(string language) {
    if (made.TryGetValue(language, out var c)) return c;
    try { var f = (IFactory)Activator.CreateInstance(Type.GetTypeFromCLSID(new("7AB36653-1796-484B-BDFA-E74F1DB7C1DC"))!)!; c = f.IsSupported(language) ? f.Create(language) : null; } catch (Exception e) { Log.Write("Speller", e); }
    return made[language] = c;
  }
  /// The language one types in now.
  public static string Language { get { try { return Windows.Globalization.Language.CurrentInputMethodLanguageTag; } catch { return System.Globalization.CultureInfo.CurrentUICulture.Name; } } }

  /// The words of one paragraph that are not in the dictionary. Names in capitals are left alone.
  public static Span[] Check(string text, string language) {
    lock (gate) {
      if (known.TryGetValue((text, language), out var had)) return had;
      var all = new List<Span>();
      try {
        if (For(language) is { } c && !string.IsNullOrWhiteSpace(text)) {
          var e = c.Check(text); while (e.Next(out var x) == 0 && x != null) { int at = (int)x.Start(), n = (int)x.Length(); if (n > 0 && at + n <= text.Length && text.AsSpan(at, n) is var w && w.ContainsAnyInRange('a', 'z') | w.ContainsAnyExceptInRange('\0', '\u007F')) all.Add(new(at, n)); }
        }
      } catch (Exception e) { Log.Write("Speller.Check", e); }
      if (known.Count > 4000) known.Clear(); return known[(text, language)] = [.. all];
    }
  }
  public static List<string> Suggest(string word, string language) {
    var l = new List<string>();
    lock (gate) try { if (For(language) is { } c && c.Suggest(word, out var e) == 0) { var one = new string[1]; while (l.Count < 4 && e.Next(1, one, IntPtr.Zero) == 0) if (one[0] != word) l.Add(one[0]); } } catch (Exception e) { Log.Write("Speller.Suggest", e); }
    return l;
  }
  /// Into the person's own Windows dictionary, or only until the app closes.
  public static void Accept(string word, string language, bool forGood) { lock (gate) { try { if (For(language) is { } c) { if (forGood) c.Add(word); else c.Ignore(word); } } catch (Exception e) { Log.Write("Speller.Accept", e); } known.Clear(); } }
}
