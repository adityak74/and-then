using System.Runtime.InteropServices;
using Windows.Media.MediaProperties;
using Windows.Media.Transcoding;
using Windows.Storage;

namespace AndThen;

/// Listens to the microphone through Windows' own wave functions, which bring any microphone to the one form asked for.
/// While it records, sound goes into a .wav file, which can still be read if the app is closed in the middle.
sealed partial class Recorder {
  const int Rate = 48000, Piece = Rate / 10 * 2, Pieces = 8, Head = 44; public const double Longest = 600;
  [StructLayout(LayoutKind.Sequential, Pack = 1)] struct Form { public ushort Tag, Channels; public uint Rate, Bytes; public ushort Block, Bits, Extra; }
  [StructLayout(LayoutKind.Sequential)] unsafe struct Buffer { public byte* Data; public uint Length, Recorded; public nint User; public uint Flags, Loops; public nint Next, Reserved; }
  [LibraryImport("winmm")] private static partial uint waveInGetNumDevs();
  [LibraryImport("winmm")] private static partial uint waveInOpen(out nint h, uint device, in Form f, nint call, nint user, uint flags);
  [LibraryImport("winmm")] private static unsafe partial uint waveInPrepareHeader(nint h, Buffer* b, uint size);
  [LibraryImport("winmm")] private static unsafe partial uint waveInUnprepareHeader(nint h, Buffer* b, uint size);
  [LibraryImport("winmm")] private static unsafe partial uint waveInAddBuffer(nint h, Buffer* b, uint size);
  [LibraryImport("winmm")] private static partial uint waveInStart(nint h);
  [LibraryImport("winmm")] private static partial uint waveInReset(nint h);
  [LibraryImport("winmm")] private static partial uint waveInClose(nint h);

  /// On a build machine there is no microphone: a sound file is heard in its place.
  static readonly string? pretend = Environment.GetEnvironmentVariable("ANDTHEN_FAKE_MICROPHONE");
  public static bool HasMicrophone => pretend != null || waveInGetNumDevs() > 0;
  ManualResetEvent? done; volatile bool stopping; volatile float level; volatile bool heard;
  /// How loud it is right now, 0 to 1.
  public double Level => level;
  /// False when all that came was perfect silence, which is what Windows gives an app that may not use the microphone.
  public bool Heard => heard;
  /// Called from another thread when a recording ends by itself: the time is up, or the microphone went away.
  public Action? OnEnd;

  public void Start(string file) {
    Stop(); stopping = gone = false; heard = false; level = 0;
    var to = new FileStream(file, FileMode.Create, FileAccess.Write, FileShare.Read); to.Write(Header(0));
    if (pretend != null) { Begin(() => Play(to)); return; }
    var form = new Form { Tag = 1, Channels = 1, Rate = Rate, Bytes = Rate * 2, Block = 2, Bits = 16 }; var bell = new AutoResetEvent(false);
    if (waveInOpen(out var h, uint.MaxValue, form, bell.SafeWaitHandle.DangerousGetHandle(), 0, 0x50000) != 0) { to.Dispose(); bell.Dispose(); File.Delete(file); throw new CoreError("The microphone could not be started. Check that no other app has taken it over, and that Windows lets desktop apps use it."); }
    Begin(() => Listen(h, bell, to));
  }
  /// Waited for with an event and not by joining the thread: that would let window messages in, see Careful in Program.cs.
  void Begin(Action f) { var d = done = new(false); new Thread(() => { try { f(); } catch (Exception e) { Log.Write("Recorder", e); } finally { d.Set(); } if (gone && !stopping) OnEnd?.Invoke(); }) { IsBackground = true, Priority = ThreadPriority.AboveNormal, Name = "And Then microphone" }.Start(); }
  volatile bool gone;
  /// Returns when the last sound is in the file.
  public void Stop() { stopping = true; if (done is { } d) { d.WaitOne(5000); done = null; } level = 0; }

