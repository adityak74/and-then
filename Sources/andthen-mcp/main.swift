import Foundation
import ATCore
import ATBridge
#if os(Windows)
import CWin
cw_binary_stdio()
#else
signal(SIGPIPE, SIG_IGN)
#endif
let client = BridgeClient()
let named = ProcessInfo.processInfo.environment["ANDTHEN_AGENT"] ?? ""
let args = Array(CommandLine.arguments.dropFirst())

func quit(_ why: String, code: Int32 = 1) -> Never { FileHandle.standardError.write(Data((why + "\n").utf8)); exit(code) }
func put(_ p: UnsafeRawPointer, _ n: Int) -> Int {
  #if os(Windows)
  Int(cw_write(1, p, Int32(n)))
  #else
  write(1, p, n)
  #endif
}
func show(_ object: [String: Any]) {
  guard var d = try? JSONSerialization.data(withJSONObject: object, options: [.sortedKeys, .withoutEscapingSlashes]) else { quit("The answer could not be shown.") }
  d.append(10)
  let ok = d.withUnsafeBytes { p in   // a closed pipe ends us quietly
    var n = 0
    while n < p.count { let w = put(p.baseAddress! + n, p.count - n); if w <= 0 { return false }; n += w }
    return true
  }
  if !ok { exit(0) }
}
func help() -> String {
  """
  andthen-mcp                         MCP server on stdin and stdout (for Claude Code, Codex and others)
  andthen-mcp call <tool> ['{...}']   one call; prints the result as JSON. Use - to read the parameters from stdin
  andthen-mcp events [name ...]       prints each event as a line of JSON until you stop it
  andthen-mcp help [tool]             this text, or one tool in full

  ANDTHEN_AGENT sets the name the writer sees. ANDTHEN_HOME sets the library folder. ANDTHEN_APP sets which app to open.
  \(AgentTools.rule)

  Tools:
  \(AgentTools.all.map { "  " + $0.name.padding(toLength: 17, withPad: " ", startingAt: 0) + $0.title }.joined(separator: "\n"))
  Events:
    \(AgentEvent.Name.allCases.map(\.rawValue).joined(separator: " "))
  """
}

do {
  switch args.first {
  case nil: await MCPServer(client: client, agentFallback: named).run()
  case "call":
    guard args.count == 2 || args.count == 3 else { quit("Usage: andthen-mcp call <tool> ['{...}']", code: 2) }
    guard let tool = AgentTools.named(args[1]) else { quit("There is no tool called \(args[1]). See andthen-mcp help.", code: 2) }
    let raw = args.count == 2 ? Data("{}".utf8) : args[2] == "-" ? FileHandle.standardInput.readDataToEndOfFile() : Data(args[2].utf8)
    guard let given = (try? JSONSerialization.jsonObject(with: raw)) as? [String: Any] else { quit("The parameters must be one JSON object, like '{\"beat\":0}'.", code: 2) }
    show(try await client.callOpeningApp(tool.name, tool.check(given), agent: named.isEmpty ? "Shell" : named))
  case "events":
    var p: [String: Any] = ["names": Array(args.dropFirst()), "timeout_seconds": 120]
    while true {
      let r = try await client.call("wait_for_event", p, agent: named.isEmpty ? "Shell" : named)
      p["cursor"] = r["cursor"]
      if r["event"] != nil { show(r) }
    }
  case "help", "--help", "-h":
    guard args.count > 1 else { print(help()); break }
    guard let tool = AgentTools.named(args[1]) else { quit("There is no tool called \(args[1]). See andthen-mcp help.", code: 2) }
    print("\(tool.name): \(tool.about)\n\(tool.parameterHelp)")
  default: quit("Unknown command \(args[0]). See andthen-mcp help.", code: 2)
  }
} catch { quit(error.localizedDescription) }
exit(0)
