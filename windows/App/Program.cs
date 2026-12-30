using System.Security.Cryptography;
using System.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.XamlTypeInfo;

namespace AndThen;

static partial class Program {
  [System.Runtime.InteropServices.LibraryImport("user32", StringMarshalling = System.Runtime.InteropServices.StringMarshalling.Utf16)] private static partial int MessageBoxW(nint w, string text, string title, uint kind);
  public static EventWaitHandle? Knock;
  [STAThread] static void Main(string[] args) {
    AppDomain.CurrentDomain.UnhandledException += (_, e) => { if (e.ExceptionObject is Exception x) Log.Write("Unhandled", x); };
    // One And Then for each library: starting it again brings the first one forward.
    var name = "AndThen-" + Convert.ToHexString(SHA256.HashData(Encoding.UTF8.GetBytes((Environment.GetEnvironmentVariable("ANDTHEN_HOME") ?? "").ToLowerInvariant())))[..16];
    using var only = new Mutex(true, "Local\\" + name, out var first); Knock = new(false, EventResetMode.AutoReset, "Local\\" + name + "-show");
    if (!first) { if (!args.Contains("--background")) Knock.Set(); return; }
    try {
      Core.Start();
      WinRT.ComWrappersSupport.InitializeComWrappers();
      Application.Start(__ => {
        SynchronizationContext.SetSynchronizationContext(new Careful(Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread()));
        _ = new App(args.Contains("--background"));
      });
    } catch (Exception e) { Log.Write("Main", e); MessageBoxW(0, "And Then could not start. " + Say.Plain(e), "And Then", 0x10); Environment.Exit(1); }
  }
}

/// Work that goes on after waiting comes back to the window's thread through here, with the same care as Ui.Later.
/// It also waits for locks without letting window messages in: .NET would otherwise do so on this thread, and WinUI ends the app when that happens in the middle of its own work.
partial class Careful : SynchronizationContext {
  readonly Microsoft.UI.Dispatching.DispatcherQueue q;
  public Careful(Microsoft.UI.Dispatching.DispatcherQueue q) { this.q = q; SetWaitNotificationRequired(); }
  [System.Runtime.InteropServices.LibraryImport("kernel32")] private static partial int WaitForMultipleObjectsEx(int n, [System.Runtime.InteropServices.In] nint[] h, [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)] bool all, int ms, [System.Runtime.InteropServices.MarshalAs(System.Runtime.InteropServices.UnmanagedType.Bool)] bool alertable);
  public override int Wait(nint[] h, bool all, int ms) => WaitForMultipleObjectsEx(h.Length, h, all, ms, false);
  public override void Post(SendOrPostCallback d, object? state) => q.Later("Waiting", () => { var was = Current; SetSynchronizationContext(this); try { d(state); } finally { SetSynchronizationContext(was); } });
  public override void Send(SendOrPostCallback d, object? state) => throw new NotSupportedException();
  public override SynchronizationContext CreateCopy() => this;
}

partial class App(bool background) : Application, IXamlMetadataProvider {
  readonly XamlControlsXamlMetaDataProvider p = new();
  public IXamlType GetXamlType(Type t) => p.GetXamlType(t);
  public IXamlType GetXamlType(string n) => p.GetXamlType(n);
  public XmlnsDefinition[] GetXmlnsDefinitions() => p.GetXmlnsDefinitions();
  MainWindow? window;
  protected override void OnLaunched(LaunchActivatedEventArgs a) {
    UnhandledException += (_, e) => { Log.Write("App", e.Exception, e.Message); e.Handled = window != null; };      // a slip in drawing must not take someone's words with it
    Resources.MergedDictionaries.Add(new XamlControlsResources());
    // Titles, questions and notes are written as they are typed; Windows would otherwise put its own spelling in.
    var plain = new Style(typeof(TextBox)) { BasedOn = (Style)Resources["DefaultTextBoxStyle"] }; plain.Setters.Add(new Setter(TextBox.IsSpellCheckEnabledProperty, false)); Resources[typeof(TextBox)] = plain;
    window = new MainWindow(background);
    var ui = window.DispatcherQueue; ThreadPool.RegisterWaitForSingleObject(Program.Knock!, (_, _) => ui.Later("Forward", () => window.Forward()), null, -1, false);
  }
}
