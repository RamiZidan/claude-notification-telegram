# Claude Code notifications

Desktop (and optional Telegram) notifications for Claude Code sessions, built with Claude Code hooks and one shell script.

You get a notification when:

- **Claude finishes a turn:** `✅ Claude finished: <session name>`
- **Claude is waiting on you**, because it asked a question (AskUserQuestion) or needs a permission approval: `❓ Claude needs your answer: <session name>`, with the question text.

Each notification:

- is **named after the session**: the name you gave with `/rename` if there is one, otherwise the session's automatic title, otherwise "Claude session". The body shows the project folder.
- **keeps coming back until you acknowledge it.** Clicking it, or its **Got it** button, acknowledges it. Closing it with X, or letting it expire, only snoozes it for `REPEAT` seconds (15 minutes by default).
- **stops by itself when you go back to the session.** Typing a prompt, answering the question or approving the permission stops the repeats and closes the open popup.
- **is not shown at all if you are already looking at that session's terminal window.**
- **works with several sessions at once.** Each session has its own popup and its own repeats, and acknowledging one leaves the others alone.

## Files

| File | What it is | Installed at |
|------|-----------|--------------|
| `notify-done.sh` | The hook script that does everything | `~/.claude/notify-done.sh` |
| `hooks.json` | The `hooks` block for Claude Code settings | merged into `~/.claude/settings.json` |
| `telegram.env.example` | Template for the optional Telegram settings | copy to `~/.claude/telegram.env` |

The installed copies are the live ones. This folder is a copy for reference and reinstalling. If you change the script, copy it back here.

## Requirements

- Linux desktop on **X11** with a notification daemon (tested on MATE, Parrot OS).
- `notify-send` **0.7.9 or newer**, for the `-A` action buttons and `-p` print-id options. Tested with 0.8.6.
- `jq`, `gdbus` (from glib) and `xdotool`. `xdotool` is only needed for the "skip if focused" feature.
- A terminal that sets `WINDOWID` for each window, such as mate-terminal, xterm or konsole. It is only needed for the "skip if focused" feature.
- `curl`, only for Telegram.

## Install

```bash
cd ~/projects/claude-notification
cp notify-done.sh ~/.claude/notify-done.sh && chmod +x ~/.claude/notify-done.sh

# Merge the hooks into user settings: this appends to any hooks you already have and replaces nothing else
cp ~/.claude/settings.json ~/.claude/settings.json.bak
jq -s '.[0] as $s | .[1].hooks as $h
  | $s | .hooks = (($s.hooks // {}) as $o | reduce ($h|keys[]) as $k ($o; .[$k] = ((.[$k] // []) + $h[$k])))' \
  ~/.claude/settings.json hooks.json > /tmp/settings.json && mv /tmp/settings.json ~/.claude/settings.json

# Validate
jq -e '.hooks | keys' ~/.claude/settings.json
```

`hooks.json` refers to the script as `/home/social/.claude/notify-done.sh`. On a different user account, change that path first.

A running session picks up the change on its own. If it doesn't, open `/hooks` once, or restart with `claude --continue`.

## How it works

### Hooks

| Hook event | Matcher | Script mode | Why |
|-----------|---------|-------------|-----|
| `Stop` | none | *(none)*, "finished" | Claude finished its reply |
| `PreToolUse` | `AskUserQuestion` | `ask` | Claude is about to ask you a question. The question text is in `tool_input.questions[0].question` |
| `Notification` | `permission_prompt\|elicitation_dialog` | `ask` | Claude is waiting for a permission approval or an MCP input dialog. The text is in `.message` |
| `UserPromptSubmit` | none | `clear` | You typed something, so you're back |
| `PostToolUse` | `*` | `clear` | A tool ran, so your answer or approval went through |

The `Notification` event's idle reminder (`idle_prompt`) is left out on purpose. It always follows a `Stop`, so it would only duplicate the "finished" notification.

Every hook command ends in `2>/dev/null || true`, so a notification problem can never block or break Claude.

### Script modes (`notify-done.sh [ask|clear]`)

The script reads the hook's JSON from stdin (`session_id`, `transcript_path`, `cwd`, `tool_input`, `message`).

1. **Always first:** it stops any reminder already running for this `session_id` (`stop_nag`). It kills the background loop and closes the open popup over D-Bus (`org.freedesktop.Notifications.CloseNotification`). So a new notification replaces the old one.
2. **`clear`:** stops there.
3. **Focus check:** if this session's terminal window has focus, it stops there too. No desktop popup and no Telegram message.
4. **Session name:** read from the transcript (`transcript_path`, JSONL). It takes the last `{"type":"custom-title","customTitle":...}` line (your `/rename`), otherwise the last `{"type":"ai-title","aiTitle":...}` line.
5. **Repeat loop**, run in the background so the hook returns at once:
   - `notify-send -p -A default=Open -A ack="Got it" ...` waits until the popup closes. It prints the notification ID on line 1 and, if you clicked, the action name on line 2. Both are saved to `~/.claude/notify-state/<session_id>.out`.
   - If line 2 is not empty, you clicked the popup or **Got it**: acknowledged, so the loop ends.
   - If it is empty, you dismissed it or it expired: the loop waits `REPEAT` seconds, checks focus again (focused means acknowledged), and shows the popup again.
   - The loop's PID is saved to `~/.claude/notify-state/<session_id>.pid` so that `clear` can stop it.
