using Windows.Media.Core;
using Windows.Media.Playback;

namespace AndThen;

/// What is being said right now.
class Speaking { public string Id = Guid.NewGuid().ToString(), Piece = "", Quote = ""; public DateTime Began = DateTime.Now; public double Created = Say.Now; }

/// Ideas said out loud while writing. Each becomes a sticky note beside the line it was said at: to play, to read, and to find again by its tags.
/// The recording and the words stay on this PC; only the words go to the writer's assistant, to be sorted. The Mac's AppModel+Voice.swift does the same.
partial class Model {
  public List<VoiceNote> Voices = []; public Speaking? Speaking; public string? VoiceTag, Playing; public double Played;
  public readonly HashSet<string> Hearing = [], Sorting = [], Deaf = []; public readonly Recorder Recorder = new();
  readonly Dictionary<string, int> voiceAt = []; readonly HashSet<string> leavingVoices = []; Task hearLast = Task.CompletedTask; MediaPlayer? player;
  string? voiceRoom; public Action? KeepVoice;      // takes over what is being changed in an open note
  /// Where sound is worked on: outside the library, so sync never sees it, and empty again each time the app starts.
  string VoiceRoom { get { if (voiceRoom == null) { var d = Path.Combine(Root, "Hearing"); try { if (Directory.Exists(d)) Directory.Delete(d, true); } catch (IOException) { } Directory.CreateDirectory(d); voiceRoom = d; } return voiceRoom; } }
  static readonly Lazy<string> library = new(() => Core.Now("paths").Text("library"));
  static string Tape(string piece, string id) => Path.Combine(library.Value, piece, "voice", id + ".wav");
  static string Kept(string piece, string id) => Path.Combine(library.Value, piece, "voice", id + ".m4a");
  static bool Has(string file) => File.Exists(file) && new FileInfo(file).Length > 0;

  public IEnumerable<VoiceNote> OpenVoices => Voices.Where(v => v.Status == "open");
  /// Every tag in the piece, the most used first.
  public string[] VoiceTags => [.. OpenVoices.SelectMany(v => v.Tags ?? []).GroupBy(t => t).OrderByDescending(g => g.Count()).ThenBy(g => g.Key, StringComparer.Ordinal).Select(g => g.Key)];
  /// Every tag in the order it first came up: those that decide a note's colour before the rest.
  public List<string> VoiceTagOrder { get { var l = OpenVoices.OrderBy(v => v.Created).Select(v => v.Tags ?? []).ToList(); return [.. l.SelectMany(t => t.Take(1)).Concat(l.SelectMany(t => t.Skip(1))).Distinct()]; } }
  public int PlaceOf(VoiceNote v) => Math.Clamp(voiceAt.TryGetValue(v.Id, out var at) ? at : v.At, 0, Draft.Text.Length);

  // MARK: Saying it

  public void ToggleVoice() { if (Speaking != null) FinishVoice(); else BeginVoice(); }
  void BeginVoice() {
    if (Screen != Screen.Writing || Project is not { } p) return;
    StopPlaying(); if (Asking != null) StopAsking();
    if (!Recorder.HasMicrophone) { Speak("No microphone was found."); return; }
    var r = Passage(); var s = new Speaking { Piece = p.Id, Quote = r is { } q ? Anchor(Draft.Text.Substring(q.At, q.Length)) : "" };
    try {
      Directory.CreateDirectory(Path.GetDirectoryName(Tape(p.Id, s.Id))!); Recorder.OnEnd = () => ui.Later("Voice", () => { if (Speaking == s) FinishVoice(); });
      Recorder.Start(Tape(p.Id, s.Id)); voiceAt[s.Id] = r?.At ?? 0; Stir(); Speaking = s; Tell(Part.Bar, Part.Voice); Said?.Invoke("Recording");
    } catch (CoreError e) { Speak(e.Message, "Open Settings", run: MicrophoneSettings); } catch (Exception e) { Log.Write("BeginVoice", e); Tell(e); }
  }
  static void MicrophoneSettings() => _ = Windows.System.Launcher.LaunchUriAsync(new("ms-settings:privacy-microphone"));
  /// Puts the note beside the page at once. Its words and tags follow when they are ready.
  public void FinishVoice() {
    if (Speaking is not { } s) return;
    Recorder.Stop(); Speaking = null; Tell(Part.Bar); var tape = Tape(s.Piece, s.Id); var length = Recorder.Seconds(tape); var at = voiceAt.GetValueOrDefault(s.Id);
    if (length < 0.6 || !Recorder.Heard) {
      voiceAt.Remove(s.Id); Away(tape); Tell(Part.Voice);
      if (length < 0.6) Speak("That was too short to keep."); else Speak("No sound reached And Then. Check that the microphone is on, and that Windows lets desktop apps use it.", "Open Settings", run: MicrophoneSettings);
      return;
    }
    Stick(new() { Id = s.Id, Quote = s.Quote, At = at, Seconds = length, Created = s.Created }, s.Piece); Hear(s.Id, s.Piece);
  }
  public void DropVoice() { if (Speaking is not { } s) return; Recorder.Stop(); Speaking = null; voiceAt.Remove(s.Id); Away(Tape(s.Piece, s.Id)); Tell(Part.Bar, Part.Voice); FocusText(); }
  static void Away(string file) { try { File.Delete(file); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("Away", e); } }
  static List<VoiceNote> VoicesOf(string piece) => Core.Now("voices", new { id = piece }).To<List<VoiceNote>>();
  void Stick(VoiceNote v, string piece) {
    try { if (Project?.Id == piece) { Voices.Add(v); Place(v); SaveVoices(); Tell(Part.Voice); } else Core.Now("saveVoices", new { id = piece, voices = VoicesOf(piece).Append(v) }); } catch (Exception e) { Tell(e); }
  }

