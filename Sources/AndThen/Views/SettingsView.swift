import ATCore
import ATStore
import ATStudio
import SwiftUI

struct WritingSettings: View {
  @Environment(AppModel.self) private var model
  var body: some View {
    @Bindable var p = model.prefs
    Form {
      LabeledContent("Page") { HStack { Text(p.paper.label); Button("Choose…") { model.window?.makeKeyAndOrderFront(nil); model.showing = .pages } } }
      Picker("Font", selection: $p.face) { Text("The Page's Own").tag(""); Divider(); ForEach(["AndThen-Regular", "Charter-Roman", "Georgia", "TimesNewRomanPSMT", "HelveticaNeue", "Menlo-Regular"], id: \.self) { f in Text(NSFont(name: f, size: 12)?.familyName ?? f).tag(f) } }
      LabeledContent("Text Size") { HStack { Slider(value: $p.textScale, in: 0.8...1.6, step: 0.1) { Text("Text Size") }.labelsHidden().frame(width: 180); Text(p.textScale, format: .percent.precision(.fractionLength(0))).monospacedDigit().foregroundStyle(.secondary) } }
      Toggle("Draw While I Write", isOn: $p.autoDraw)
      Text("After a pause, draws the passage you are writing while the strip is showing.").font(.callout).foregroundStyle(.secondary)
      Toggle("Keep Track of the Story", isOn: $p.readAlong).onChange(of: p.readAlong) { _, v in model.story?.readsAlong = v }
      Text("After a pause, your assistant reads what is new. People, places and open questions gather in Story.").font(.callout).foregroundStyle(.secondary)
      Picker("Voice Notes In", selection: $p.voiceLanguage) { ForEach(Hearing.languages, id: \.code) { Text($0.name).tag($0.code) } }
      Toggle("Tag Voice Notes", isOn: $p.tagVoices)
      Text("Recordings are written down on this Mac. Your assistant gets the words, to sort them, and never the sound.").font(.callout).foregroundStyle(.secondary)
      if p.paper == .typewriter { Toggle("Key and Bell Sounds", isOn: $p.sounds) }
      Toggle("Look for New Versions", isOn: $p.updates)
      Text("Once a day, asks GitHub whether there is a newer And Then. You have \(AppModel.version). Nothing is installed until you say so.").font(.callout).foregroundStyle(.secondary)
    }.formStyle(.grouped).onChange(of: p.face) { model.redress() }.onChange(of: p.textScale) { model.redress() }.frame(width: 520, height: 620)
  }
}
struct ModelSettingsView: View {
  @Environment(AppModel.self) private var model
  @State private var status: (ready: Bool, message: String)?
  @State private var here: [LocalModels.Model] = []
  var body: some View {
    @Bindable var p = model.prefs
    Form {
      Picker("Assistant", selection: $p.model.provider) { Text("Claude").tag(ModelSettings.Provider.claude); Text("Codex").tag(ModelSettings.Provider.codex); Text("On This Mac").tag(ModelSettings.Provider.local); Text("Custom Command").tag(ModelSettings.Provider.custom) }
        .onChange(of: p.model.provider) { _, v in p.model.model = v == .claude ? "opus" : "" }
      if p.model.provider == .custom {
        TextField("Command", text: $p.model.customCommand, prompt: Text("my-model --json")).font(.body.monospaced())
        Text("It gets the request on standard input and answers with JSON on standard output.").font(.callout).foregroundStyle(.secondary)
      } else if p.model.provider == .local {
        Picker("Model", selection: $p.model.model) {
          if !here.contains(where: { $0.name == p.model.model }) { Text(p.model.model.isEmpty ? "None" : p.model.model).tag(p.model.model) }
          ForEach(here, id: \.name) { m in Text("\(m.name)  (\(m.size.formatted(.byteCount(style: .file))))").tag(m.name) }
        }
        if here.first(where: { $0.name == p.model.model })?.thinks == true { Toggle("Think First", isOn: Binding { p.model.think ?? false } set: { p.model.think = $0 }) }
        Picker("Drawings", selection: $p.model.artist) { Text("None").tag(ModelSettings.Provider?.none); Text("The Same Model").tag(ModelSettings.Provider?.some(.local)); Divider(); Text("Claude").tag(ModelSettings.Provider?.some(.claude)); Text("Codex").tag(ModelSettings.Provider?.some(.codex)) }
        Text("Experimental. Runs with [Ollama](https://ollama.com). Thinking first is slower and often better. Small models draw poorly, and none of them can look facts up.").font(.callout).foregroundStyle(.secondary)
      } else { TextField("Model", text: $p.model.model, prompt: Text("Its own default")) }
      LabeledContent("Status") { HStack { if let s = status { Image(systemName: s.ready ? "checkmark.circle.fill" : "exclamationmark.triangle.fill").foregroundStyle(s.ready ? .green : .orange); Text(s.message).fixedSize(horizontal: false, vertical: true) } else { ProgressView().controlSize(.small) } } }
      Text(p.model.provider == .local ? "It never types into your draft." : "And Then uses the assistant you are already signed in to on this Mac. It never types into your draft.").font(.callout).foregroundStyle(.secondary)
    }.formStyle(.grouped).frame(width: 520, height: p.model.provider == .local ? 400 : 300)
      .task(id: p.model) { status = nil; try? await Task.sleep(nanoseconds: 400_000_000); guard !Task.isCancelled else { return }; if p.model.provider == .local { here = (try? await LocalModels().list()) ?? [] }; let s = await model.studio.status(); if !Task.isCancelled { status = s } }
  }
}
struct SyncSettings: View {
  @Environment(AppModel.self) private var model
  @State private var signedIn = false
  @State private var secret = ""
  @State private var account: String?
  @State private var place: (page: URL, inside: String?)?
  @State private var job: Task<Void, Never>?
  @State private var error: String?
  var body: some View {
    @Bindable var p = model.prefs
    Form {
      Picker("Sync With", selection: $p.sync) { Text("Nothing").tag(SyncChoice.off); Text("A Folder").tag(SyncChoice.folder); Text("Google Drive").tag(SyncChoice.drive) }.onChange(of: p.sync) { p.lastSync = nil; model.syncError = nil }
      if p.sync == .folder {
        LabeledContent("Folder") { HStack { Text(p.syncFolder.isEmpty ? "None" : (p.syncFolder as NSString).abbreviatingWithTildeInPath).lineLimit(1).truncationMode(.middle)
          Menu("Choose") { ForEach(FolderRemote.suggestions(), id: \.url) { s in Button(s.label) { p.syncFolder = s.url.path; model.sync(asked: false) } }; Divider(); Button("Other…") { choose() } }.fixedSize() } }
      }
      if p.sync == .drive {
        if signedIn {
          LabeledContent("Account") { HStack { Text(account ?? "Connected").lineLimit(1).truncationMode(.middle); Button("Disconnect") { job?.cancel(); model.signOutOfDrive(); signedIn = false; account = nil; place = nil } } }
          LabeledContent("Folder") { HStack {
            Text(place?.inside.map { "\($0) › And Then" } ?? "And Then").lineLimit(1).truncationMode(.middle)
            if let u = place?.page { Button("Show") { NSWorkspace.shared.open(u) } }
            if job == nil { Button("Choose…") { choosePlace() }.disabled(account == nil || place == nil || model.syncing) } else { waiting }
          } }
        } else if !p.ownKey {
          LabeledContent("Google Drive") { if job == nil { Button("Connect Google Drive…") { signIn() } } else { waiting } }
          Text("Opens Google in your browser to sign in. And Then makes a folder of its own there, and can open only its own files and a folder you choose.").font(.callout).foregroundStyle(.secondary)
        } else {
          TextField("Client ID", text: $p.driveClient); SecureField("Client Secret", text: $secret)
          Text("Google asks each person to connect with their own free key. In [Google Cloud Console](https://console.cloud.google.com/apis/credentials), create an OAuth client of the type Desktop app, then paste its two values here.").font(.callout).foregroundStyle(.secondary)
          HStack { Spacer(); if job != nil { waiting }; Button("Sign In…") { signIn() }.disabled(p.driveClient.isEmpty || secret.isEmpty || job != nil) }
        }
      }
      let ready = p.sync == .folder ? !p.syncFolder.isEmpty : p.sync == .drive && signedIn
      if ready {
        LabeledContent("Last Synced") { HStack { if model.syncing { ProgressView().controlSize(.small) }; Text(p.lastSync.map { $0.formatted(date: .abbreviated, time: .shortened) } ?? "Not yet"); Button("Sync Now") { model.sync(asked: false) }.disabled(model.syncing).accessibilityIdentifier("sync.now") } }
      }
      if let e = error ?? (ready ? model.syncError : nil) { Text(e).foregroundStyle(.red).fixedSize(horizontal: false, vertical: true) }
      Text("Your writing is always on this Mac as plain text files. If two Macs change the same thing, both versions are kept.").font(.callout).foregroundStyle(.secondary)
    }.formStyle(.grouped).frame(width: 520, height: 380).task(id: p.sync) { guard p.sync == .drive, !p.ownKey || !p.driveClient.isEmpty else { return }; if p.ownKey { secret = p.driveSecret() }; signedIn = model.driveAuth().isSignedIn; if signedIn { await look() } }
  }
  private func choose() { let o = NSOpenPanel(); o.canChooseDirectories = true; o.canChooseFiles = false; o.canCreateDirectories = true; o.prompt = "Sync Here"; if o.runModal() == .OK, let u = o.url { model.prefs.syncFolder = u.path; model.sync(asked: false) } }
  private var waiting: some View { HStack { ProgressView().controlSize(.small); Text("Finish in your browser").foregroundStyle(.secondary); Button("Cancel") { job?.cancel() } } }
  private func browse(_ work: @escaping @MainActor () async throws -> Void) {
    error = nil
    job = Task { do { try await work(); NSApp.activate() } catch { if !(error is CancellationError) { self.error = model.plain(error) } }; job = nil }
  }
  private func signIn() { browse { if model.prefs.ownKey { try model.prefs.setDriveSecret(secret) }; try await model.driveAuth().signIn(); signedIn = true; await look(); model.sync(asked: false) } }
  private func choosePlace() { guard let account else { return }; browse { try await DriveRemote(auth: model.driveAuth()).choosePlace(account: account); await look() } }
  /// Who is connected and where the library is. Making the folder now means it can be shown and moved at once.
  private func look() async {
    let a = model.driveAuth()
    do { account = try await a.account(); place = try await DriveRemote(auth: a).place() } catch { if !(error is CancellationError) { self.error = model.plain(error); signedIn = a.isSignedIn } }
  }
}
struct AgentSettings: View {
  static var tool: String {
    let here = Bundle.main.executableURL?.resolvingSymlinksInPath().deletingLastPathComponent().appendingPathComponent("andthen-mcp").path
    return here ?? "/Applications/And Then.app/Contents/MacOS/andthen-mcp"
  }
  var body: some View {
    let q = "\"\(AgentSettings.tool)\""
    Form {
      Text("Agents can read along, leave notes in the margin and bring their own pictures. They can never write in your draft.").fixedSize(horizontal: false, vertical: true)
      Command(name: "Claude Code", line: "claude mcp add --scope user and-then -- \(q)")
      Command(name: "Codex", line: "codex mcp add and-then -- \(q)")
      Text("Paste a line into Terminal once.").font(.callout).foregroundStyle(.secondary)
    }.formStyle(.grouped).frame(width: 520, height: 340)
  }
  private struct Command: View {
    let name: String, line: String
    @State private var copied = false
    var body: some View {
      VStack(alignment: .leading, spacing: 6) {
        HStack { Text(name); Spacer(); Button(copied ? "Copied" : "Copy") { NSPasteboard.general.clearContents(); NSPasteboard.general.setString(line, forType: .string); copied = true; Task { try? await Task.sleep(nanoseconds: 1_500_000_000); copied = false } }.accessibilityLabel("Copy the line for \(name)") }
        Text(line).font(.callout.monospaced()).textSelection(.enabled).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
      }
    }
  }
}
