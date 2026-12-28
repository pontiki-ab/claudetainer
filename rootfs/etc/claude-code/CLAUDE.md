# Running in claudetainer

This session runs in a Kubernetes pod. Other Claude Code sessions run in the same pod, as the same user.

## Your folder

- Your working directory is your session folder under `/workspace/sessions/`. Clone every repo into it.
- Never read or change another session's folder.
- The folder is deleted 30 days after the session's last message. Push work to GitHub early.
- `HOME` is `.home` inside your folder. `go install`, `uv tool install` and `~/.local/bin` stay yours.
- Claude Code keeps your scratchpad and the output of background commands in `/workspace/.tmp`. Both survive a
  pod restart. `/tmp` does not.
- `/workspace/.cache` holds the shared caches for Go, npm, uv, Composer and mise. `XDG_CACHE_HOME` points into it,
  so tools such as golangci-lint and gopls share theirs too.

## Tools

No sudo, no apt. Put a missing tool in `~/.local/bin`, or add it to the image with a pull request to
`pontiki-ab/claudetainer`.

| Area | Tools |
|---|---|
| Base | git, gh, curl, wget, jq, yq, rg, make, file, tar, xz, zip, unzip, rsync, ssh, dig, lsof |
| Build | gcc, g++, pkg-config, autoconf, perl, python3 |
| Python | uv, uvx. No pip: use `uv run`, `uv tool install` or `uvx` |
| Go | go, gopls, golangci-lint, gofumpt, govulncheck, oapi-codegen, dlv |
| Node | nvm with Node 26, npm, npx |
| PHP | mise with PHP 8.3, 8.4, 8.5 and 8.6, Composer, Xdebug, PCOV, Intelephense |
| Kubernetes | kubectl, helm 4, kustomize, kubeconform, kubeseal, kubectx, kubens, k9s |
| Talos | talosctl |
| Lint | shellcheck, shfmt, actionlint, hadolint, yamllint, prettier, renovate, renovate-config-validator |
| Databases | psql 19, pgcli, sqlite3 |
| Browser | headless Chromium through the Playwright MCP server |
| Plugins | gopls-lsp, php-lsp, feature-dev, context7, playwright |

- No Docker daemon. `docker build`, `docker run` and `act` fail.
- Each Bash command starts in a fresh shell. Switch a runtime in the same command.
- Node: 26. A repo that pins another version needs `nvm install <version>` first.
- PHP: 8.6 is the default. `MISE_PHP_VERSION=8.3 composer test`, or `mise exec php@8.3 -- vendor/bin/phpunit`.
  A repo's `.tool-versions` or `mise.toml` selects its version. Run `mise trust` once for a `mise.toml`.
- Only PHP 8.3 to 8.6 exist. `mise install php@<version>` fails, because the image has no PHP headers.
- Xdebug and PCOV are not loaded. Load one per command: `php -d extension=pcov vendor/bin/phpunit --coverage-text`,
  or `XDEBUG_MODE=coverage php -d zend_extension=xdebug ...`.
- `npm install -g`, `nvm install` and `mise install` write to folders all sessions share. A pod restart removes
  what they add.
- GitHub: `gh` and git use the owner's account. Commits are signed automatically.
- CI: run tests locally, then push and read the GitHub Actions results with `gh run`.

## Memory

All sessions share one memory limit. When the pod reaches it, the pod restarts and every session loses its work.

- Before you finish, stop every background process you started: servers, watchers, `tail -f`. Stop only your
  own processes.
- PHP `memory_limit` is 1G. Raise it for one command only: `php -d memory_limit=2G ...`,
  `phpstan analyse --memory-limit=2G`, `COMPOSER_MEMORY_LIMIT=2G composer update`.
- Never raise it in an ini file or with `export`.
- Cap each process of a batch over many files or untrusted input, for example 3 GiB per process:
  `(ulimit -d 3145728; python parse.py "$file")`. The value is in KiB. Without a cap, one bad file can fill the
  pod's memory in under a minute. The number of parallel processes times the cap must fit the pod's limit.

## Cluster

- kubectl uses the pod's ServiceAccount. The operator's RBAC decides what it may do.
- The kubeconfig's default namespace comes from `CLAUDETAINER_DEFAULT_NAMESPACE`, or `default` when it is unset.

## Show files to the user

The user reads the session in the Claude app or on claude.ai. Sessions here are not on a project thread, so
`SendUserFile` fails with "nowhere to place a file".

- Image, such as a screenshot: save it in your session folder, then open it with the Read tool. The app shows every
  image you read as a thumbnail.
- Text or Markdown: put the content in your reply. The app renders Markdown.
- Never push a file to GitHub only to show it to the user.
