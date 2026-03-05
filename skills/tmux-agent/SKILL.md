---
name: tmux-agent
description: Manages tmux UI via a persistent background Claude agent. Use when any tmux UI operation is needed: opening file viewers, creating panes, floating menus, or managing layout. Also use when user asks to show/hide the tmux agent pane.
---

# tmux-agent Skill

You manage tmux UI by delegating to a persistent background Claude agent (tmux-agent). Never run tmux commands directly — always delegate.

## Step 1: Ensure Agent Is Running

Check if the agent is initialized:

```bash
cat /tmp/tmux-agent-pane 2>/dev/null && tmux list-panes -a -F "#{pane_id}" | grep -qf /tmp/tmux-agent-pane && echo "running" || echo "not running"
```

If output is not "running":

```bash
~/.claude/skills/tmux_agent/scripts/init-agent.sh
```

## Step 2: Send a Command

All commands are JSON objects sent via:

```bash
~/.claude/skills/tmux_agent/scripts/send-command.sh '<JSON>'
```

### Supported actions

**View a file:**
```json
{"action": "view", "file": "path/to/file.md", "type": "markdown"}
```
Types: `markdown` (uses glow), `text` (uses less), `auto` (agent decides)

**Split pane:**
```json
{"action": "split", "direction": "horizontal|vertical", "command": "optional shell command"}
```

**Close a pane:**
```json
{"action": "close_pane", "pane_id": "%42"}
```

**Show/hide agent pane:**
```json
{"action": "toggle_visibility", "state": "show|hide"}
```
Or run directly:
```bash
~/.claude/skills/tmux_agent/scripts/toggle-agent-pane.sh show
~/.claude/skills/tmux_agent/scripts/toggle-agent-pane.sh hide
```

## Step 3: Parse the Response

The script returns JSON. Always check `status`:
- `"ok"` — success, proceed
- `"error"` — log the `message` field and inform the user

## Auto-trigger Rules

- When reading any `.md` file, automatically send a `view` command with `type: "markdown"`
- When user says "show agent" or "show tmux agent" → run `toggle-agent-pane.sh show`
- When user says "hide agent" → run `toggle-agent-pane.sh hide`
