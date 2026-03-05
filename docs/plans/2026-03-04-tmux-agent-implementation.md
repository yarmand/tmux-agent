# tmux-agent Skill Implementation Plan

> **For Claude:** REQUIRED SUB-SKILL: Use superpowers:executing-plans to implement this plan task-by-task.

**Goal:** Build a Claude Code skill that delegates tmux UI management to a persistent background Claude agent, with `/reload-in-tmux` and `/view` as the first two user-facing commands.

**Architecture:** A persistent Claude session runs in a hidden tmux pane ("tmux agent"). The main agent communicates via `tmux send-keys` and reads responses by polling `tmux capture-pane` for a sentinel marker. Three separate skill directories handle: the core agent protocol, the reload command, and the file viewer.

**Tech Stack:** bash, tmux, claude CLI (`--resume`), glow (markdown viewer), less

---

## Directory Structure (end state)

```
~/.claude/skills/
├── tmux_agent/
│   ├── SKILL.md
│   ├── references/
│   │   └── tmux-cheatsheet.md
│   └── scripts/
│       ├── init-agent.sh
│       ├── send-command.sh
│       └── toggle-agent-pane.sh
├── reload-in-tmux/
│   └── SKILL.md
└── view-file/
    └── SKILL.md
```

---

### Task 1: Create directory scaffold

**Files:**
- Create: `~/.claude/skills/tmux_agent/references/` (dir)
- Create: `~/.claude/skills/tmux_agent/scripts/` (dir)
- Create: `~/.claude/skills/reload-in-tmux/` (dir)
- Create: `~/.claude/skills/view-file/` (dir)

**Step 1: Create all directories**

```bash
mkdir -p ~/.claude/skills/tmux_agent/{references,scripts}
mkdir -p ~/.claude/skills/reload-in-tmux
mkdir -p ~/.claude/skills/view-file
```

**Step 2: Verify**

```bash
ls ~/.claude/skills/
```
Expected output includes: `tmux_agent  reload-in-tmux  view-file`

**Step 3: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add -A && git commit -m "chore: scaffold directory structure"
```

---

### Task 2: Write tmux reference doc

**Files:**
- Create: `~/.claude/skills/tmux_agent/references/tmux-cheatsheet.md`

This doc is loaded into the tmux agent's context so it knows the tmux API without hallucinating.

**Step 1: Create the cheatsheet**

```markdown
# tmux Cheatsheet for tmux-agent

## Session & Window Management

```bash
# List sessions
tmux ls

# Create named session (detached)
tmux new-session -d -s <name>

# Attach to session
tmux attach -t <name>

# Kill session
tmux kill-session -t <name>
```

## Pane Management

```bash
# Split horizontally (side by side)
tmux split-window -h -t <target>

# Split vertically (top/bottom)
tmux split-window -v -t <target>

# List panes with IDs
tmux list-panes -a -F "#{pane_id} #{pane_title} #{window_name}"

# Kill a pane
tmux kill-pane -t <pane_id>

# Move pane to another window
tmux move-pane -s <src_pane> -t <dst_window>

# Resize pane
tmux resize-pane -t <pane_id> -x 80   # set width
tmux resize-pane -t <pane_id> -y 20   # set height
```

## Sending Keys & Capturing Output

```bash
# Send command to pane (the \n is Enter)
tmux send-keys -t <pane_id> "command here" Enter

# Capture pane content
tmux capture-pane -t <pane_id> -p

# Capture last N lines
tmux capture-pane -t <pane_id> -p | tail -n 20
```

## Floating / Popup Panes

```bash
# Open a floating popup (tmux 3.2+)
tmux display-popup -E "command here"

# Floating popup with size
tmux display-popup -w 80 -h 20 -E "command here"

# Popup in background (non-blocking)
tmux display-popup -d '#{pane_current_path}' -E "less file.txt"
```

## Hidden Windows

```bash
# Create a window without switching to it
tmux new-window -d -n <name>

# Run command in new hidden window
tmux new-window -d -n tmux-agent -c ~ "claude"

# Move window between sessions
tmux move-window -s <src_session>:<window> -t <dst_session>
```

## IPC Sentinel Protocol

When acting as tmux-agent, always end your response with:

```
<<<TMUX_DONE>>>{"status":"ok","pane_id":"<id if created>","message":"<summary>"}<<<END>>>
```

