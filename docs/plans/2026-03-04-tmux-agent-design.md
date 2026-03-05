# tmux-agent Skill — Design Document

**Date:** 2026-03-04

## Overview

A Claude Code skill that integrates tmux as a UI manager. All tmux and UI operations are delegated to a persistent background Claude agent (the "tmux agent") to avoid consuming main agent context. The tmux agent maintains a live mental model of the UI and can manage complex layouts: floating panes, interactive menus, file viewers, etc.

## Architecture

```
~/.claude/skills/
├── tmux_agent/                    # Core skill: how to use the tmux agent
│   ├── SKILL.md                   # Agent persona + IPC protocol instructions
│   ├── references/
│   │   └── tmux-cheatsheet.md     # Tmux docs loaded into agent context
│   └── scripts/
│       ├── init-agent.sh          # Create hidden pane, start claude session
│       ├── send-command.sh        # IPC: send → poll sentinel → return JSON
│       └── toggle-agent-pane.sh   # Show/hide the agent pane
│
├── reload-in-tmux/                # /reload-in-tmux command skill
│   └── SKILL.md
│
└── view-file/                     # /view command skill + auto-trigger
    └── SKILL.md
```

## IPC Protocol

```
Main Claude agent
      │  tmux send-keys "COMMAND_JSON\n"
      ▼
[hidden tmux pane: tmux-agent — persistent Claude session]
      │  executes tmux commands, manages layout
      │  outputs: <<<TMUX_DONE>>>{"status":"ok",...}<<<END>>>
      ▼
Main agent reads via: tmux capture-pane -p
```

- Commands are JSON objects: `{"action": "view", "file": "README.md", "type": "markdown"}`
- Responses are JSON wrapped in sentinel markers for reliable extraction
- Agent pane ID is stored in `/tmp/tmux-agent-pane`

## Component Details

### `tmux_agent/SKILL.md`
Instructs the main Claude agent to:
1. Check if agent pane exists (by title `tmux-agent`)
2. Call `init-agent.sh` to bootstrap if missing
3. Call `send-command.sh` with a JSON command and parse the response
4. Call `toggle-agent-pane.sh` when user asks to see/hide the agent

### `init-agent.sh`
- Creates a hidden window: `tmux new-window -d -n tmux-agent`
- Starts `claude` in it with tmux-cheatsheet loaded as initial context
- Stores pane ID in `/tmp/tmux-agent-pane`

### `send-command.sh`
- Sends keys to agent pane: `tmux send-keys -t <pane-id> "$JSON\n"`
- Polls `tmux capture-pane` every 200ms
- Waits for `<<<TMUX_DONE>>>` sentinel
- Extracts and returns the JSON block

### `toggle-agent-pane.sh`
- Shows: splits current window and moves the hidden pane into view
- Hides: detaches the pane back to a hidden window

### `reload-in-tmux/SKILL.md`
Triggered by `/reload-in-tmux`:
1. Check if already in tmux → warn and exit if so
2. Create tmux session named after current folder: `tmux new-session -s <folder-name>`
3. Start `claude --resume <current-session-id>` inside it
4. Exit the current shell

### `view-file/SKILL.md`
Triggered by:
- **Manual:** `/view path/to/file`
- **Auto:** when Claude reads a file (especially `.md` files)

Sends `{"action": "view", "file": "...", "type": "markdown|text|..."}` to the tmux agent.

Viewer selection:
- `.md` → `glow`
- default → `less`

The tmux agent splits a pane and opens the appropriate viewer.

## Future Directions
- Floating pane menus for interactive choices
- More viewer types (images, JSON, CSV)
- Named pane management (multiple viewers open simultaneously)
- tmux agent visibility toggle as a keybinding
