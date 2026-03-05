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
# Send command to pane (Enter sends the keystroke)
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
