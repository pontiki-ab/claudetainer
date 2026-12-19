# Sessions

Each session gets a folder, a HOME inside it, and shared download caches. A sweep frees the disk. Procedures are
in [runbooks/02_sessions.md](runbooks/02_sessions.md).

## Layout

| Path | Holds | Removed by |
|---|---|---|
| `/workspace/sessions/home/` | the server's own folder, and the session it creates at start | never, it is fixed |
| `/workspace/sessions/home/*` | whatever that session cloned | the sweep, 30 days after the newest file changed |
| `/workspace/sessions/bridge-<id>/` | one on-demand session: its clones | the sweep, once claude.ai reports the session archived or deleted |
| `/workspace/sessions/scheduled-<name>-<time>/` | one scheduled session: its clones | the sweep, once claude.ai reports the session archived or deleted |
| any other folder in `/workspace/sessions/` | belongs to no session | the sweep, 30 days after the newest file changed |
| `<session folder>/.home/` | that session's HOME: GOPATH, `~/.local`, its kubeconfig | with its folder |
| `/workspace/.cache/` | Go module and build caches, npm, uv, Composer and mise caches, `XDG_CACHE_HOME`, shared | the sweep, whole, above the cache limit |
| `/workspace/.tmp/` | Claude Code's temp folder, `CLAUDE_CODE_TMPDIR`: scratchpads and background-command output, one folder per working directory | the sweep, with its session folder. Any other folder per session, 30 days after its newest file changed |
| `~/.claude/jobs/<id>/tmp/` | a background session's temp folder, `CLAUDE_JOB_DIR/tmp`, on the small `~/.claude` volume | the sweep, once the job's session folder is gone, or 30 days after its newest file changed. `state.json` next to it stays |
| `/run/user/1000/` | `XDG_RUNTIME_DIR`: the sockets for messages between sessions | the next pod restart |
| `/opt/nvm/` | Node 26, and whatever `npm install -g` adds | the next pod restart |
| `/opt/mise/` | the links to PHP 8.3 to 8.6, and whatever `mise install` adds | the next pod restart |
| `~/.claude/projects/` | transcripts, one folder per session folder | Claude Code, after 365 days |

The volume is 100 GiB, see [05_deployment.md](05_deployment.md).

## Hooks

claudetainer's hooks live in `/etc/claude-code/managed-settings.json` in the image. Claude Code merges them with
the hooks in your personal settings.

| Hook | Script | Does |
|---|---|---|
| WorktreeCreate | `worktree-create.sh` | a `bridge-*` name gets `/workspace/sessions/<name>/`, the same folder again on resume. Any other name, such as a subagent's, gets a real `git worktree` |
| SessionStart | `session-start.sh` | writes HOME, GOPATH, KUBECONFIG and PATH into the session's env file, which Claude Code sources before every Bash command |

The env file reaches Bash commands only. Hooks, gopls and MCP servers keep `HOME=/home/agent`. So the cache
locations are set in the container environment, not per session.

## Messages between sessions

A peer message is a message that another session or a script sends to a session, not the owner. Examples are
SendMessage from another session and the alert updates that the alerts-triage gate script posts.

The managed settings set `crossSessionInbound` to `accept`, so every session reads peer messages at once. The
session sees each one marked as sent by another session, not by the owner.

Every session here bypasses permission prompts. Without the setting, Claude Code holds each peer message in such a
session for the owner's approval. A message that nobody approves expires unread.

## Scheduled sessions

A scheduled session is a session that starts on a cron schedule with a fixed prompt. You read and answer it in
claude.ai like any other session.

1. A CronJob in the chart runs `kubectl exec` into the claudetainer pod.
2. When the entry has a gate script, the CronJob runs it in the pod first. Empty output ends the run with no
   session. Other output is appended to the prompt.
3. The CronJob passes a name and pipes the prompt to `scheduled-session.sh`, which creates
   `/workspace/sessions/scheduled-<name>-<time>/`.
4. It starts `claude --bg --remote-control` there. The session shows in claude.ai as `<name> <time>`.
5. `bg-sessions.sh pin` pins the new session.

A job that passes a title as the second argument keeps one session for all its runs. Example: a daily issue digest
with the title `GH issues`. The script keeps the claude.ai ID of that session in `~/.claude/scheduled/<name>.session`.

- While claude.ai has not archived or deleted that session, a run posts the prompt to it as a peer message.
- Otherwise the run starts a new session as above, with the title as its name, and stores its ID.
- A run whose status check fails ends with an error and starts nothing.
- To adopt a session that you opened in claude.ai, write its `cse_` ID into the file.

