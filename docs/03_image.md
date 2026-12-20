# Image

`ghcr.io/pontiki-ab/claudetainer` is Docker's Claude Code sandbox image plus a pinned tool layer. It builds for amd64
and arm64. Procedures are in [runbooks/03_image.md](runbooks/03_image.md).

## Base

`docker/sandbox-templates:claude-code-minimal-<version>`, pinned by digest. Docker Inc. publishes it for its
Docker Sandboxes product. It brings Ubuntu 26.04, the user `agent` (uid 1000), tini, git, gh, jq, ripgrep, make,
uv and the docker CLI.

The template is built for one agent per container. Every session here shares one pod, so the Dockerfile removes:

| Removed | Why |
|---|---|
| sudo and the `NOPASSWD` sudoers entry | one session could change the OS under all others |
| `/etc/sandbox-persistent.sh`, `BASH_ENV`, the global `CLAUDE_ENV_FILE` | an env file every session writes and every shell sources |
| `/usr/local/share/npm-global` and `NPM_CONFIG_PREFIX` | a prefix outside nvm, which nvm refuses to work with |
| the base's Claude Code under `/home/agent/.local` | unpinned and writable by the pod user |

## Tools

Every version is an `ARG` at the top of the `Dockerfile`, with a `# renovate:` line naming its source.

| Group | Tools |
|---|---|
| Claude | Claude Code, root-owned in `/opt/claude`, updater off |
| Kubernetes | kubectl, helm 4, kustomize, kubeconform, kubeseal, yq, kubectx, kubens, k9s |
| Talos | talosctl |
| Go | Go, gopls, golangci-lint, gofumpt, govulncheck, oapi-codegen, delve |
| Node | nvm with Node 26 |
| PHP | PHP 8.3 to 8.6 from packages.sury.org, linked into mise, 8.6 the default. Composer, Xdebug and PCOV, Intelephense |
| Build | build-essential, pkg-config, python3, perl |
| Lint | shellcheck, shfmt, actionlint, hadolint, yamllint, prettier, Renovate |
| Databases | psql 19 from PGDG, pgcli, sqlite3 |
| Base extras | file, wget, zip, a `uvx` wrapper around `uv tool run` |
| Browser | Playwright Chromium and the Playwright MCP server |
| Metrics | `login-exporter`, built from `cmd/login-exporter/` in a Go stage of the same Dockerfile |

## Plugins

The five official plugins, gopls-lsp, php-lsp, feature-dev, context7 and playwright, come from a copy of Anthropic's
marketplace vendored at a pinned commit in `/opt/claudetainer-plugins`. The start script installs them from
there.

- The copy is renamed `claudetainer-plugins`. Claude Code reserves `claude-plugins-official` for the GitHub
  source and refuses it from a folder.
- The playwright plugin runs `npx @playwright/mcp@latest` upstream. The copy runs the pinned server in the image
  instead. context7 talks to a hosted HTTP server, which nothing can pin.
- The context7 plugin sends `${CONTEXT7_API_KEY}` from the environment upstream. The copy uses a headersHelper,
  `context7-headers.sh`, which reads the key from the Secret file. Without the file, context7 runs anonymously.
- The browser comes from the MCP server's own Playwright, so its revision always matches the server.
- No VictoriaMetrics or VictoriaLogs MCP server. Each session starts its own copy over stdio. mcp-victoriametrics
  holds about 560 MiB and mcp-victorialogs about 95 MiB, so 8 sessions used about 4 GiB. Sessions curl the HTTP
  APIs at `$VM_INSTANCE_ENTRYPOINT` and `$VL_INSTANCE_ENTRYPOINT` instead.

## Skills

The image ships no skills. Skills, personal rules and facts about one cluster come from the operator's Claude
config, `files/claude/` of the chart. The start script copies it into `~/.claude` at every start.

- **Why not the managed directory.** Claude Code also loads skills from `/etc/claude-code/.claude/skills/`. A
  skill there wins over a personal skill of the same name, so an operator could not replace it. Anything the
  image ships is forced on everyone who runs it.

## Decisions

- **Docker's image over a community one or our own from scratch.** Anthropic publishes no ready-made image. The
  community Remote Control images have 0 to 6 GitHub stars each, and the image holds the Claude login, the GitHub
  token and a cluster-admin token. Docker Inc. is a publisher already trusted for the docker CLI.
- **The minimal variant, versioned tag.** The full variant ships Ubuntu's older Go and Node, which the pinned
  ones would shadow. A versioned tag such as `claude-code-minimal-0.7.0` makes every base change a numbered
  Renovate PR.
