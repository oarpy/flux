---
sidebar_position: 4
title: flux-todo
sidebar_label: flux-todo
slug: /todo
---

# flux-todo

Flux keeps your task list in [flux-todo](https://github.com/oarpy/flux-todo), a small service written in Rust. One binary is both the service, on the D-Bus session bus, and its command line client. Every command prints JSON, one object per line, and the binary links only glibc.

## In the shell

- `fluxsh msg toggle todo` opens and closes the task panel. Bind it in your compositor to reach your tasks from a key. The launcher lists it among its widgets too.
- The panel slides in from the screen edge set in **Settings → Tasks → Screen position**: top, bottom, left or right, separate from the bar's edge. When the panel and the bar share an edge, the panel joins the bar's shape.
- Type a task and press Enter to add it. Tick the box to mark it done, double-click it or use the pencil to edit it, and use the bin to remove it. **Clear completed** removes every done task at once.
- **Show completed tasks** in the same tab hides checked tasks from the panel without removing them.
- While the panel is open it follows `flux-todo watch`, so changes made from a terminal appear at once. Closed, it runs nothing.

## Commands

| Command | What it does |
| --- | --- |
| `flux-todo list` | Print the list |
| `flux-todo add TEXT...` | Add a task |
| `flux-todo toggle ID` | Mark a task done, or not done again |
| `flux-todo done ID`, `flux-todo undone ID` | Mark a task done or not done |
| `flux-todo edit ID TEXT...` | Change a task's text |
| `flux-todo delete ID` | Remove a task |
| `flux-todo move ID INDEX` | Move a task to a position, counted from 0 |
| `flux-todo clear-done` | Remove every done task |
| `flux-todo watch` | Print the list now and again on every change |
| `flux-todo quit` | Stop the service |

Any command but `quit` starts the service when it is not running, and `watch` starts it again if it goes away. Errors go to standard error as `{"error":"..."}` with exit status 1.

## Where tasks are kept

In `~/.local/share/flux/todo.json`, or `$XDG_DATA_HOME/flux/todo.json`. Every change goes to a temporary file that is then renamed over the list, so a crash never leaves half a file. A file that cannot be read is moved aside as `todo.json.broken-<time>` and never overwritten.

Change the list through `flux-todo` while the service runs: it holds the list in memory and does not reread the file.