Background sessions run under Claude Code's own supervisor process inside the pod, apart from the
`claude remote-control` server. A pinned session stays connected until you archive it, like a claude.ai session:

| Event | What keeps it connected |
|---|---|
| 8 hours idle | the pin. The supervisor stops only unpinned idle sessions |
| pod restart | `claudetainer-start` runs `bg-sessions.sh resume`. It resumes each background session, in any job state, unless claude.ai reports it archived or deleted |
| you archive it | the hourly `bg-unpin` CronJob runs `bg-sessions.sh unpin-archived`. The supervisor then stops it after 8 hours idle |

## Decisions

- **`claude --bg --remote-control`, not a session from the server.** The server cannot start a session itself.
  A background session with Remote Control shows in claude.ai and uses the pod's login.
- **Started by `kubectl exec`, not by a pod of its own.** A second pod needs its own login, because a refresh
  token works once. Cost: a ServiceAccount that may exec into the claudetainer pod, see
  [06_access.md](06_access.md).
- **Schedule and prompt in the chart, the start script in the image.** The prompt is personal. The way to start
  a session is the same for every user.
- **One session per job, as an option.** A digest that runs every day reads better as one conversation, and it
  holds 300 MiB once instead of once per run. The ID file, not the title, finds the session, because claude.ai
  titles are not unique. The prompt arrives through the same endpoint as the wake message.
- **A gate script decides if a scheduled session starts.** A check that rarely finds work can run every hour.
  The gate costs a few queries, and Claude runs only when there is work. The gate runs in the pod, so it has
  the pod's gh login and network access.
- **Pin and resume, not a session from the server.** The supervisor dies with the pod, and the server brings back
  only its own sessions. So the start script runs `claude respawn` for the scheduled ones. That continues the
  same session under the same claude.ai entry. `claude --bg --resume` would start a copy with no claude.ai
  connection, because the old pod's session records still look live.
- **A wake message for each session busy at the stop.** After a restart the server starts a session only when
  claude.ai sends it something. `wake.sh run` posts one message to each session that was busy, once the server
  has registered. It skips sessions that already run and sessions claude.ai reports archived or deleted.
  Claude Code resumes the work on its own. The message only makes the server start the process.
- **Busy, from Claude Code's own status file.** Each session process keeps a status in
  `~/.claude/sessions/<pid>.json`: `busy`, `waiting` or `idle`. `busy` covers a running turn and background tasks
  after the turn ended. `waiting` means a question or a permission prompt is open. A message would make the session
  guess the answer, so a waiting session gets none.
- **The status copied by a preStop hook.** Claude Code deletes its status file on a clean exit. So the chart's
  preStop hook runs `wake.sh save` before Kubernetes stops the container. A killed process leaves its file behind,
  so after an out-of-memory kill `wake.sh run` reads the files of the processes started since the last start.
- **The server's own session archived at start.** At each start the server creates an empty session in
  `/workspace/sessions/home/`, unless the one from the last start is still open. Each image release restarts the
  pod, so an empty session would appear every day. `archive-server-session.sh` archives the new one through
  `POST /v1/code/sessions/<id>/archive`, an undocumented endpoint. The server keeps working with its session
  archived, and the next start reconnects every other session. `--no-create-session-in-dir` does not work here. With it
  the server did not find its claude.ai environment again, and every session went offline.
- **The wake message through an undocumented endpoint.** `POST /v1/code/sessions/<id>/events` is what claude.ai
  posts a typed message to. The session sees the message as sent by another session, so it never takes it as
  your answer.
- **A pin per scheduled session.** No setting changes the 8-hour idle stop in Claude Code 2.1.316. A pin is the
  only exemption. `bg-sessions.sh` edits `~/.claude/jobs/pins.json` under the lock the supervisor uses. Cost: each
  unarchived scheduled session holds about 300 MiB of the pod's memory. Under low memory the supervisor stops
  pinned idle sessions too.
- **Resume everything claude.ai has not archived or deleted.** The job state `done` only means the last turn
  ended, so it cannot tell a finished session from an idle one. The resume reads the same endpoint and borrowed
  token as the sweep. An error answer from claude.ai still resumes the session. An expired token skips all of
  them. They then stay disconnected until you resume them by hand, see
  [runbooks/02_sessions.md](runbooks/02_sessions.md).

