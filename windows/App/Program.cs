using Microsoft.UI.Text;
using Microsoft.UI.Xaml;
using Microsoft.UI.Xaml.Controls;
using Microsoft.UI.Xaml.Markup;
using Microsoft.UI.Xaml.XamlTypeInfo;

namespace AndThen;

static class Program {
  [STAThread] static void Main() {
    AppDomain.CurrentDomain.UnhandledException += (_, e) => { if (e.ExceptionObject is Exception x) Log.Write("Unhandled", x); };
    try {
      Core.Start();
      WinRT.ComWrappersSupport.InitializeComWrappers();
      Application.Start(__ => {
        SynchronizationContext.SetSynchronizationContext(new Microsoft.UI.Dispatching.DispatcherQueueSynchronizationContext(Microsoft.UI.Dispatching.DispatcherQueue.GetForCurrentThread()));
        _ = new App();
      });
    } catch (Exception e) { Log.Write("Main", e); throw; }
  }
}

partial class App : Application, IXamlMetadataProvider {
  readonly XamlControlsXamlMetaDataProvider p = new();
  public IXamlType GetXamlType(Type t) => p.GetXamlType(t);
  public IXamlType GetXamlType(string n) => p.GetXamlType(n);
  public XmlnsDefinition[] GetXmlnsDefinitions() => p.GetXmlnsDefinitions();
  Window? window;
  public App() { UnhandledException += (_, e) => Log.Write("App", e.Exception); }
  protected override void OnLaunched(LaunchActivatedEventArgs a) {
    Resources.MergedDictionaries.Add(new XamlControlsResources());
    var projects = Core.Now("projects")!.AsArray();
    var id = projects.Count > 0 ? (string)projects[0]!["id"]! : (string)Core.Now("create", new { title = "Untitled", kind = "story", text = "" })!["id"]!;
    var box = new RichEditBox { AcceptsReturn = true };
    Microsoft.UI.Xaml.Automation.AutomationProperties.SetAutomationId(box, "draft");
    box.Document.SetText(TextSetOptions.None, (string)Core.Now("text", new { id })!);
    box.TextChanged += (_, _) => { box.Document.GetText(TextGetOptions.NoHidden, out var t); Core.Now("saveText", new { id, text = t.TrimEnd('\r').Replace('\r', '\n') }); };
    window = new Window { Title = "And Then", Content = box };
    window.Activate();
    box.Loaded += (_, _) => box.Focus(FocusState.Programmatic);
  }
}
