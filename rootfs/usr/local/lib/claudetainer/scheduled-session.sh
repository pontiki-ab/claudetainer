#!/usr/bin/env bash
# Starts a background session with Remote Control on, in a new folder, with the prompt read from stdin.
# The chart's scheduled-session CronJobs call it through kubectl exec.
#   scheduled-session.sh <name>           a new session per run, titled "<name> <stamp>"
#   scheduled-session.sh <name> <title>   one session per job, titled <title>. A run posts the prompt to it while
#                                         claude.ai has not archived or deleted it, else starts a new one
set -euo pipefail
shopt -s nullglob

# ---- knobs ----
SESSIONS=/workspace/sessions
TRIES=60 # attempts, 2 s apart, to read the claude.ai ID of a new session from its job record

log() { printf 'scheduled-session: %s\n' "$*" >&2; }

# shellcheck source=rootfs/usr/local/lib/claudetainer/session-api.sh
source "$(dirname "$0")/session-api.sh"

name="${1:-}"
title="${2:-}"
case "$name" in
  '' | *[!a-z0-9-]*)
    log "usage: scheduled-session.sh <name matching [a-z0-9-]+> [title] < prompt"
    exit 1
    ;;
esac
prompt="$(cat)"
if [ -z "$prompt" ]; then
  log "no prompt on stdin"
  exit 1
fi

# Holds the claude.ai ID of the job's session. Seed it by hand to adopt a session that claude.ai started.
ID_FILE="$CONFIG/scheduled/$name.session"

# Prints the claude.ai ID of the session started in folder $1, or fails after TRIES.
bridge_id() {
  local i states id
  for ((i = 0; i < TRIES; i++)); do
    states=("$CONFIG"/jobs/*/state.json)
    if [ "${#states[@]}" -gt 0 ]; then
      id="$(jq -r --arg cwd "$1" 'select(.cwd == $cwd) | .bridgeSessionId // empty' "${states[@]}" 2> /dev/null | tail -1)"
      if [ -n "$id" ]; then
        echo "$id"
        return 0
      fi
    fi
    sleep 2
  done
  return 1
}

# An unclear status fails the run, so a claude.ai outage never starts a second session.
if [ -n "$title" ] && [ -s "$ID_FILE" ]; then
  id="$(cat "$ID_FILE")"
  if ! load_token; then
    log "no valid access token, $id not checked"
    exit 1
  fi
  status="$(session_status "$id")"
  case "$status" in
    archived | deleted) log "$id: $status, starting a new session" ;;
    'HTTP '* | 'unreadable answer' | '')
      log "$id: claude.ai status ${status:-empty}, no session started"
      exit 1
      ;;
    *)
      code="$(post_message "$id" "$prompt")"
      if [ "$code" != 200 ]; then
        log "$id: message failed with HTTP $code"
        exit 1
      fi
      log "$id: $status, prompt sent"
      exit 0
      ;;
  esac
fi

# kubectl exec skips claudetainer-start, which unsets these. Claude and nvm need them absent.
unset BASH_ENV CLAUDE_ENV_FILE NPM_CONFIG_PREFIX

stamp="$(date -u +%Y-%m-%d-%H%M)"
dir="$SESSIONS/scheduled-$name-$stamp"
mkdir -p "$dir"
cd "$dir"
claude --bg --remote-control "${title:-$name $stamp}" --permission-mode bypassPermissions "$prompt"
"$(dirname "$0")/bg-sessions.sh" pin "$dir"
[ -n "$title" ] || exit 0

if ! id="$(bridge_id "$dir")"; then
  log "no claude.ai ID for $dir after $((TRIES * 2)) s, the next run starts another session"
  exit 1
fi
mkdir -p "$(dirname "$ID_FILE")"
echo "$id" > "$ID_FILE"
log "$id: started and stored in $ID_FILE"