- **A folder per session, from `--spawn worktree` and a WorktreeCreate hook.** Git worktrees of one repo do not
  fit sessions that clone several repos. The hook-created folder is empty, and Claude clones into it.
- **No WorktreeRemove hook.** In Claude Code 2.1.283, `claude rc` runs that hook for every live session at
  shutdown, not only on archive. A folder counts as clean unless it is itself a git repo, and ours hold clones one
  level down. So a WorktreeRemove hook would delete uncommitted work on every restart. The sweep cleans up
  instead.
- **A session folder goes when claude.ai reports its session archived or deleted.** An active session keeps its
  folder at any age. A `bridge-<id>` folder carries the session ID in its name. A scheduled session's ID is in
  Claude Code's job record, `~/.claude/jobs/*/state.json`. A folder with no ID goes 30 days after its newest
  file changed, and so do the home session's subfolders.
- **An undocumented endpoint.** `GET /v1/code/sessions/<id>` on api.anthropic.com is what Claude Code itself
  reads. A Claude Code release can change it. Any answer but `archived`, `active` or a 404 keeps the folder.
- **The sweep borrows the running server's access token.** It never refreshes the token, because a refresh token
  works once. An expired token skips the session check for that day.
- **A 404 counts only when another session answered.** A token from another account gets a 404 for every
  session. That would otherwise delete every folder.
- **A daily CronJob, not a hook.** A CronJob in the chart runs the sweep through `kubectl exec` at 04:30 UTC,
  before the 05:00 Longhorn trim returns the freed blocks.
- **No sudo, HOME per session.** Tools that install into HOME stay inside one session and vanish with its folder.
  Anything that needs root must go into the image.
- **Shared download caches.** Go, npm and uv caches are content-addressed and safe for parallel use. Cost: a
  session can poison an entry the others then read. The sweep wipes the cache whole above the cache limit.
- **Shared XDG cache.** `XDG_CACHE_HOME` points into `/workspace/.cache`, so tools such as golangci-lint and gopls
  share one cache. Without it, each session's HOME holds a cold copy.
- **Hourly Go build cache prune.** Go's own trim keeps entries for 5 days. A busy day of Go work adds over 30 GiB
  in 12 hours, faster than the daily sweep catches. So `sweep.sh cache` runs every hour. It deletes Go build
  entries unused for 6 hours, then applies the 20 GiB cache limit. Cost: a session idle for 6 hours rebuilds from
  scratch.
- **Cache limits per pod.** The defaults fit a cache that shares the workspace volume. A pod whose
  `/workspace/.cache` is a disk of its own sets `CLAUDETAINER_CACHE_LIMIT_GIB` and
  `CLAUDETAINER_GO_BUILD_IDLE_HOURS` to keep caches longer.
- **Claude Code's temp folder on the workspace volume.** A session that resumes after a restart can still read
  the output of a background command that the restart cut off, and its scratchpad. A resumed session keeps its
  session ID, so the paths in its transcript stay valid. Cost: every background command's output goes through
  Longhorn replication. Bash commands keep `TMPDIR` unset, so build and test temp files stay in `/tmp`.
- **Sockets in `XDG_RUNTIME_DIR`.** Claude Code puts its sockets in `XDG_RUNTIME_DIR` when it is set, else in
  `CLAUDE_CODE_TMPDIR`. `/run/user/1000` is in the image, so a restart empties it and leaves no stale sockets.
- **Temp folders follow session folders by name.** Claude Code names a temp folder after the working directory,
  with each character but a letter or digit turned into `-`. A session folder's name can be the start of another
  one's, such as `scheduled-x` and `scheduled-x-2`. The sweep then keeps the longer one's temp folder while the
  shorter one's session folder exists.
- **nvm writable and shared.** nvm refuses to switch Node while an npm prefix outside its folder is set, so there
  is no per-session npm prefix. `npm install -g` and `nvm install` write into `/opt/nvm`, shared by every session
  and lost on restart.
- **Per-session kubeconfig.** `kubens` in one session changes only that session. Git and gh config stay shared,
  sessions only read them.
- **bypassPermissions.** Sessions never stop for approval. The credential scopes in
  [06_access.md](06_access.md) are the only fence.
- **Transcripts kept 365 days.** claude.ai keeps its own copy. The local one is on the backed-up config volume.
- **Nothing else shared.** No read-only reference folders. The personal config reaches every session anyway.

All sessions run as the same user, so a session can read or change another's folder. Only separate pods would
stop that, see [01_architecture.md](01_architecture.md).