- **Not airlock's image.** airlock is built for `docker run` on a Mac: it is arm64 only, starts as root and
  seeds config from bind mounts.
- **nvm with Node 26.** Every repo pins 26 in `.nvmrc`, and CI runs that. nvm stays, so a session can install
  another version for one repo.
- **PHP from packages.sury.org, linked into mise.** packages.sury.org is the apt repository of the Debian PHP
  maintainer. It has PHP 8.3 to 8.6 for Ubuntu 26.04 on amd64 and arm64, with pdo_pgsql, pdo_sqlite, Xdebug and
  PCOV. Its older Launchpad PPA has no 26.04 builds. `mise link` registers each `/usr/bin/phpX.Y` as the mise
  version X.Y, so `MISE_PHP_VERSION` and `.tool-versions` select it. Nothing compiles during the build.
- **PHP unpinned.** packages.sury.org keeps only the newest patch of each version, so a pinned patch fails the
  build once a newer one lands. The apt-get upgrade step at the end of the Dockerfile installs the newest patch
  on every release.
- **apt-get update retries once sury is a source.** packages.sury.org has no by-hash index files, and its CDN
  caches `Packages.gz` for up to an hour. Right after a publish, apt can get an old `Packages.gz` that does not
  match the new `Release`, and fails with "File has unexpected size". On 2026-11-29 this broke a release build
  22 minutes after a publish. `retry.sh` runs each later apt-get update up to 4 times, 5 minutes apart.
- **No extra PHP versions in sessions.** Sessions have no apt, and the image has no PHP headers to compile with.
  A version beyond 8.3 to 8.6 needs a change to the image.
- **An empty php.ini.** The Debian php.ini for the CLI is a production config. It hides deprecations and errors,
  and leaves `$_ENV` empty. With an empty file, PHP runs on its built-in defaults, which show both.
- **PHP `memory_limit` at 1G.** One PHP process can no longer fill the pod's memory on its own. Sessions raise it
  per command only. `COMPOSER_MEMORY_LIMIT` is 1G too, because Composer raises its own limit to 1.5G otherwise.
- **Xdebug and PCOV installed, not loaded.** Loaded, each slows every PHP command and adds memory. A session loads
  one with `php -d` for a coverage run.
- **One pinned Composer for all PHP versions.** The PHP packages ship no Composer. The image installs one pinned
  phar, which runs on the PHP that mise selects.
- **Lint tools in the image.** Sessions installed shellcheck, shfmt, actionlint, hadolint and yamllint by hand,
  again and again. These run the same checks as the org's shell and yaml CI jobs before a push.
- **Renovate on the image's Node.** Renovate runs only on the Node majors its engines field names. Its wrappers in
  `/usr/local/bin` call `/opt/nvm/current/bin/node`, so a Node that a session installs with nvm does not reach it.
- **build-essential.** Without a C compiler, `go test -race` fails, and the org's go-ci and Makefile template
  run tests with `-race`.
- **No act.** The pod has no Docker daemon. The pod variant of the git-commit skill reads GitHub Actions results
  instead.
- **Plugins pinned, updated by Renovate.** Nothing updates on its own while the pod runs.
- **The exporter in Go, not a script.** It follows the org's Go conventions and CI, and needs no interpreter at
  runtime.
- **Every build download retries.** `/root/.curlrc` makes each curl in the build retry 4 times, 10 seconds
  apart, on any error. On 2026-12-01 a GitHub release download returned HTTP 618 once and failed the arm64
  build. The same URL worked seconds later. Plain `--retry` skips such codes, so the file adds
  `--retry-all-errors`. Install scripts piped to bash read the file too. The final image keeps it, and only
  root reads it.

## CI and release

| Workflow | When | Does |
|---|---|---|
| `ci.yaml` | PRs | gha go-ci for the exporter (which also checks the Renovate config), gha shell and yaml checks, and a native build of each architecture followed by `test/smoke.sh` |
| `race.yaml` | weekly on main | go-ci race tests |
| `warm-cache.yaml` | weekly on main | go-ci cache warming |
| `build-push.yaml` | main | `docker-build-release-multiarch.yaml@v2`, then `deploy-gitops.yaml@v2` into the GitOps repo |
| `renovate.yaml` | nightly | gha's Renovate caller |

The build runs natively per architecture, because the apt and Playwright installs are slow and fragile under
QEMU. The smoke test asserts that every tool answers with the exact pinned version, from the expected path.
Required checks: `go / go`, `shell`, `yaml`, `build-amd64`, `build-arm64`.
