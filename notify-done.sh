#!/usr/bin/env bash
# Desktop/Telegram notification named after the session.
#   (no arg)  Stop hook: "finished"
#   ask       AskUserQuestion / Notification hooks: pending question
#   clear     UserPromptSubmit / PostToolUse hooks: you're back, stop nagging
# The desktop popup comes back every REPEAT seconds until you click it (body or "Got it").
# Closing it with X only snoozes it.
REPEAT=900
dir=~/.claude/notify-state; mkdir -p "$dir"
in=$(cat)
sid=$(jq -r '.session_id // "nosession"' <<<"$in")

stop_nag() {
  [ -f "$dir/$sid.pid" ] && kill "$(cat "$dir/$sid.pid")" 2>/dev/null
  [ -s "$dir/$sid.out" ] && gdbus call --session --dest org.freedesktop.Notifications \
    --object-path /org/freedesktop/Notifications \
    --method org.freedesktop.Notifications.CloseNotification "$(head -1 "$dir/$sid.out")" >/dev/null 2>&1
  rm -f "$dir/$sid.pid" "$dir/$sid.out"
}

# True when this session's terminal window has focus (X11; mate-terminal sets WINDOWID per window).
focused() { [ -n "$WINDOWID" ] && [ "$(xdotool getactivewindow 2>/dev/null)" = "$WINDOWID" ]; }

stop_nag
[ "$1" = clear ] && exit 0
focused && exit 0   # you're looking at it already

t=$(jq -r '.transcript_path // empty' <<<"$in")
cwd=$(jq -r '.cwd // empty' <<<"$in")
title=""
if [ -f "$t" ]; then
  title=$(grep -h '"type":"custom-title"' "$t" | tail -1 | jq -r '.customTitle // empty')
  [ -z "$title" ] && title=$(grep -h '"type":"ai-title"' "$t" | tail -1 | jq -r '.aiTitle // empty')
fi
[ -z "$title" ] && title="Claude session"

if [ "$1" = ask ]; then
  head="❓ Claude needs your answer: $title"
  body=$(jq -r '.tool_input.questions[0].question // .message // "Pending question"' <<<"$in")
  urgency=critical
else
  head="✅ Claude finished: $title"
  body=""
  urgency=normal
fi
body="${body:+$body — }$(basename "$cwd")"

# Nag loop in the background so the hook returns at once.
(
  while :; do
    focused && break   # you came back to the window = acknowledged
    notify-send -p -a "Claude Code" -u "$urgency" -i dialog-information \
      -A default=Open -A ack="Got it" "$head" "$body" > "$dir/$sid.out"
    [ -n "$(sed -n 2p "$dir/$sid.out")" ] && break   # clicked = acknowledged
    sleep "$REPEAT"                                   # dismissed/expired = snooze
  done
  rm -f "$dir/$sid.pid" "$dir/$sid.out"
) </dev/null >/dev/null 2>&1 &
echo $! > "$dir/$sid.pid"
disown

# Telegram (optional, sent once): needs ~/.claude/telegram.env with TELEGRAM_BOT_TOKEN=... and TELEGRAM_CHAT_ID=...
if [ -f ~/.claude/telegram.env ]; then
  . ~/.claude/telegram.env
  curl -s -m 10 "https://api.telegram.org/bot${TELEGRAM_BOT_TOKEN}/sendMessage" \
    --data-urlencode "chat_id=${TELEGRAM_CHAT_ID}" \
    --data-urlencode "text=$head
$body" >/dev/null
fi
