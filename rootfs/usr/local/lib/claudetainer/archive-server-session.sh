#!/usr/bin/env bash
# Archives the empty session that the server creates at start. claudetainer-start runs it in the background.
# The server creates one only when the session it created at the last start is archived. Without it, the server
# does not find its claude.ai environment again, so the start script cannot pass --no-create-session-in-dir.
set -euo pipefail

# ---- knobs ----
TRIES=60  # attempts, 2 s apart, to see the server create its session
SETTLE=10 # seconds to wait after the server creates it, before the archive

log() { printf 'archive-server-session: %s\n' "$*" >&2; }

# shellcheck source=rootfs/usr/local/lib/claudetainer/session-api.sh
source "$(dirname "$0")/session-api.sh"

pointed() { jq -r '.sessionId // empty' "$POINTER" 2> /dev/null || true; }

old="$(pointed)"
for ((i = 0; i < TRIES; i++)); do
  id="$(pointed)"
  [ -n "$id" ] && [ "$id" != "$old" ] && break
  sleep 2
done
# The server keeps a session it created earlier that is not archived. It may be in use, so it stays.
if [ "$i" = "$TRIES" ]; then
  log "the server created no session, archiving none"
  exit 0
fi
sleep "$SETTLE"
if ! load_token; then
  log "no valid access token, $id stays"
  exit 0
fi
code="$(archive_session "$id")"
case "$code" in
  200) log "$id: archived" ;;
  *) log "$id: archive failed with HTTP $code" ;;
esac
