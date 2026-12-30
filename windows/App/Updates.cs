using System.Diagnostics;
using System.Net.Http;
using System.Security.Cryptography;
using System.Text.Json.Nodes;

namespace AndThen;

/// Finds a newer version that has a Windows installer, gets it and checks it. It asks for GitHub's public list of releases and sends nothing about the person or their writing.
/// The Mac's updater swaps one .app for another (Sources/ATStore/Updater.swift); here the installer does the work, as it did the first time.
static class Updates {
  const string Repo = "adityak74/and-then"; public const string Site = "https://adityakarnam.com/and-then/#install";
  public static readonly string Current = typeof(Updates).Assembly.GetName().Version?.ToString(3) ?? "0";
  /// Only a copy put here by the installer replaces itself or looks by itself. One built from source looks when it is asked to.
  public static readonly bool Installed = File.Exists(Path.Combine(AppContext.BaseDirectory, "unins000.exe"));
  // Test runs may be pointed at a stand-in on this PC.
  static readonly string? stand = Environment.GetEnvironmentVariable("ANDTHEN_HOME") is { Length: > 0 } && Environment.GetEnvironmentVariable("ANDTHEN_RELEASES") is { } u && u.StartsWith("http://127.0.0.1:") ? u : null;
  public static bool Looks => Installed || stand != null;
  static readonly string list = stand ?? $"https://api.github.com/repos/{Repo}/releases", files = stand != null ? stand + "/download" : $"https://github.com/{Repo}/releases/download";
  static readonly HttpClient web = Client();
  static HttpClient Client() { var c = new HttpClient { Timeout = TimeSpan.FromMinutes(20) }; c.DefaultRequestHeaders.UserAgent.ParseAdd("AndThen"); c.DefaultRequestHeaders.Accept.ParseAdd("*/*"); return c; }
  static string Setup(string v) => $"And-Then-{v}-windows-x64-setup.exe";
  static string Folder => Path.Combine(Path.GetTempPath(), "And Then update");

  static Version? Number(string s) => s.Split('.') is { Length: 3 } p && p.All(x => x.Length is > 0 and < 7 && x.All(char.IsAsciiDigit)) ? new(int.Parse(p[0]), int.Parse(p[1]), int.Parse(p[2])) : null;
  /// The newest version with an installer for Windows and its checksum, if it is newer than this one. A release for the Mac alone does not count.
  public static async Task<string?> Check() {
    using var soon = new CancellationTokenSource(TimeSpan.FromSeconds(20)); JsonArray all;
    using (var r = await web.GetAsync(list + "?per_page=30", soon.Token)) {
      if (!r.IsSuccessStatusCode) throw new CoreError("GitHub did not say which version is the latest. Try again later.");
      try { all = JsonNode.Parse(await r.Content.ReadAsStringAsync(soon.Token))!.AsArray(); } catch (Exception e) when (e is System.Text.Json.JsonException or InvalidOperationException) { throw new CoreError("GitHub did not say which version is the latest. Try again later."); }
    }
    return all.Where(o => o.Text("tag_name").StartsWith('v') && (bool?)o!["draft"] != true && (bool?)o["prerelease"] != true)
      .Select(o => (Name: o.Text("tag_name")[1..], Files: o!["assets"]?.AsArray().Select(a => a.Text("name")).ToHashSet() ?? []))
      .Where(o => Number(o.Name) is { } n && n > Number(Current) && o.Files.Contains(Setup(o.Name)) && o.Files.Contains(Setup(o.Name) + ".sha256"))
      .MaxBy(o => Number(o.Name)).Name;
  }
  /// Downloads the installer and checks it against its checksum and its own name and number.
  public static async Task<string> Get(string v) {
    if (Number(v) == null) throw new CoreError("The new version is not ready to download yet. Try again later.");
    Tidy(); Directory.CreateDirectory(Folder); var file = Path.Combine(Folder, Setup(v)); var from = $"{files}/v{v}/{Setup(v)}";
    try {
      string want; using (var r = await web.GetAsync(from + ".sha256")) { var s = r.IsSuccessStatusCode ? await r.Content.ReadAsStringAsync() : ""; want = s.Length >= 64 ? s[..64].ToLowerInvariant() : ""; }
      if (want.Length != 64 || !want.All(char.IsAsciiHexDigit)) throw new CoreError("The new version is not ready to download yet. Try again later.");
      using (var r = await web.GetAsync(from, HttpCompletionOption.ResponseHeadersRead)) {
        if (!r.IsSuccessStatusCode) throw new CoreError("The new version is not ready to download yet. Try again later.");
        await using var to = File.Create(file); await r.Content.CopyToAsync(to);
      }
      string got; await using (var f = File.OpenRead(file)) got = Convert.ToHexStringLower(await SHA256.HashDataAsync(f));
      if (got != want) throw new CoreError("The download does not match its checksum, so it was not installed. Try again later.");
      var i = FileVersionInfo.GetVersionInfo(file); if (i.ProductName?.Trim() != "And Then" || i.ProductVersion?.Trim() != v) throw new CoreError("The download is not the version it should be, so it was not installed. Try again later.");
      return file;
    } catch { Tidy(); throw; }
  }
  public static void Tidy() { try { if (Directory.Exists(Folder)) Directory.Delete(Folder, true); } catch (Exception e) when (e is IOException or UnauthorizedAccessException) { } }
  /// The installer waits for this copy to close, puts the new one in its place and opens it.
  public static void Install(string file) { using var p = Process.Start(new ProcessStartInfo(file, $"/SILENT /SUPPRESSMSGBOXES /NORESTART /CURRENTUSER /AFTER={Environment.ProcessId} /REOPEN=1") { UseShellExecute = false }); }
}

