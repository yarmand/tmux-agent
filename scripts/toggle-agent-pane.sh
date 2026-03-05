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
