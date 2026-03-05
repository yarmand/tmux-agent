# tmux-agent

An claude code plugin that integrates tmux as a UI manager. All tmux and UI operations are delegated to a persistent background Claude agent (the "tmux agent") to avoid consuming main agent context. The tmux agent maintains a live mental model of the UI and can manage complex layouts: floating panes, interactive menus, file viewers, etc.

This is a pet project to learn how to write claude code plugins.