# Working with And Then as an agent

**The rule: the draft belongs to the writer.** No tool writes into it. Agents leave notes, propose edits, point at passages and supply art; the writer decides. Do not go around this by typing into the window or changing the library's files.

The app and the agent talk over a socket on this Mac that only your user can open. The app must be running; the server opens it in the background if it is not.

## Connect

The server is `andthen-mcp`, inside the app. These examples assume the app is in /Applications.

Claude Code:

```sh
claude mcp add --scope user and-then -- "/Applications/And Then.app/Contents/MacOS/andthen-mcp"
```

Codex:

```sh
codex mcp add and-then -- "/Applications/And Then.app/Contents/MacOS/andthen-mcp"
```

Codex stops a tool call after a set time. Drawing a panel can take a few minutes, so raise it in `~/.codex/config.toml`:

```toml
[mcp_servers.and-then]
command = "/Applications/And Then.app/Contents/MacOS/andthen-mcp"
tool_timeout_sec = 600
```

Any other MCP client (stdio):

```json
{"mcpServers": {"and-then": {"command": "/Applications/And Then.app/Contents/MacOS/andthen-mcp"}}}
```

It speaks MCP 2026-07-28 and the versions from 2024-11-05 to 2025-11-25. The writer sees the name your client gives itself.

| Variable | Use |
|---|---|
| `ANDTHEN_AGENT` | Name shown to the writer when the client gives none (and for the CLI) |
| `ANDTHEN_APP` | Path of the app to open when none is running |
| `ANDTHEN_HOME` | Another library folder, for tests |

## A good visit

1. `get_state`, then `read_draft`. Beat and chapter numbers move while the writer writes, so fetch them again before you use them.
2. Copy quotes exactly, long enough to occur once.
3. Say one useful thing. `leave_note` for a thought, `propose_edit` for exact words, `point_at` while you talk.
4. `list_voice_notes` holds what the writer said out loud: loose ideas, not requests to you. `tag_voice_note` sorts one.
5. If you can make images, use `set_panel_art` with your own picture. Draw only what is on the page.
6. To stay alongside, loop on `wait_for_event` and pass back `cursor` each time, so nothing is missed while you work. An answer with no `event` only means that nothing happened yet.

## Agents that see the screen (Skydive and others)

- `set_agent_view {"on": true}`, or the `view.agent` control, puts a label with its id on every control. Turn it off when you are done; the writer sees it too.
- The same ids are the accessibility identifiers (`AXIdentifier`) and are listed in `get_state.controls` with their shortcuts. Prefer the id to a position on the screen.
- `look_at_app` returns the window as a picture without screen recording permission.
- `editor.text` is for reading. Never type, paste or dictate into it, and leave `card.insert` and accepting proposals to the writer.

## Command line

```sh
andthen-mcp help                      # tools and events; `help draw_panel` for one tool
andthen-mcp call get_state
andthen-mcp call leave_note '{"quote": "The kettle clicked.", "text": "Who put it on?"}'
andthen-mcp call set_panel_art - < panel.json
andthen-mcp events panel.drawn        # one line of JSON for each event, until stopped
```

Results are JSON on stdout. Problems are a sentence on stderr with a non-zero exit code.

Without the CLI, write one JSON object per line to `~/Library/Application Support/And Then/agent.sock`:

```sh
echo '{"id":1,"agent":"Script","method":"get_state","params":{}}' | nc -U "$HOME/Library/Application Support/And Then/agent.sock"
```

## Hooks

An executable file named after an event, in `~/Library/Application Support/And Then/hooks/`, runs each time that event happens. It gets the event on stdin and its name in `ANDTHEN_EVENT`.

```sh
#!/bin/sh
# hooks/reel.ready
cat >> "$HOME/reels.log"      # {"event":"reel.ready","payload":{...}}
```

Events: `project.opened` `text.settled` `panel.drawn` `panel.failed` `lens.opened` `lens.result` `note.added` `note.resolved` `reel.ready` `voice.heard`.

The file must be a regular file (not a link), belong to you, be executable (`chmod +x`), start with a `#!` line if it is a script, and not be writable by others. It is stopped after 30 seconds. Its output is discarded.

## Being asked by the writer
The writer can ask you something from inside the app (Command-K, then your name). Keep one `wait_for_event` open to be offered as a choice:

1. `wait_for_event {"names": ["writer.asked"], "cursor": <last>}`
2. Read the payload: `note_id`, `to`, `text`, `quote`. Ignore it if `to` is another agent's name.
3. `read_draft` if you need more, then `reply_to_note {"note_id": ..., "text": ...}`. New wording goes in `propose_edit` as well.

None of this needs screen control.