  unsafe void Listen(nint h, AutoResetEvent bell, FileStream to) {
    var size = (uint)sizeof(Buffer); var all = (Buffer*)NativeMemory.AllocZeroed(Pieces, size); var room = (byte*)NativeMemory.AllocZeroed(Pieces, Piece); var ended = false;
    try {
      for (var i = 0; i < Pieces; i++) { all[i].Data = room + i * Piece; all[i].Length = Piece; waveInPrepareHeader(h, all + i, size); waveInAddBuffer(h, all + i, size); }
      ended = waveInStart(h) != 0; var next = 0; var quiet = 0;
      while (!ended && !stopping) {
        if (bell.WaitOne(250)) quiet = 0; else if (++quiet >= 12) { ended = true; break; }      // nothing for three seconds: it was unplugged
        while ((all[next].Flags & 1) != 0) {
          Take(to, new(all[next].Data, (int)all[next].Recorded)); all[next].Flags &= ~1u; all[next].Recorded = 0;
          if (waveInAddBuffer(h, all + next, size) != 0) { ended = true; break; } next = (next + 1) % Pieces;
        }
        if (to.Length >= Head + Longest * Rate * 2) ended = true;
      }
      waveInReset(h);       // hands back what it had begun to fill
      for (var i = 0; i < Pieces; i++) { var b = all + (next + i) % Pieces; if ((b->Flags & 1) != 0 && b->Recorded > 0) Take(to, new(b->Data, (int)b->Recorded)); }
    } catch (Exception e) { Log.Write("Listen", e); ended = true; }
    finally { waveInReset(h); for (var i = 0; i < Pieces; i++) waveInUnprepareHeader(h, all + i, size); waveInClose(h); NativeMemory.Free(all); NativeMemory.Free(room); bell.Dispose(); Finish(to); }
    gone = ended;
  }
  void Play(FileStream to) {
    var all = File.ReadAllBytes(pretend!).AsSpan(Head).ToArray(); var t = System.Diagnostics.Stopwatch.StartNew();
    for (var at = 0; !stopping; at += Piece) { Take(to, at + Piece <= all.Length ? all.AsSpan(at, Piece) : new byte[Piece]); while (!stopping && t.ElapsedMilliseconds < (at / Piece + 1) * 100) Thread.Sleep(10); }
    Finish(to);
  }
  void Take(FileStream to, ReadOnlySpan<byte> s) {
    to.Write(s); to.Flush(); double sum = 0; var n = MemoryMarshal.Cast<byte, short>(s); foreach (var x in n) { sum += (double)x * x; if (x != 0) heard = true; }
    level = n.Length == 0 ? 0 : (float)Math.Clamp((10 * Math.Log10(sum / n.Length / (32768.0 * 32768) + 1e-12) + 50) / 42, 0, 1);
  }
  static void Finish(FileStream to) { try { var n = (int)(to.Length - Head); to.Position = 0; to.Write(Header(n)); } catch (Exception e) { Log.Write("Finish", e); } finally { to.Dispose(); } }

  // MARK: Files

  static byte[] Header(int n) {
    var m = new MemoryStream(); var w = new BinaryWriter(m); w.Write("RIFF"u8); w.Write(36 + n); w.Write("WAVEfmt "u8); w.Write(16); w.Write((short)1); w.Write((short)1); w.Write(Rate); w.Write(Rate * 2); w.Write((short)2); w.Write((short)16); w.Write("data"u8); w.Write(n); return m.ToArray();
  }
  /// How long a tape of ours is. Its length counts, not its head: one that was cut short never got its head written.
  public static double Seconds(string tape) => File.Exists(tape) ? Math.Max(0, new FileInfo(tape).Length - Head) / 2.0 / Rate : 0;
  /// Gives a tape that was cut short the head it lacks.
  public static void Mend(string tape) { using var f = new FileStream(tape, FileMode.Open, FileAccess.Write); var n = (int)(f.Length - Head) & ~1; f.Write(Header(n)); f.SetLength(Head + n); }