partial class Model {
  // MARK: New versions. One quiet line says there is one; nothing is downloaded or changed until the writer says so.
  bool updating; string? update; public Func<string, bool>? Replace;

  /// Every time the app opens, about once an hour while it stays open, and on coming back to it, since timers stand still while a PC sleeps.
  void WatchForUpdates() {
    if (!Updates.Looks) return; Updates.Tidy();
    After("update", 5, () => { if (Prefs.Updates) LookForUpdate(false); Hourly(); });
    void Hourly() => After("update", 3600, () => { LookIfDue(); Hourly(); });
  }
  public void LookIfDue() { if (Updates.Looks && Prefs.Updates && !updating && update == null && Math.Abs(Say.Now - (Prefs.UpdateCheck ?? -1e9)) >= 3500) LookForUpdate(false); }
  public void LookForUpdate(bool asked) {
    if (updating) { if (asked) Speak("The new version is on its way."); return; }
    if (update is { } f) { OfferRestart(f); return; }
    Prefs.UpdateCheck = Say.Now;
    async void Go() {
      try { if (await Updates.Check() is { } v) { if (asked) Offer(v); else OfferWhenQuiet(v); } else if (asked) Speak($"You have the newest version, {Updates.Current}."); }
      catch (Exception e) { if (asked) Speak(e is CoreError ? e.Message : "GitHub could not be reached. Check your connection and try again."); }
    }
    Go();
  }
  /// Not while words are arriving, not in focus mode, and not about the same version again the same day.
  void OfferWhenQuiet(string v) {
    if (Prefs.UpdateTold == v && Prefs.UpdateToldAt is { } d && Say.Now - d is >= 0 and < 86400) return;
    if (Typing || FocusMode || Screen == Screen.FirstRun || Dialogs.Open) { After("offer", 20, () => OfferWhenQuiet(v)); return; }
    Prefs.UpdateTold = v; Prefs.UpdateToldAt = Say.Now; Offer(v);
  }
  void Offer(string v) {
    if (Updates.Installed) Speak($"And Then {v} is ready.", "Update and Reopen", true, () => GetUpdate(v), calm: true);
    else Speak($"And Then {v} is ready.", "Get It", true, () => Process.Start(new ProcessStartInfo(Updates.Site) { UseShellExecute = true })?.Dispose(), calm: true);
  }
  void GetUpdate(string v) {
    if (updating) return; updating = true; var n = edits; var getting = $"Getting And Then {v}. You can keep writing."; Speak(getting, lasting: true, calm: true);
    void Drop() { Notices.RemoveAll(x => x.Text == getting); Tell(Part.Notices); }
    async void Go() {
      try { var f = await Updates.Get(v); updating = false; update = f; Drop(); if (edits == n && !Dialogs.Open) Restart(f); else OfferRestart(f); }      // whoever went on writing is asked again
      catch (Exception e) { updating = false; Drop(); if (e is not CoreError) Log.Write("Update", e); Speak(e is CoreError ? e.Message : "The download did not finish. Check your connection and try again.", "Try Again", true, () => GetUpdate(v)); }
    }
    Go();
  }
  void OfferRestart(string f) => Speak("The new version is ready. It opens where you are now.", "Reopen Now", true, () => Restart(f), calm: true);
  void Restart(string f) { try { Replace?.Invoke(f); } catch (Exception e) { Log.Write("Restart", e); update = null; Speak("The new version could not be started, so nothing was changed. Try again later."); } }
}