If an error occurs:
```
<<<TMUX_DONE>>>{"status":"error","message":"<what went wrong>"}<<<END>>>
```
```

**Step 2: Write the file**

Save the content above to `~/.claude/skills/tmux_agent/references/tmux-cheatsheet.md`.

**Step 3: Verify**

```bash
wc -l ~/.claude/skills/tmux_agent/references/tmux-cheatsheet.md
```
Expected: > 50 lines

**Step 4: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add references/tmux-cheatsheet.md
git commit -m "docs: add tmux cheatsheet for agent context"
```

---

### Task 3: Write `send-command.sh`

**Files:**
- Create: `~/.claude/skills/tmux_agent/scripts/send-command.sh`

This is the core IPC script. It sends a JSON command to the tmux agent pane and waits for the sentinel response.

**Step 1: Write the script**

```bash
#!/usr/bin/env bash
# send-command.sh — Send a JSON command to the tmux agent and return its response
# Usage: send-command.sh '{"action":"view","file":"README.md"}'
set -euo pipefail

PANE_ID_FILE="/tmp/tmux-agent-pane"
SENTINEL_START="<<<TMUX_DONE>>>"
SENTINEL_END="<<<END>>>"
POLL_INTERVAL=0.2
TIMEOUT=30

if [[ ! -f "$PANE_ID_FILE" ]]; then
  echo '{"status":"error","message":"tmux agent not initialized. Run init-agent.sh first."}' >&2
  exit 1
fi

PANE_ID=$(cat "$PANE_ID_FILE")

# Verify pane still exists
if ! tmux list-panes -a -F "#{pane_id}" | grep -q "^${PANE_ID}$"; then
  echo '{"status":"error","message":"tmux agent pane no longer exists. Re-run init-agent.sh."}' >&2
  exit 1
fi

COMMAND="$1"

# Send the command
tmux send-keys -t "$PANE_ID" "$COMMAND" Enter

# Poll for sentinel
elapsed=0
while true; do
  output=$(tmux capture-pane -t "$PANE_ID" -p 2>/dev/null || echo "")

  if echo "$output" | grep -q "$SENTINEL_START"; then
    # Extract JSON between sentinels
    json=$(echo "$output" | sed -n "s/.*${SENTINEL_START}\(.*\)${SENTINEL_END}.*/\1/p" | tail -1)
    echo "$json"
    exit 0
  fi

  sleep "$POLL_INTERVAL"
  elapsed=$(echo "$elapsed + $POLL_INTERVAL" | bc)

  if (( $(echo "$elapsed >= $TIMEOUT" | bc -l) )); then
    echo '{"status":"error","message":"Timeout waiting for tmux agent response"}' >&2
    exit 1
  fi
done
```

**Step 2: Make executable**

```bash
chmod +x ~/.claude/skills/tmux_agent/scripts/send-command.sh
```

**Step 3: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add scripts/send-command.sh
git commit -m "feat: add send-command.sh IPC script"
```

---

### Task 4: Write `init-agent.sh`

**Files:**
- Create: `~/.claude/skills/tmux_agent/scripts/init-agent.sh`

Bootstraps the persistent tmux agent: creates a hidden pane, starts claude, sends its system prompt.

**Step 1: Write the script**

```bash
#!/usr/bin/env bash
# init-agent.sh — Initialize the persistent tmux agent in a hidden pane
set -euo pipefail

PANE_ID_FILE="/tmp/tmux-agent-pane"
CHEATSHEET="$HOME/.claude/skills/tmux_agent/references/tmux-cheatsheet.md"
AGENT_WINDOW="tmux-agent"

# Check we're inside tmux
if [[ -z "${TMUX:-}" ]]; then
  echo "Error: must be run inside a tmux session" >&2
  exit 1
fi

# Check if already initialized and pane still exists
if [[ -f "$PANE_ID_FILE" ]]; then
  existing=$(cat "$PANE_ID_FILE")
  if tmux list-panes -a -F "#{pane_id}" | grep -q "^${existing}$"; then
    echo "tmux agent already running in pane $existing"
    exit 0
  fi
fi

# Create hidden window and get its pane ID
tmux new-window -d -n "$AGENT_WINDOW"
PANE_ID=$(tmux list-panes -t "$AGENT_WINDOW" -F "#{pane_id}" | head -1)
echo "$PANE_ID" > "$PANE_ID_FILE"

# Start claude in the pane
tmux send-keys -t "$PANE_ID" "claude" Enter

# Wait for claude to be ready (prompt appears)
sleep 2

