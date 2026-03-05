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