6. **Telegram:** if `~/.claude/telegram.env` exists, it sends the message once (no repeats).

`ask` notifications use urgency `critical`, so most notification daemons keep them on screen until you dismiss them. "Finished" notifications use `normal`.

### Skipping the notification when you're looking at the session

On X11, mate-terminal and most other terminals export `WINDOWID`, the X window ID of the terminal window. Claude Code passes it on to the hook. The script compares it with `xdotool getactivewindow`:

```bash
focused() { [ -n "$WINDOWID" ] && [ "$(xdotool getactivewindow 2>/dev/null)" = "$WINDOWID" ]; }
```

If they are equal, you're looking at the session, so nothing is sent.

### State

`~/.claude/notify-state/` holds at most two files for each session with an active reminder: `<session_id>.pid` and `<session_id>.out`. Both are removed when the reminder is acknowledged or cleared. You can delete this folder at any time.

## Configuration

| What | Where | Default |
|------|-------|---------|
| Time between repeats | `REPEAT=` at the top of `notify-done.sh` (seconds) | `900` (15 min) |
| Which prompts count as "needs answer" | `Notification` matcher in settings | `permission_prompt\|elicitation_dialog` |
| Telegram | `~/.claude/telegram.env` | off |

A new `REPEAT` value applies to new notifications. Reminders that are already running keep the old value until they end.

## Telegram (optional)

1. In Telegram, message `@BotFather` and send `/newbot`. Copy the token it gives you.
2. Send any message to your new bot. Then open `https://api.telegram.org/bot<TOKEN>/getUpdates` and find `"chat":{"id":...}`.
3. Create the settings file and keep it private:
   ```bash
   cp telegram.env.example ~/.claude/telegram.env   # then edit both values
   chmod 600 ~/.claude/telegram.env
   ```
4. Test it: `echo '{}' | bash ~/.claude/notify-done.sh`

Telegram messages contain the session name, the project folder name and, for `ask`, the question text. That content leaves your machine.

## Testing

```bash
# "ask" notification for a fake session (WINDOWID=1 makes sure it counts as "not focused")
echo '{"session_id":"t1","cwd":"/x/demo","tool_input":{"questions":[{"question":"Test?"}]}}' \
  | WINDOWID=1 bash ~/.claude/notify-done.sh ask
ls ~/.claude/notify-state          # t1.pid, t1.out

# clear it: the popup closes and the state files are removed
echo '{"session_id":"t1"}' | bash ~/.claude/notify-done.sh clear
ls ~/.claude/notify-state

# focused case: nothing is sent and no state is created
echo '{"session_id":"t2","cwd":"/x/demo"}' | WINDOWID=$(xdotool getactivewindow) bash ~/.claude/notify-done.sh
```

## Known limits

- **Tabs:** focus is checked for the whole window, not the tab. If a session runs in one tab and you're looking at another tab of the same window, the notification is skipped. Use one window per session to avoid this.
- **Moved tabs:** if you drag a tab out into a new window, the session keeps its old `WINDOWID`, so the focus check stops matching.
- **Coming back to the window** doesn't close an open popup straight away. It closes when you type or answer, or at the next repeat check.
- **Denied permission:** denying a request doesn't trigger `PostToolUse`, so the reminder continues until your next prompt or until you click it.
- **Clicking a popup** acknowledges it but doesn't bring the terminal to the front.
- **Wayland and tmux:** there is no `WINDOWID` or `xdotool getactivewindow` there, so the focus check never matches and you're always notified. Everything else still works.
- **Telegram** sends each message once. It doesn't repeat, and it isn't withdrawn when you acknowledge on the desktop.

## Uninstall

```bash
jq 'del(.hooks.Stop, .hooks.PreToolUse, .hooks.Notification, .hooks.UserPromptSubmit, .hooks.PostToolUse)' \
  ~/.claude/settings.json > /tmp/s.json && mv /tmp/s.json ~/.claude/settings.json
rm -rf ~/.claude/notify-done.sh ~/.claude/notify-state ~/.claude/telegram.env
```

That `jq` command removes **all** hooks on those five events. If you've added other hooks of your own since, delete only the entries that call `notify-done.sh`, or run `/hooks`.
# claude-notification-telegram