# Send system prompt with cheatsheet content
CHEATSHEET_CONTENT=$(cat "$CHEATSHEET")
SYSTEM_PROMPT="You are tmux-agent, a specialized Claude instance that manages tmux UI on behalf of the main Claude agent. You receive JSON commands and execute tmux operations. Always end your response with the sentinel: <<<TMUX_DONE>>>{...}<<<END>>> containing status and any relevant pane IDs. Here is your tmux reference:\n\n${CHEATSHEET_CONTENT}"

tmux send-keys -t "$PANE_ID" "$SYSTEM_PROMPT" Enter

echo "tmux agent initialized in pane $PANE_ID (window: $AGENT_WINDOW)"
```

**Step 2: Make executable**

```bash
chmod +x ~/.claude/skills/tmux_agent/scripts/init-agent.sh
```

**Step 3: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add scripts/init-agent.sh
git commit -m "feat: add init-agent.sh bootstrap script"
```

---

### Task 5: Write `toggle-agent-pane.sh`

**Files:**
- Create: `~/.claude/skills/tmux_agent/scripts/toggle-agent-pane.sh`

Shows or hides the tmux agent pane in a split.

**Step 1: Write the script**

```bash
#!/usr/bin/env bash
# toggle-agent-pane.sh — Show or hide the tmux agent pane
# Usage: toggle-agent-pane.sh show|hide
set -euo pipefail

PANE_ID_FILE="/tmp/tmux-agent-pane"
AGENT_WINDOW="tmux-agent"

if [[ ! -f "$PANE_ID_FILE" ]]; then
  echo "Error: tmux agent not initialized" >&2
  exit 1
fi

ACTION="${1:-toggle}"
CURRENT_WINDOW=$(tmux display-message -p "#{window_name}")

case "$ACTION" in
  show)
    if [[ "$CURRENT_WINDOW" == "$AGENT_WINDOW" ]]; then
      echo "Already viewing tmux-agent window"
      exit 0
    fi
    # Split current window and show agent in the new pane
    PANE_ID=$(cat "$PANE_ID_FILE")
    tmux split-window -h -d
    NEW_PANE=$(tmux display-message -p "#{pane_id}")
    # Swap new empty pane with the agent pane content by running a tail
    tmux send-keys -t "$NEW_PANE" "tmux swap-pane -s $PANE_ID -t $NEW_PANE" Enter
    echo "tmux agent pane now visible"
    ;;
  hide)
    # Move agent window back to hidden state
    tmux select-window -t "$AGENT_WINDOW" 2>/dev/null && tmux move-window -t 99 2>/dev/null || true
    echo "tmux agent pane hidden"
    ;;
  *)
    echo "Usage: toggle-agent-pane.sh show|hide" >&2
    exit 1
    ;;
esac
```

**Step 2: Make executable**

```bash
chmod +x ~/.claude/skills/tmux_agent/scripts/toggle-agent-pane.sh
```

**Step 3: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add scripts/toggle-agent-pane.sh
git commit -m "feat: add toggle-agent-pane.sh show/hide script"
```

---

### Task 6: Write `tmux_agent/SKILL.md`

**Files:**
- Create: `~/.claude/skills/tmux_agent/SKILL.md`

This is the core skill the main Claude agent loads. It teaches the agent how to initialize, communicate with, and manage the tmux agent.

**Step 1: Write the skill**

```markdown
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
```

**Step 2: Verify frontmatter is valid YAML**

```bash
head -5 ~/.claude/skills/tmux_agent/SKILL.md
```
Expected: lines starting with `---`, `name:`, `description:`

**Step 3: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add SKILL.md
git commit -m "feat: add tmux-agent SKILL.md"
```

---

### Task 7: Write `reload-in-tmux/SKILL.md`

**Files:**
- Create: `~/.claude/skills/reload-in-tmux/SKILL.md`

User-invocable command that launches a tmux session named after the current folder and resumes the Claude session inside it.

**Step 1: Get the current session ID**

The skill needs to capture `CLAUDE_SESSION_ID` (available as an env var in claude CLI) or derive it from `claude session list`.

**Step 2: Write the skill**