  static async Task Turn(string from, string to, MediaEncodingProfile form) {
    var folder = await StorageFolder.GetFolderFromPathAsync(Path.GetDirectoryName(to)!); var o = await folder.CreateFileAsync(Path.GetFileName(to), CreationCollisionOption.ReplaceExisting);
    var p = await new MediaTranscoder().PrepareFileTranscodeAsync(await StorageFile.GetFileFromPathAsync(from), o, form);
    if (!p.CanTranscode) throw new CoreError($"Windows could not read or write this sound ({p.FailureReason})."); await p.TranscodeAsync();
  }
  /// Writes the small copy to play. It appears under its own name only once it is whole, so sync never sees half a file.
  public static async Task Pack(string tape, string to, string room) {
    var part = Path.Combine(room, Guid.NewGuid() + ".m4a"); var form = MediaEncodingProfile.CreateM4a(AudioEncodingQuality.Low); form.Audio = AudioEncodingProperties.CreateAac(Rate, 1, 96000);
    try { await Turn(tape, part, form); if (new FileInfo(part).Length == 0) throw new CoreError("Windows wrote an empty sound file."); File.Move(part, to, true); } finally { File.Delete(part); }
  }
  /// Writes the whole recording as 16 kHz mono floats, which is what the engine reads, and returns that file.
  public static async Task<string> Samples(string from, string room) {
    string? own = null;
    try {
      if (!from.EndsWith(".wav")) { own = Path.Combine(room, Guid.NewGuid() + ".wav"); var form = MediaEncodingProfile.CreateWav(AudioEncodingQuality.High); form.Audio = AudioEncodingProperties.CreatePcm(Rate, 1, 16); await Turn(from, own, form); }
      var to = Path.Combine(room, Guid.NewGuid() + ".f32"); await File.WriteAllBytesAsync(to, Third(Sound(await File.ReadAllBytesAsync(own ?? from)))); return to;
    } finally { if (own != null) File.Delete(own); }
  }
  /// The sound in a .wav file, wherever in it that is.
  static byte[] Sound(byte[] f) {
    for (var at = 12; at + 8 <= f.Length;) { var n = BitConverter.ToUInt32(f, at + 4); if (f.AsSpan(at, 4).SequenceEqual("data"u8)) return f.AsSpan(at + 8, n == 0 ? f.Length - at - 8 : (int)Math.Min(n, f.Length - at - 8)).ToArray(); at = (int)Math.Min(f.Length, at + 8L + n + (n & 1)); }
    throw new CoreError("The recording could not be read.");
  }
  /// 48 kHz to 16 kHz. What the lower rate cannot hold is taken out first, or it would come back as a whistle.
  static byte[] Third(byte[] sound) {
    const int half = 36; var h = new float[2 * half + 1]; double all = 0;
    for (var i = -half; i <= half; i++) { var x = i / 3.0 * 0.92; var v = (i == 0 ? 1 : Math.Sin(Math.PI * x) / (Math.PI * x)) * (0.54 + 0.46 * Math.Cos(Math.PI * i / half)); h[i + half] = (float)v; all += v; }
    for (var i = 0; i < h.Length; i++) h[i] /= (float)(all * 32768);
    var s = MemoryMarshal.Cast<byte, short>(sound.AsSpan(0, sound.Length & ~1)); var o = new byte[s.Length / 3 * 4]; var r = MemoryMarshal.Cast<byte, float>(o.AsSpan());
    for (var n = 0; n < r.Length; n++) { float v = 0; var c = n * 3; for (int i = Math.Max(-half, -c), end = Math.Min(half, s.Length - 1 - c); i <= end; i++) v += s[c + i] * h[i + half]; r[n] = v; }
    return o;
  }
}
