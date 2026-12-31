import AppKit
import ATCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class AppDelegate: NSObject, NSApplicationDelegate, NSWindowDelegate, NSMenuItemValidation {
  private(set) var model: AppModel!
  private var window: NSWindow!, settings: NSWindow?
  private var waiting: [URL] = [], titleWatch: NSKeyValueObservation?

  func applicationWillFinishLaunching(_ n: Notification) {
    Fonts.registerShipped()
    model = AppModel()
    NSApp.mainMenu = Menus.build(self)
    NSWindow.allowsAutomaticWindowTabbing = false
  }
  func applicationDidFinishLaunching(_ n: Notification) {
    let host = NSHostingController(rootView: RootView().environment(model))
    host.sceneBridgingOptions = [.toolbars]
    let w = NSWindow(contentRect: NSRect(x: 0, y: 0, width: 1200, height: 800), styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView], backing: .buffered, defer: false)
    w.identifier = NSUserInterfaceItemIdentifier("main"); w.contentViewController = host
    w.titlebarAppearsTransparent = true; w.titleVisibility = .hidden; w.toolbarStyle = .unified; w.title = "And Then"
    w.isReleasedWhenClosed = false; w.isRestorable = false; w.delegate = self; w.minSize = NSSize(width: 720, height: 480); w.collectionBehavior = [.fullScreenPrimary]
    w.setContentSize(NSSize(width: 1200, height: 800)); w.center()
    if let f = model.prefs.store.string(forKey: "window") { let r = NSRectFromString(f); if NSScreen.screens.contains(where: { $0.visibleFrame.intersects(r.insetBy(dx: 80, dy: 80)) }) { w.setFrame(r, display: false) } }
    window = w; model.window = w
    // SwiftUI's toolbar brings the title back; the piece's own title field stands there instead.
    titleWatch = w.observe(\.titleVisibility) { w, _ in if w.titleVisibility != .hidden { DispatchQueue.main.async { w.titleVisibility = .hidden } } }; w.titleVisibility = .hidden
    model.redress(); model.start()
    // Opened by an agent in the background, the window waits behind whatever the writer is doing.
    w.orderFront(nil); if NSApp.isActive { w.makeKeyAndOrderFront(nil) }
    if model.prefs.store.bool(forKey: "fullscreen") { w.toggleFullScreen(nil) }
    if !waiting.isEmpty { let u = waiting; waiting = []; application(NSApp, open: u) }
  }
  func applicationShouldHandleReopen(_ s: NSApplication, hasVisibleWindows v: Bool) -> Bool { window.makeKeyAndOrderFront(nil); return false }
  func applicationShouldTerminateAfterLastWindowClosed(_ s: NSApplication) -> Bool { false }
  func applicationWillResignActive(_ n: Notification) { model.flush(); model.rememberPlace() }
  func applicationDidBecomeActive(_ n: Notification) { if window != nil, window.isVisible, NSApp.keyWindow == nil { window.makeKeyAndOrderFront(nil) }; model.lookIfDue(); if model.project != nil, model.prefs.lastSync.map({ Date().timeIntervalSince($0) > 60 }) ?? true { model.sync(asked: false) } }
  /// Quitting never drops words that could not be saved: they go into a piece of their own, or the person decides.
  func applicationShouldTerminate(_ s: NSApplication) -> NSApplication.TerminateReply {
    guard window != nil else { return .terminateNow }
    model.flush()
    if model.rescue() { return .terminateNow }
    model.reopening = false
    let a = NSAlert(); a.messageText = "Your last words could not be saved."; a.informativeText = "Copy them somewhere safe before you quit."
    a.addButton(withTitle: "Go Back"); a.addButton(withTitle: "Quit Anyway").hasDestructiveAction = true
    return a.runModal() == .alertFirstButtonReturn ? .terminateCancel : .terminateNow
  }
  func applicationWillTerminate(_ n: Notification) { model.prefs.store.set(NSStringFromRect(window.frame), forKey: "window"); model.stop(); model.finishUpdate() }
  /// An open sheet should not stand in the way of quitting; everything is already saved.
  func windowWillBeginSheet(_ n: Notification) { DispatchQueue.main.async { self.window.attachedSheet?.preventsApplicationTerminationWhenModal = false } }
  func windowDidResignKey(_ n: Notification) { model.flush() }
  func windowShouldClose(_ w: NSWindow) -> Bool { model.flush(); model.rememberPlace(); return true }
  func windowDidEndLiveResize(_ n: Notification) { model.prefs.store.set(NSStringFromRect(window.frame), forKey: "window") }
  func windowDidEnterFullScreen(_ n: Notification) { model.prefs.store.set(true, forKey: "fullscreen") }
  func windowDidExitFullScreen(_ n: Notification) { if NSApp.isRunning { model.prefs.store.set(false, forKey: "fullscreen") } }

  func application(_ a: NSApplication, open urls: [URL]) {
    guard window != nil else { waiting += urls; return }
    let files = urls.filter(\.isFileURL)
    if !files.isEmpty { model.importFiles(files) }
    for u in urls where u.scheme == "andthen" && (u.host() == "open" || u.path == "open") {
      guard let id = URLComponents(url: u, resolvingAgainstBaseURL: false)?.queryItems?.first(where: { $0.name == "id" })?.value else { continue }
      if (try? model.store.projects().contains { $0.id == id }) == true { model.open(id) } else { model.say("That link points to a piece that is not in this library.") }
    }
    if window.isVisible == false { window.orderFront(nil) }
  }

  // MARK: Commands

  @objc func showSettings(_ s: Any?) {
    if settings == nil {
      let t = NSTabViewController(); t.tabStyle = .toolbar
      func add<V: View>(_ name: String, _ symbol: String, _ v: V) { let c = NSHostingController(rootView: v.environment(model)); c.sizingOptions = [.preferredContentSize]; c.title = name; let i = NSTabViewItem(viewController: c); i.label = name; i.image = NSImage(systemSymbolName: symbol, accessibilityDescription: name); t.addTabViewItem(i) }
      add("Writing", "text.alignleft", WritingSettings()); add("Assistant", "person.wave.2", ModelSettingsView()); add("Sync", "arrow.triangle.2.circlepath", SyncSettings()); add("Agents", "point.3.connected.trianglepath.dotted", AgentSettings())
      let w = NSWindow(contentViewController: t); w.identifier = NSUserInterfaceItemIdentifier("settings"); w.styleMask = [.titled, .closable]; w.toolbarStyle = .preference; w.isReleasedWhenClosed = false; w.center(); settings = w
    }
    if NSApp.isActive { settings?.makeKeyAndOrderFront(nil) } else { settings?.orderFront(nil) }
  }
  @objc func about(_ s: Any?) {
    let t = NSMutableAttributedString(string: "Klee One by Fontworks and Nanum Pen Script by Sandoll are included under the SIL Open Font License 1.1. The dictionary is Open English WordNet, CC BY 4.0, which grew from Princeton WordNet. Voice notes are written down by TinyASR, Apache License 2.0, with Silero VAD, MIT.", attributes: [.font: NSFont.systemFont(ofSize: 11), .foregroundColor: NSColor.secondaryLabelColor])
    NSApp.orderFrontStandardAboutPanel(options: [.credits: t])
  }
  @objc func update(_ s: Any?) { window.makeKeyAndOrderFront(nil); model.lookForUpdate(asked: true) }
  @objc func new(_ s: NSMenuItem) { window.makeKeyAndOrderFront(nil); if model.screen == .firstRun { model.skipBeginning() }; model.begin(WorkKind(rawValue: s.representedObject as? String ?? "") ?? .story) }
  @objc func openFile(_ s: Any?) {
    let o = NSOpenPanel(); o.allowsMultipleSelection = true; o.message = "Bring in an old draft. The original file is not changed."
    o.allowedContentTypes = [.plainText, UTType(filenameExtension: "md"), UTType(filenameExtension: "fountain")].compactMap { $0 }
    o.beginSheetModal(for: window) { r in if r == .OK { self.model.importFiles(o.urls) } }
  }
  @objc func save(_ s: Any?) { model.sync(asked: true) }
  @objc func drawer(_ s: Any?) { model.goBack() }
  @objc func lookUp(_ s: Any?) { model.lookUp() }
  @objc func beginAgain(_ s: Any?) { model.showBeginningAgain() }
  @objc func title(_ s: Any?) { 
    if model.focusMode { model.setFocus(false) }
    // SwiftUI does not move the cursor into a toolbar by itself, so it is put there as a click would.
    func field(_ v: NSView) -> NSTextField? { if let f = v as? NSTextField, f.isEditable, f.placeholderString == "Title" { return f }; for s in v.subviews { if let f = field(s) { return f } }; return nil }
    if let f = window.contentView?.superview.flatMap(field) { window.makeFirstResponder(f); f.selectText(nil) }
  }
  @objc func finish(_ s: Any?) { if let p = model.project { model.finish(p.id, !p.finished) } }
  @objc func trash(_ s: Any?) { model.confirmTrash() }
  @objc func showTrash(_ s: Any?) { model.showing = .trash }
  @objc func history(_ s: Any?) { if let p = model.project { model.flush(); model.showing = .history(p) } }
  @objc func lens(_ s: NSMenuItem) { guard let l = Lens(rawValue: s.representedObject as? String ?? "") else { return }; if l == .ask { model.startAsking(.question) } else { model.look(l) } }
  @objc func recall(_ s: Any?) { model.recallCard() }
  @objc func note(_ s: Any?) { model.startAsking(.note) }
  @objc func voice(_ s: Any?) { model.toggleVoice() }
  @objc func strip(_ s: Any?) { model.toggleStrip() }
  @objc func beside(_ s: NSMenuItem) { if let i = InspectorSide(rawValue: s.representedObject as? String ?? "") { model.show(i) } }
  @objc func drawBeat(_ s: Any?) { model.drawBeat(model.caretBeat) }
  @objc func drawAll(_ s: Any?) { model.confirmDrawEverything() }
  @objc func stopDrawing(_ s: Any?) { model.stopDrawing() }
  @objc func styles(_ s: Any?) { model.tryStyles(nil) }
  @objc func reel(_ s: Any?) { if let p = model.project { model.playReel(p.id, chapter: model.caretBeat?.chapter ?? 0) } }
  @objc func focus(_ s: Any?) { model.setFocus(!model.focusMode) }
  @objc func agentView(_ s: Any?) { model.agentView.toggle(); model.stir() }
  @objc func page(_ s: NSMenuItem) { if let p = Paper(rawValue: s.representedObject as? String ?? "") { if model.screen == .firstRun { return }; model.choose(p) } }
  @objc func choosePage(_ s: Any?) { model.showing = .pages }
  @objc func bigger(_ s: Any?) { model.prefs.textScale = min(1.6, model.prefs.textScale + 0.1); model.redress() }
  @objc func smaller(_ s: Any?) { model.prefs.textScale = max(0.8, model.prefs.textScale - 0.1); model.redress() }

  @objc func find(_ i: NSMenuItem) { model.editor.finder.act(i.tag) }
  func validateMenuItem(_ i: NSMenuItem) -> Bool {
    let writing = model.screen == .writing && model.showing == nil
    switch i.action {
    case #selector(beginAgain): return model.screen != .firstRun && model.showing == nil
    case #selector(lens), #selector(lookUp), #selector(note), #selector(drawBeat), #selector(styles), #selector(reel), #selector(history), #selector(find(_:)), #selector(title(_:)), #selector(trash): return writing
    case #selector(finish): i.title = model.project?.finished == true ? "Mark as Unfinished" : "Mark as Finished"; return writing
    case #selector(showTrash): return model.screen != .firstRun && model.showing == nil
    case #selector(voice): i.title = model.speaking == nil ? "Record a Voice Note" : "Finish the Voice Note"; return writing
    case #selector(recall): return writing && model.lastCard != nil
    case #selector(drawAll): i.title = model.undrawn.isEmpty ? "Draw Everything So Far" : "Draw Everything So Far (\(model.undrawn.count))"; return writing && !model.undrawn.isEmpty
    case #selector(stopDrawing): return model.queue != nil
    case #selector(strip): i.title = model.stripShown ? "Hide Comic Strip" : "Show Comic Strip"; return writing
    case #selector(beside): i.state = model.prefs.stripOn && i.representedObject as? String == model.side.rawValue ? .on : .off; return writing && model.prefs.step == .done
    case #selector(focus): i.state = model.focusMode ? .on : .off; return writing
    case #selector(agentView): i.state = model.agentView ? .on : .off
    case #selector(page): i.state = i.representedObject as? String == model.prefs.paper.rawValue ? .on : .off; return model.screen != .firstRun
    case #selector(choosePage): return model.screen != .firstRun && model.showing == nil
    case #selector(drawer): return model.screen == .writing
    default: break
    }
    return true
  }
}

