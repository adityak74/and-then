using System.Text.Json.Nodes;

namespace AndThen;

enum Beginning { Page, Question, Going, Drawing, Eyes, Done }

/// The person's choices, in prefs.json beside the library. No secrets: those are in Credential Manager.
class Prefs {
  readonly string file;
  readonly JsonObject o;
  public Prefs(string root) {
    file = Path.Combine(root, "prefs.json");
    JsonObject? had = null;
    try { if (File.Exists(file)) had = JsonNode.Parse(File.ReadAllText(file)) as JsonObject; } catch (Exception e) { Log.Write("Prefs", e); }
    o = had ?? new();
    Model = o["model"] is { } m ? m.To<ModelSettings>() : new();
    var s = (int?)o["beginning"] is int n && Enum.IsDefined((Beginning)n) ? (Beginning)n : ChosenPaper ? Beginning.Done : Beginning.Page;
    // Until 0.1.4 every piece shared one page. The older pieces stay on the one they had then.
    if (o["papersSince"] == null) { o["papersSince"] = Say.Now; o["paperBefore"] = Paper; Write(); }
    step = s == Beginning.Drawing ? Beginning.Going : s == Beginning.Eyes ? Beginning.Done : s;      // closed in the middle: pick up from the writing
    Core.Now("settings", new { model = Model });
  }
  T Get<T>(string k, T or) { try { return o[k] is { } v ? v.GetValue<T>() : or; } catch { return or; } }
  void Set<T>(string k, T v) { o[k] = v is null ? null : JsonValue.Create(v); Write(); }
  void Write() {
    try {
      Directory.CreateDirectory(Path.GetDirectoryName(file)!);
      var t = file + ".new"; File.WriteAllText(t, o.ToJsonString(new() { WriteIndented = true })); File.Move(t, file, true);
    } catch (Exception e) { Log.Write("Prefs.Write", e); }
  }

  public string Paper { get => Get("paper", "office"); set => Set("paper", value); }
  public double PapersSince => Get("papersSince", 0.0); public string PaperBefore => Get("paperBefore", "office");
  public bool Updates { get => Get("updates", true); set => Set("updates", value); }
  public double? UpdateCheck { get => (double?)o["updateCheck"]; set => Set("updateCheck", value); }
  public string? UpdateTold { get => (string?)o["updateTold"]; set => Set("updateTold", value); } public double? UpdateToldAt { get => (double?)o["updateToldAt"]; set => Set("updateToldAt", value); }
  public bool ChosenPaper { get => Get("chosenPaper", false); set => Set("chosenPaper", value); }
  Beginning step;
  public Beginning Step { get => step; set { step = value; Set("beginning", (int)value); } }
  public int Asked { get => Get("beginningAsked", 0); set => Set("beginningAsked", value); }
  public bool StripOn { get => Get("stripOn", true); set => Set("stripOn", value); }
  public bool AutoDraw { get => Get("autoDraw", true); set => Set("autoDraw", value); }
  public bool ReadAlong { get => Get("readAlong", true); set => Set("readAlong", value); }
  public bool TagVoices { get => Get("tagVoices", true); set => Set("tagVoices", value); }
  public string VoiceLanguage { get => (string?)o["voiceLanguage"] ?? Core.Now("languages").Text("usual"); set => Set("voiceLanguage", value); }
  public double TextScale { get => Math.Clamp(Get("textScale", 1.0), 0.8, 1.6); set => Set("textScale", Math.Round(Math.Clamp(value, 0.8, 1.6), 1)); }
  public string Face { get => Get("face", ""); set => Set("face", value); }
  public string Side { get => Get("side", "story"); set => Set("side", value); }
  public string Sync { get => Get("sync", "off"); set => Set("sync", value); }
  public string SyncFolder { get => Get("syncFolder", ""); set => Set("syncFolder", value); }
  public string DriveClient { get => Get("driveClient", ""); set => Set("driveClient", value); }
  public double? LastSync { get => (double?)o["lastSync"]; set => Set("lastSync", value); }
  public string? OpenPiece { get => (string?)o["openPiece"]; set => Set("openPiece", value); }
  public int? Caret(string id) => (int?)o["carets"]?[id];
  public void Caret(string id, int at) { if (o["carets"] is not JsonObject c) o["carets"] = c = new(); c[id] = at; Write(); }
  public int[]? Window { get => o["window"]?.To<int[]>(); set { o["window"] = JsonNode.Parse(System.Text.Json.JsonSerializer.Serialize(value)); Write(); } }
  public bool Maximized { get => Get("maximized", false); set => Set("maximized", value); }

  public ModelSettings Model { get; private set; }
  public void SetModel(Action<ModelSettings> f) {
    f(Model); o["model"] = System.Text.Json.JsonSerializer.SerializeToNode(Model, Json.Options); Write();
    Core.Now("settings", new { model = Model });
  }
  public bool Taught(string lens) => o["taught"] is JsonArray a && a.Any(x => (string?)x == lens);
  public void Teach(string lens) { if (Taught(lens)) return; if (o["taught"] is not JsonArray a) o["taught"] = a = []; a.Add(lens); Write(); }
  /// Agents keep the colour they were first given.
  public int Slot(string author) {
    if (author == "claude") return 0;
    if (o["agentSlots"] is not JsonObject d) o["agentSlots"] = d = new();
    if (d[author] is { } n) return (int)n;
    var s = 1 + d.Count; d[author] = s; Write(); return s;
  }
}
