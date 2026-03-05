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