@MainActor enum Menus {
  static func build(_ d: AppDelegate) -> NSMenu {
    let bar = NSMenu()
    func menu(_ t: String, _ items: [NSMenuItem]) -> NSMenu { let m = NSMenu(title: t); items.forEach(m.addItem); let i = NSMenuItem(title: t, action: nil, keyEquivalent: ""); i.submenu = m; bar.addItem(i); return m }
    func item(_ t: String, _ a: Selector?, _ k: String = "", _ m: NSEvent.ModifierFlags = .command, id: String? = nil, obj: Any? = nil, own: Bool = true, tag: Int = 0) -> NSMenuItem {
      let i = NSMenuItem(title: t, action: a, keyEquivalent: k); i.keyEquivalentModifierMask = m; if own { i.target = d }; i.representedObject = obj; i.tag = tag
      if let id { i.identifier = NSUserInterfaceItemIdentifier(id); i.setAccessibilityIdentifier(id) }
      return i
    }
    func sys(_ t: String, _ a: Selector, _ k: String = "", _ m: NSEvent.ModifierFlags = .command, tag: Int = 0) -> NSMenuItem { item(t, a, k, m, own: false, tag: tag) }
    let line = { NSMenuItem.separator() }
    let services = NSMenuItem(title: "Services", action: nil, keyEquivalent: ""); services.submenu = NSMenu(); NSApp.servicesMenu = services.submenu
    _ = menu("And Then", [item("About And Then", #selector(AppDelegate.about)), item("Check for Updates…", #selector(AppDelegate.update), id: "update.check"), line(), item("Settings…", #selector(AppDelegate.showSettings), ","), line(), services, line(),
      sys("Hide And Then", #selector(NSApplication.hide(_:)), "h"), sys("Hide Others", #selector(NSApplication.hideOtherApplications(_:)), "h", [.command, .option]), sys("Show All", #selector(NSApplication.unhideAllApplications(_:))), line(), sys("Quit And Then", #selector(NSApplication.terminate(_:)), "q")])
    let kinds = NSMenuItem(title: "New", action: nil, keyEquivalent: ""); kinds.submenu = NSMenu()
    for k in WorkKind.allCases { kinds.submenu!.addItem(item(k.label, #selector(AppDelegate.new), k == .story ? "n" : "", obj: k.rawValue)) }
    _ = menu("File", [kinds, item("Open…", #selector(AppDelegate.openFile), "o"), item("All Writing", #selector(AppDelegate.drawer), "l", id: "drawer.open"), line(), sys("Close", #selector(NSWindow.performClose(_:)), "w"),
      item("Save and Sync", #selector(AppDelegate.save), "s", id: "sync.now"), line(), item("Rename…", #selector(AppDelegate.title(_:))), item("Mark as Finished", #selector(AppDelegate.finish)), item("History…", #selector(AppDelegate.history), "h", [.command, .option], id: "history.open"), line(), item("Move to Trash…", #selector(AppDelegate.trash)), item("Show Trash…", #selector(AppDelegate.showTrash))])
    let find = NSMenuItem(title: "Find", action: nil, keyEquivalent: ""); find.submenu = NSMenu()
    let f = #selector(AppDelegate.find(_:))      // not the text view's own: with the cursor in the find field, Find Next must still mean the page
    for (t, k, m, g) in [("Find…", "f", NSEvent.ModifierFlags.command, 1), ("Find and Replace…", "f", [.command, .option], 12), ("Find Next", "g", .command, 2), ("Find Previous", "g", [.command, .shift], 3), ("Use Selection for Find", "e", .command, 7)] { find.submenu!.addItem(sys(t, f, k, m, tag: g)) }
    let spell = NSMenuItem(title: "Spelling", action: nil, keyEquivalent: ""); spell.submenu = NSMenu()
    spell.submenu!.addItem(sys("Check Now", #selector(NSText.checkSpelling(_:)), ";")); spell.submenu!.addItem(sys("Check While Typing", #selector(NSTextView.toggleContinuousSpellChecking(_:)))); spell.submenu!.addItem(sys("Smart Quotes", #selector(NSTextView.toggleAutomaticQuoteSubstitution(_:))))
    _ = menu("Edit", [sys("Undo", Selector(("undo:")), "z"), sys("Redo", Selector(("redo:")), "z", [.command, .shift]), line(), sys("Cut", #selector(NSText.cut(_:)), "x"), sys("Copy", #selector(NSText.copy(_:)), "c"), sys("Paste", #selector(NSText.paste(_:)), "v"), sys("Delete", #selector(NSText.delete(_:))), sys("Select All", #selector(NSText.selectAll(_:)), "a"), line(), find, spell, item("Look Up Word", #selector(AppDelegate.lookUp), "d", id: "word.lookup")])
    _ = menu("Look", Lens.allCases.map { l in item(l.menuTitle, #selector(AppDelegate.lens), l.key, id: "lens.\(l.rawValue)", obj: l.rawValue) } + [line(), item("Bring Back Last Card", #selector(AppDelegate.recall), "0"), line(), item("Leave a Note…", #selector(AppDelegate.note), "m", [.command, .shift]), item("Record a Voice Note", #selector(AppDelegate.voice), "r", [.command, .shift], id: "voice.record")])
    _ = menu("Strip", [item("Hide Comic Strip", #selector(AppDelegate.strip), "\\", id: "strip.toggle"), line(), item("Draw This Beat", #selector(AppDelegate.drawBeat), "d", [.command, .shift], id: "strip.draw"), item("Draw Everything So Far", #selector(AppDelegate.drawAll)), item("Stop Drawing", #selector(AppDelegate.stopDrawing)), line(), item("Try It in Other Styles…", #selector(AppDelegate.styles)), item("Play This Chapter as a Reel", #selector(AppDelegate.reel), "r", id: "strip.reel")])
    let pages = NSMenuItem(title: "Page", action: nil, keyEquivalent: ""); pages.submenu = NSMenu()
    for p in Paper.offered { pages.submenu!.addItem(item(p.label, #selector(AppDelegate.page), obj: p.rawValue)) }
    pages.submenu!.addItem(line()); pages.submenu!.addItem(item("Choose a Page…", #selector(AppDelegate.choosePage)))
    _ = menu("View", [pages, line()] + InspectorSide.allCases.enumerated().map { i, s in item(s.menuTitle, #selector(AppDelegate.beside), "\(i + 1)", [.command, .option], id: "side.\(s.rawValue)", obj: s.rawValue) } + [line(), item("Bigger Text", #selector(AppDelegate.bigger), "+"), item("Smaller Text", #selector(AppDelegate.smaller), "-"), line(), item("Focus", #selector(AppDelegate.focus), "f", [.command, .shift], id: "view.focus"), item("Agent View", #selector(AppDelegate.agentView), "a", [.command, .shift], id: "view.agent"), line(), sys("Enter Full Screen", #selector(NSWindow.toggleFullScreen(_:)), "f", [.command, .control])])
    NSApp.windowsMenu = menu("Window", [sys("Minimize", #selector(NSWindow.performMiniaturize(_:)), "m"), sys("Zoom", #selector(NSWindow.performZoom(_:))), line(), sys("Bring All to Front", #selector(NSApplication.arrangeInFront(_:)))])
    NSApp.helpMenu = menu("Help", [item("Show the Beginning Again", #selector(AppDelegate.beginAgain))])
    return bar
  }
}