  // MARK: Hearing and sorting it

  /// Turns the recording into words and a small file to play, then has it sorted. Anything that fails leaves the note and the recording as they are.
  void Hear(string id, string piece) {
    if (!Hearing.Add(id)) return; Deaf.Remove(id);
    string[] names = Project?.Id == piece && Story?["cast"] is System.Text.Json.Nodes.JsonArray c ? [.. c.Where(e => e.Text("kind") is "person" or "place").Select(e => e.Text("name"))] : [];
    string language = Prefs.VoiceLanguage, tape = Tape(piece, id), kept = Kept(piece, id), room = VoiceRoom; var before = hearLast; hearLast = Work();
    async Task Work() {
      await before;                   // one at a time: it uses a few hundred megabytes for a moment
      try {
        var raw = Has(tape); var samples = await Task.Run(() => Recorder.Samples(raw ? tape : kept, room)); string text;
        try { text = (string)(await Core.Later("hear", new { samples, language, names }))!; } finally { Away(samples); }
        ChangeVoice(id, piece, v => v.Text = text); Emit("voice.heard", new() { ["id"] = piece, ["voice_id"] = id, ["text"] = text });
        if (text != "" && Prefs.TagVoices) Sort(id, piece, false);
      } catch (Exception e) { if (e is not CoreError) Log.Write("Hear", e); Deaf.Add(id); Speak(e is CoreError ? e.Message : "The recording could not be turned into words. It is kept, and you can play it."); }
      try { await Pack(id, piece); } catch (Exception e) { Log.Write("Pack", e); }            // the tape itself can be played too, and is packed the next time
      Hearing.Remove(id); Tell(Part.Voice);
    }
  }
  async Task Pack(string id, string piece) {
    string tape = Tape(piece, id), kept = Kept(piece, id), room = VoiceRoom; if (!Has(tape)) return;
    if (!Has(kept)) await Task.Run(() => Recorder.Pack(tape, kept, room));
    if (Playing == id) StopPlaying(); Away(tape); After("sync", 20, () => Sync(false));
  }
  public void Sort(string id, string? piece, bool asked) {
    piece ??= Project?.Id; if (piece == null) return; var here = Project?.Id == piece;
    if ((here ? Voices : VoicesOf(piece)).FirstOrDefault(v => v.Id == id) is not { Text: { Length: > 0 } text } v || !Sorting.Add(id)) return;
    var ask = new { text, quote = v.Quote, title = here ? Project!.Title : "", inUse = here ? VoiceTags : [] }; Tell(Part.Voice);
    Try(async () => {
      try { var tags = (await Core.Later("fileVoice", ask)).To<List<string>>(); ChangeVoice(id, piece, x => { if (asked || x.Tags == null) x.Tags = tags; }); }      // the writer's own tags are never replaced unasked
      catch (CoreError e) { if (asked) Speak(e.Message); }              // without an assistant the note is simply not sorted
      finally { Sorting.Remove(id); Tell(Part.Voice); }
    });
  }

  // MARK: Keeping it