```markdown
---
name: reload-in-tmux
description: Starts a tmux session named after the current folder and resumes the current Claude session inside it. Use when the user runs /reload-in-tmux or asks to "open in tmux".
---

# reload-in-tmux Skill

Moves the current Claude session into a named tmux session.

## Step 1: Check if already in tmux

```bash
echo "${TMUX:-not_in_tmux}"
```

If output is not `not_in_tmux`, tell the user: "Already inside a tmux session. Use `tmux rename-session <name>` if you want to rename it." Then stop.

## Step 2: Get current folder name

```bash
basename "$PWD"
```

Use this as the tmux session name. Call it `SESSION_NAME`.

## Step 3: Get current Claude session ID

```bash
claude session list --format json | jq -r '.[0].id'
```

Call this `SESSION_ID`.

## Step 4: Create tmux session and resume Claude

```bash
tmux new-session -d -s "$SESSION_NAME" -c "$PWD"
tmux send-keys -t "$SESSION_NAME" "claude --resume $SESSION_ID" Enter
tmux attach -t "$SESSION_NAME"
```

Run these commands. The current terminal will attach to the new tmux session with Claude resumed.

## Notes
- If a session named `$SESSION_NAME` already exists, tmux will error. Offer to use `${SESSION_NAME}-2` or kill the existing one.
- The original Claude process will be replaced by the tmux attach.
```

**Step 3: Verify**

```bash
head -5 ~/.claude/skills/reload-in-tmux/SKILL.md
```

**Step 4: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add ../reload-in-tmux/SKILL.md
git commit -m "feat: add reload-in-tmux SKILL.md"
```

---

### Task 8: Write `view-file/SKILL.md`

**Files:**
- Create: `~/.claude/skills/view-file/SKILL.md`

User-invocable `/view` command and auto-trigger when Claude reads files.

**Step 1: Write the skill**

```markdown
---
name: view-file
description: Opens a file in a tmux split pane using the best viewer for its type. Triggered manually via /view or automatically when Claude reads markdown files. Delegates to tmux-agent.
---

# view-file Skill

Opens files in a tmux split using the appropriate viewer.

## Viewer Selection

| File type | Viewer |
|-----------|--------|
| `.md`, `.markdown` | `glow` |
| `.json` | `jq . <file> \| less` |
| Everything else | `less` |

## Step 1: Determine the file path

- **Manual (`/view path/to/file`):** use the provided path
- **Auto-trigger:** use the path of the file Claude just read

## Step 2: Determine file type

```bash
ext="${file##*.}"
```

Map to viewer per table above.

## Step 3: Ensure tmux-agent is running

Load and follow the `tmux-agent` skill to ensure the agent is initialized.

## Step 4: Send view command

```bash
~/.claude/skills/tmux_agent/scripts/send-command.sh "{\"action\":\"view\",\"file\":\"$FILE\",\"type\":\"$TYPE\"}"
```

Where `$TYPE` is `markdown`, `json`, or `text`.

## Step 5: Confirm to user

Parse the JSON response. On success, say: "Opened `$FILE` in a tmux pane using $VIEWER."
On error, show the error message.

## Auto-trigger Rule

This skill auto-triggers whenever Claude reads a `.md` file during any task. The view is non-blocking — Claude continues its work while the file is displayed.
```

**Step 2: Verify**

```bash
head -5 ~/.claude/skills/view-file/SKILL.md
```

**Step 3: Commit**

```bash
cd ~/.claude/skills/tmux_agent
git add ../view-file/SKILL.md
git commit -m "feat: add view-file SKILL.md"
```

---

### Task 9: Smoke test (manual)

**Prerequisites:** Must be inside an active tmux session.

**Step 1: Test init-agent**

```bash
~/.claude/skills/tmux_agent/scripts/init-agent.sh
```
Expected: `tmux agent initialized in pane %N (window: tmux-agent)`

**Step 2: Verify pane exists**

```bash
tmux list-panes -a | grep tmux-agent
```
Expected: at least one line with `tmux-agent`

**Step 3: Test send-command (view action)**

```bash
~/.claude/skills/tmux_agent/scripts/send-command.sh '{"action":"view","file":"~/.claude/skills/tmux_agent/README.md","type":"text"}'
```
Expected: JSON with `"status":"ok"`

**Step 4: Test toggle show**

```bash
~/.claude/skills/tmux_agent/scripts/toggle-agent-pane.sh show
```
Expected: agent pane appears as a split

**Step 5: Test toggle hide**

```bash
~/.claude/skills/tmux_agent/scripts/toggle-agent-pane.sh hide
```
Expected: split disappears

**Step 6: Final commit**

```bash
cd ~/.claude/skills/tmux_agent
git add -A && git commit -m "chore: implementation complete"
```
