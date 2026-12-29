using System.Collections.Concurrent;
using System.Runtime.InteropServices;
using System.Text.Json;
using System.Text.Json.Nodes;

namespace AndThen;

/// The shared Swift core, in AndThenCore.dll. Every call is a name and a JSON object; see windows/Core/Core.swift.
static partial class Core {
  const string Dll = "AndThenCore";
  [LibraryImport(Dll)] private static partial void at_main();
  [LibraryImport(Dll)] private static unsafe partial void at_listen(delegate* unmanaged[Cdecl]<long, byte*, void> f);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] private static partial nint at_now(string method, string json);
  [LibraryImport(Dll, StringMarshalling = StringMarshalling.Utf8)] private static partial void at_later(long id, string method, string json);
  [LibraryImport(Dll)] private static partial void at_stop(long id);
  [LibraryImport(Dll)] private static partial void at_free(nint p);

  static readonly ConcurrentDictionary<long, TaskCompletionSource<JsonNode?>> waiting = new();
  static long last;
  /// Something the core has to say by itself. Raised on a thread of the core.
  public static event Action<string, JsonObject>? Told;

  /// The thread that loads the core becomes Swift's main thread, so it gets one of its own and never ends.
  public static unsafe void Start() {
    using var ready = new ManualResetEventSlim();
    Exception? failed = null;
    var t = new Thread(() => {
      try { NativeLibrary.Load(Dll, typeof(Core).Assembly, null); at_listen(&Heard); } catch (Exception e) { failed = e; ready.Set(); return; }
      ready.Set();
      at_main();
    }, 8 << 20) { IsBackground = true, Name = "And Then core" };
    t.Start();
    ready.Wait();
    if (failed != null) throw new CoreError("A part of And Then is missing or could not be started: " + failed.Message);
  }

  [UnmanagedCallersOnly(CallConvs = [typeof(System.Runtime.CompilerServices.CallConvCdecl)])]
  private static unsafe void Heard(long id, byte* json) {
    try {
      var o = JsonNode.Parse(MemoryMarshal.CreateReadOnlySpanFromNullTerminated(json))!.AsObject();
      if (id == 0) { Told?.Invoke((string)o["event"]!, o); return; }
      if (!waiting.TryRemove(id, out var w)) return;
      if (o.ContainsKey("cancelled")) w.TrySetCanceled();
      else if (o["error"] is { } e) w.TrySetException(new CoreError((string)e!));
      else { var v = o["ok"]; o.Remove("ok"); w.TrySetResult(v); }
    } catch (Exception e) { Log.Write("Core.Heard", e); }
  }

  static readonly JsonSerializerOptions plain = new() { PropertyNamingPolicy = JsonNamingPolicy.CamelCase, Encoder = System.Text.Encodings.Web.JavaScriptEncoder.UnsafeRelaxedJsonEscaping };
  static string Json(object? p) => p switch { null => "{}", JsonNode n => n.ToJsonString(plain), _ => JsonSerializer.Serialize(p, plain) };

  /// Answers at once. Only for what is quick.
  public static JsonNode? Now(string method, object? p = null) {
    var r = at_now(method, Json(p));
    JsonObject o;
    try { o = JsonNode.Parse(Marshal.PtrToStringUTF8(r)!)!.AsObject(); } finally { at_free(r); }
    if (o["error"] is { } e) throw new CoreError((string)e!);
    var v = o["ok"]; o.Remove("ok");
    return v;
  }
  /// Answers when it is done. Cancelling stops the work in the core too.
  public static async Task<JsonNode?> Later(string method, object? p = null, CancellationToken cancel = default) {
    var id = Interlocked.Increment(ref last);
    var w = waiting[id] = new(TaskCreationOptions.RunContinuationsAsynchronously);
    at_later(id, method, Json(p));
    using var _ = cancel.Register(() => at_stop(id));
    return await w.Task;
  }
}

/// A sentence for the writer.
class CoreError(string message) : Exception(message);

static class Log {
  static readonly Lock gate = new();
  static string? file;
  static readonly string? times = Environment.GetEnvironmentVariable("ANDTHEN_TIMES");
  /// How long something took, for whoever works on the app. Off unless ANDTHEN_TIMES names a file.
  public static void Took(string what, DateTime since) { if (times != null) try { File.AppendAllText(times, $"{DateTime.UtcNow:HH:mm:ss.fff} {what}: {(DateTime.UtcNow - since).TotalMilliseconds:0} ms\n"); } catch { } }
  /// What went wrong, for a bug report. Never the writer's words.
  public static void Write(string where, Exception e, string? more = null) {
    try {
      lock (gate) {
        file ??= Path.Combine(Environment.GetEnvironmentVariable("ANDTHEN_HOME") is { Length: > 0 } h ? h : Path.Combine(Environment.GetFolderPath(Environment.SpecialFolder.LocalApplicationData), "And Then"), "errors.log");
        Directory.CreateDirectory(Path.GetDirectoryName(file)!);
        if (File.Exists(file) && new FileInfo(file).Length > 1_000_000) File.Delete(file);
        File.AppendAllText(file, $"{DateTime.UtcNow:s}Z {where}: {e.GetType().Name} 0x{e.HResult:X8}: {e.Message}{(more == null || more == e.Message ? "" : " " + more)}\n{e.StackTrace}\n");
      }
    } catch { }
  }
}