  /// Changes one note wherever its piece is now: on the page, or already put away.
  public void ChangeVoice(string id, string? piece, Action<VoiceNote> f) {
    piece ??= Project?.Id; if (piece == null) return;
    try {
      var here = Project?.Id == piece; var all = here ? Voices : VoicesOf(piece); if (all.FirstOrDefault(v => v.Id == id) is not { } v) return;
      f(v); if (!here) { Core.Now("saveVoices", new { id = piece, voices = all }); return; }
      if (VoiceTag is { } t && !VoiceTags.Contains(t)) VoiceTag = null; SaveVoices(); Tell(Part.Voice);
    } catch (Exception e) { Tell(e); }
  }
  /// Where each one stands is brought up to date as well, so it is found again after the words around it have changed.
  void SaveVoices() {
    if (Project is not { } p || Voices.Count == 0) return;
    foreach (var v in OpenVoices) {
      if (!voiceAt.TryGetValue(v.Id, out var at)) continue; v.At = at; var t = Draft.Text; if (t.Length == 0 || v.Quote != "" && Find(v.Quote).Count > 0) continue;
      var r = Styler.Around(t, Math.Min(at, t.Length)); var words = t.Substring(r.At, r.Length).Trim(); if (words != "") v.Quote = Anchor(words);
    }
    try { Core.Now("saveVoices", new { id = p.Id, voices = Voices }); } catch (Exception e) { Tell(e); }
    After("sync", 20, () => Sync(false));
  }
  /// Finds its line again: the words it was left beside, or the place they were at.
  void Place(VoiceNote v) => voiceAt[v.Id] = Find(v.Quote) is { Count: > 0 } f ? f.MinBy(x => Math.Abs(x.At - v.At)).At : Math.Clamp(v.At, 0, Draft.Text.Length);
  void MoveVoices(int at, int gone, int come) { foreach (var (k, x) in voiceAt.ToList()) if (x >= at) voiceAt[k] = x >= at + gone ? x + come - gone : at; }
  /// A note goes along when its words were moved, or came back after an undo.
  void FollowVoices() {
    foreach (var v in OpenVoices) { if (v.Quote == "") continue; var at = PlaceOf(v); if (at + v.Quote.Length <= Draft.Text.Length && string.CompareOrdinal(Draft.Text, at, v.Quote, 0, v.Quote.Length) == 0) continue; if (Find(v.Quote) is { Count: > 0 } f) voiceAt[v.Id] = f.MinBy(x => Math.Abs(x.At - at)).At; }
    if (Voices.Count > 0) Tell(Part.VoicePlaces);
  }
  /// Reads the notes of the piece just opened. A recording cut short by a crash is found here and kept.
  void ReadVoices(string id) {
    Voices = VoicesOf(id); voiceAt.Clear(); VoiceTag = null; Voices.ForEach(Place);
    // Removed, but the app was closed before its recording could go.
    foreach (var v in Voices.Where(v => v.Status == "dismissed" && !leavingVoices.Contains(v.Id) && (v.Text != "" || HasRecording(v))).ToList()) WipeVoice(v.Id, id);
    var folder = Path.Combine(library.Value, id, "voice");
    if (Directory.Exists(folder)) foreach (var f in Directory.GetFiles(folder, "*.wav")) {
      var v = Path.GetFileNameWithoutExtension(f); if (Hearing.Contains(v)) continue; var length = Recorder.Seconds(f);
      if (length < 0.6) { Away(f); continue; }
      try { Recorder.Mend(f); } catch (IOException e) { Log.Write("Mend", e); continue; }
      if (Voices.FirstOrDefault(x => x.Id == v) is { } known) { if (known.Text != null) Try(async () => { try { await Pack(v, id); } catch (Exception e) when (e is not CoreError) { Log.Write("Pack", e); } catch (CoreError) { } }); continue; }
      Stick(new() { Id = v, Quote = Passage() is { } q ? Anchor(Draft.Text.Substring(q.At, q.Length)) : "", At = Draft.Selection.At, Seconds = length, Created = Say.Now }, id);
    }
    HearRest();
  }
  void HearRest() { if (Project is { } p) foreach (var v in OpenVoices.Where(v => v.Text == null && HasRecording(v)).ToList()) Hear(v.Id, p.Id); }
  /// What a sync brought. Notes still being worked on here are worked on in the new list.
  void VoicesPulled(string id) {
    try { var now = VoicesOf(id); if (System.Text.Json.JsonSerializer.Serialize(now) != System.Text.Json.JsonSerializer.Serialize(Voices)) { Voices = now; if (VoiceTag is { } t && !VoiceTags.Contains(t)) VoiceTag = null; } } catch (CoreError) { }
    Voices.ForEach(Place); HearRest(); Tell(Part.Voice);
  }
  void PutVoicesDown() { KeepVoice?.Invoke(); KeepVoice = null; FinishVoice(); StopPlaying(); SaveVoices(); }
  void CloseVoices() { PutVoicesDown(); Voices = []; voiceAt.Clear(); VoiceTag = null; }
  string? RecordingOf(VoiceNote v) => Project is { } p ? new[] { Kept(p.Id, v.Id), Tape(p.Id, v.Id) }.FirstOrDefault(Has) : null;
  bool HasRecording(VoiceNote v) => RecordingOf(v) != null;

  /// Takes a note away. The recording itself goes when the chance to put it back has passed. Sync carries files but never deletes
  /// them, so an empty one is left in its place, and that takes the sound off the writer's other devices too.
  public void RemoveVoice(string id) {
    if (Project?.Id is not { } piece || Voices.All(v => v.Id != id)) return; if (Playing == id) StopPlaying();
    ChangeVoice(id, piece, v => v.Status = "dismissed"); Speak("The voice note is removed.", "Put Back", run: () => ChangeVoice(id, piece, v => v.Status = "open")); leavingVoices.Add(id);
    Try(async () => { await Task.Delay(12000); leavingVoices.Remove(id); if (VoicesOf(piece).FirstOrDefault(v => v.Id == id)?.Status == "dismissed") WipeVoice(id, piece); });
  }
  void WipeVoice(string id, string piece) {
    Away(Tape(piece, id)); var kept = Kept(piece, id); try { if (File.Exists(kept)) File.WriteAllBytes(kept, []); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { Log.Write("WipeVoice", e); return; }      // tried again when the piece is next opened
    ChangeVoice(id, piece, v => { v.Text = ""; v.Quote = ""; v.Tags = []; });
  }
  /// Only ever runs from the writer's own click.
  public void InsertVoice(string id) {
    if (Voices.FirstOrDefault(v => v.Id == id) is not { Text: { Length: > 0 } words } v) return;
    var t = Draft.Text; var end = Styler.Around(t, PlaceOf(v)).End; Draft.Replace(new(end, 0), end == 0 ? words : t[end - 1] == '\n' ? "\n" + words + "\n" : "\n\n" + words, "Insert"); FocusText();
  }
  /// Shows where it was said. The caret stays where the writer left it.
  public void ShowVoice(VoiceNote v) { if (v.Quote == "") Draft.Center(PlaceOf(v)); else ShowWords(v.Quote); }

  // MARK: Playing it

  public void PlayVoice(string id) {
    if (Playing == id) { StopPlaying(); return; }
    StopPlaying(); if (Speaking != null || Voices.FirstOrDefault(v => v.Id == id) is not { } v) return;
    if (RecordingOf(v) is not { } file) { Speak("The recording is not on this PC yet. It comes with the next sync."); return; }
    var p = player = new() { AudioCategory = MediaPlayerAudioCategory.Speech }; p.CommandManager.IsEnabled = false; Playing = id; Tell(Part.Voice);
    p.MediaEnded += (_, _) => ui.Later("Played", () => { if (player == p) StopPlaying(); });
    p.MediaFailed += (_, e) => { var why = e.Error; ui.Later("Played", () => { if (player != p) return; StopPlaying(); Speak(why == MediaPlayerError.SourceNotSupported ? "Windows could not play this recording." : "The recording could not be played. Check that sound is on."); }); };
    p.Source = MediaSource.CreateFromUri(new(file)); p.Play(); FollowPlaying();
  }
  void FollowPlaying() => After("playing", 0.1, () => { if (player is not { } p) return; var s = p.PlaybackSession; Played = s.NaturalDuration.TotalSeconds is > 0 and var n ? Math.Clamp(s.Position.TotalSeconds / n, 0, 1) : 0; Tell(Part.Played); FollowPlaying(); });
  public void StopPlaying() { Stop("playing"); if (player is { } p) { player = null; var s = p.Source as MediaSource; p.Source = null; p.Dispose(); s?.Dispose(); } if (Playing == null) return; Playing = null; Played = 0; Tell(Part.Voice); }
}
