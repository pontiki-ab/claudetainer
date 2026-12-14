# syntax=docker/dockerfile:1@sha256:572cebbc2b15e6f84c077742952674889cb63cd5e9b80abdffcbe587b6f19183

# Global scope. Redeclare each ARG bare above the RUN that uses it, so a bump rebuilds from there down.
# renovate: datasource=npm depName=@anthropic-ai/claude-code
ARG CLAUDE_VERSION=2.1.346
# renovate: datasource=git-refs depName=https://github.com/anthropics/claude-plugins-official branch=main
ARG CLAUDE_PLUGINS_REF=c976f697a0dd0ea98e9836908c6954f490674239
# renovate: datasource=npm depName=@playwright/mcp
ARG PLAYWRIGHT_MCP_VERSION=0.0.87
# renovate: datasource=github-releases depName=kubernetes/kubernetes
ARG KUBECTL_VERSION=v1.37.4
# renovate: datasource=github-releases depName=helm/helm
ARG HELM_VERSION=v4.3.3
# renovate: datasource=github-releases depName=derailed/k9s
ARG K9S_VERSION=v0.60.0
# renovate: datasource=github-releases depName=kubernetes-sigs/kustomize
ARG KUSTOMIZE_VERSION=v5.8.3
# renovate: datasource=github-releases depName=ahmetb/kubectx
ARG KUBECTX_VERSION=v0.11.0
# renovate: datasource=github-releases depName=yannh/kubeconform
ARG KUBECONFORM_VERSION=v0.8.0
# renovate: datasource=github-releases depName=bitnami-labs/sealed-secrets
ARG KUBESEAL_VERSION=v0.41.2
# renovate: datasource=github-releases depName=mikefarah/yq
ARG YQ_VERSION=v4.55.1
# renovate: datasource=github-releases depName=siderolabs/talos
ARG TALOSCTL_VERSION=v1.14.8
# renovate: datasource=github-releases depName=golangci/golangci-lint
ARG GOLANGCI_LINT_VERSION=2.16.0
# renovate: datasource=github-tags depName=golang/go versioning=regex:^go(?<major>\d+)\.(?<minor>\d+)(\.(?<patch>\d+))?$
ARG GO_VERSION=go1.27.5
# renovate: datasource=go depName=golang.org/x/tools/gopls
ARG GOPLS_VERSION=v0.25.0
# renovate: datasource=go depName=github.com/oapi-codegen/oapi-codegen/v2
ARG OAPI_CODEGEN_VERSION=v2.9.0
# renovate: datasource=go depName=mvdan.cc/gofumpt
ARG GOFUMPT_VERSION=v0.12.0
# renovate: datasource=go depName=golang.org/x/vuln
ARG GOVULNCHECK_VERSION=v1.11.0
# renovate: datasource=github-releases depName=nvm-sh/nvm
ARG NVM_VERSION=v0.42.0
# renovate: datasource=github-tags depName=nodejs/node
ARG NODE24_VERSION=v24.24.0
# renovate: datasource=github-tags depName=nodejs/node
ARG NODE26_VERSION=v26.15.0
# renovate: datasource=npm depName=npm
ARG NPM_VERSION=11.21.3
# renovate: datasource=pypi depName=pgcli
ARG PGCLI_VERSION=4.7.1
# renovate: datasource=docker depName=postgres
ARG PG_MAJOR=19
# renovate: datasource=github-releases depName=jdx/mise
ARG MISE_VERSION=v2026.12.7
# renovate: datasource=github-releases depName=composer/composer
ARG COMPOSER_VERSION=2.11.4
# renovate: datasource=npm depName=intelephense
ARG INTELEPHENSE_VERSION=1.18.5
# renovate: datasource=github-releases depName=koalaman/shellcheck
ARG SHELLCHECK_VERSION=v0.12.0
# renovate: datasource=github-releases depName=mvdan/sh
ARG SHFMT_VERSION=v3.15.0
# renovate: datasource=github-releases depName=rhysd/actionlint
ARG ACTIONLINT_VERSION=v1.7.12
# renovate: datasource=github-releases depName=hadolint/hadolint
ARG HADOLINT_VERSION=v2.16.1
# renovate: datasource=pypi depName=yamllint
ARG YAMLLINT_VERSION=1.38.0
# renovate: datasource=npm depName=renovate
ARG RENOVATE_VERSION=45.32.5
# renovate: datasource=npm depName=prettier
ARG PRETTIER_VERSION=3.10.3
# renovate: datasource=github-releases depName=go-delve/delve
ARG DELVE_VERSION=v1.27.2

# Cross-compiles on the build machine's architecture, so this stage needs no emulation.
FROM --platform=$BUILDPLATFORM golang:1.27-alpine@sha256:116c17d8c68fa18fe4d06e6701246279c4640780f2b45d91282fa33b3bc8e3b1 AS exporter
ARG TARGETOS
ARG TARGETARCH
WORKDIR /src
COPY go.mod go.sum ./
RUN go mod download
COPY cmd/ cmd/
RUN CGO_ENABLED=0 GOOS=${TARGETOS} GOARCH=${TARGETARCH} go build -trimpath -ldflags='-s -w' -o /login-exporter ./cmd/login-exporter

FROM docker/sandbox-templates:claude-code-minimal-0.10.0@sha256:e82cbbef8a57af6574d4053b4c6f4ba4441ae22e478f94fa26def54f10958bba AS base

ARG TARGETARCH
# The build stages run as root. The final stage switches to agent at its end.
# hadolint ignore=DL3002
USER 0
SHELL ["/bin/bash", "-o", "pipefail", "-c"]
# GitHub release downloads fail now and then with an unknown HTTP code such as 618. Plain --retry skips those.
RUN printf '%s\n' 'retry = 4' 'retry-delay = 10' 'retry-all-errors' > /root/.curlrc
ENV DEBIAN_FRONTEND=noninteractive

# The sandbox template is built for one agent per container. Every session here shares one pod, so drop
# its passwordless sudo, the env file every shell sources, the global npm prefix and its unpinned Claude.
# sudo refuses its own removal while root has no password, which is normal in an image.
RUN SUDO_FORCE_REMOVE=yes apt-get purge -y sudo \
    && rm -rf /etc/sudoers.d /etc/sandbox-persistent.sh /etc/profile.d/sandbox-persistent.sh \
      /usr/local/share/npm-global /home/agent/.local/bin/claude /home/agent/.local/share/claude \
      /home/agent/.claude /home/agent/.claude.json /home/agent/.docker \
    && gpasswd -d agent docker \
    && sed -i '/Docker Sandbox/,/^export BASH_ENV/d' /etc/bash.bashrc

ARG PG_MAJOR
RUN apt-get update && apt-get install -y --no-install-recommends \
      build-essential file gnupg perl pkg-config python3 sqlite3 wget zip autoconf \
    && install -m 0755 -d /etc/apt/keyrings \
    && curl -fsSL https://www.postgresql.org/media/keys/ACCC4CF8.asc -o /etc/apt/keyrings/postgresql.asc \
    && echo "deb [arch=${TARGETARCH} signed-by=/etc/apt/keyrings/postgresql.asc] https://apt.postgresql.org/pub/repos/apt $(sed -n "s/^VERSION_CODENAME=//p" /etc/os-release)-pgdg main" \
      > /etc/apt/sources.list.d/pgdg.list \
    && apt-get update \
    && apt-get install -y --no-install-recommends "postgresql-client-${PG_MAJOR}" libpq-dev \
    && rm -rf /var/lib/apt/lists/*

ENV MISE_DATA_DIR=/opt/mise \
    MISE_CACHE_DIR=/workspace/.cache/mise

ARG MISE_VERSION
RUN case "${TARGETARCH}" in amd64) mise_arch=x64 ;; *) mise_arch="${TARGETARCH}" ;; esac \
    && curl -fsSL -o /usr/local/bin/mise "https://github.com/jdx/mise/releases/download/${MISE_VERSION}/mise-${MISE_VERSION}-linux-${mise_arch}" \
    && curl -fsSL "https://github.com/jdx/mise/releases/download/${MISE_VERSION}/SHASUMS256.txt" \
      | sed -n "s|  \./mise-${MISE_VERSION}-linux-${mise_arch}\$|  /usr/local/bin/mise|p" | sha256sum -c - \
    && chmod 0755 /usr/local/bin/mise

FROM base
ARG TARGETARCH
SHELL ["/bin/bash", "-o", "pipefail", "-c"]

# kubectx ships x86_64 where the rest ship amd64.
ARG KUBECTL_VERSION
ARG HELM_VERSION
ARG K9S_VERSION
ARG KUSTOMIZE_VERSION
ARG KUBECTX_VERSION
ARG KUBECONFORM_VERSION
ARG KUBESEAL_VERSION
ARG YQ_VERSION
ARG TALOSCTL_VERSION
ARG GOLANGCI_LINT_VERSION
ARG GO_VERSION
ARG SHELLCHECK_VERSION
ARG SHFMT_VERSION
ARG ACTIONLINT_VERSION
ARG HADOLINT_VERSION
ARG DELVE_VERSION
RUN set -eux; \
    case "${TARGETARCH}" in \
      amd64) alt_arch=x86_64 ;; \
      arm64) alt_arch=arm64 ;; \
      *) echo "unsupported TARGETARCH: ${TARGETARCH}" >&2; exit 1 ;; \
    esac; \
    curl -fsSL -o /usr/local/bin/kubectl "https://dl.k8s.io/release/${KUBECTL_VERSION}/bin/linux/${TARGETARCH}/kubectl"; \
    curl -fsSL -o /usr/local/bin/yq "https://github.com/mikefarah/yq/releases/download/${YQ_VERSION}/yq_linux_${TARGETARCH}"; \
    curl -fsSL -o /usr/local/bin/talosctl "https://github.com/siderolabs/talos/releases/download/${TALOSCTL_VERSION}/talosctl-linux-${TARGETARCH}"; \
    chmod 0755 /usr/local/bin/kubectl /usr/local/bin/yq /usr/local/bin/talosctl; \
    curl -fsSL "https://get.helm.sh/helm-${HELM_VERSION}-linux-${TARGETARCH}.tar.gz" | tar -xz -C /tmp "linux-${TARGETARCH}/helm"; \
    install -m 0755 "/tmp/linux-${TARGETARCH}/helm" /usr/local/bin/helm; \
    curl -fsSL "https://github.com/derailed/k9s/releases/download/${K9S_VERSION}/k9s_Linux_${TARGETARCH}.tar.gz" | tar -xz -C /tmp k9s; \
    curl -fsSL "https://github.com/kubernetes-sigs/kustomize/releases/download/kustomize%2F${KUSTOMIZE_VERSION}/kustomize_${KUSTOMIZE_VERSION}_linux_${TARGETARCH}.tar.gz" | tar -xz -C /tmp kustomize; \
    curl -fsSL "https://github.com/yannh/kubeconform/releases/download/${KUBECONFORM_VERSION}/kubeconform-linux-${TARGETARCH}.tar.gz" | tar -xz -C /tmp kubeconform; \
    curl -fsSL "https://github.com/bitnami-labs/sealed-secrets/releases/download/${KUBESEAL_VERSION}/kubeseal-${KUBESEAL_VERSION#v}-linux-${TARGETARCH}.tar.gz" | tar -xz -C /tmp kubeseal; \
    curl -fsSL "https://github.com/ahmetb/kubectx/releases/download/${KUBECTX_VERSION}/kubectx_${KUBECTX_VERSION}_linux_${alt_arch}.tar.gz" | tar -xz -C /tmp kubectx; \
    curl -fsSL "https://github.com/ahmetb/kubectx/releases/download/${KUBECTX_VERSION}/kubens_${KUBECTX_VERSION}_linux_${alt_arch}.tar.gz" | tar -xz -C /tmp kubens; \
    install -m 0755 /tmp/k9s /tmp/kustomize /tmp/kubeconform /tmp/kubeseal /tmp/kubectx /tmp/kubens /usr/local/bin/; \
    curl -fsSL "https://github.com/golangci/golangci-lint/releases/download/v${GOLANGCI_LINT_VERSION}/golangci-lint-${GOLANGCI_LINT_VERSION}-linux-${TARGETARCH}.tar.gz" \
      | tar -xz -C /tmp "golangci-lint-${GOLANGCI_LINT_VERSION}-linux-${TARGETARCH}/golangci-lint"; \
    install -m 0755 "/tmp/golangci-lint-${GOLANGCI_LINT_VERSION}-linux-${TARGETARCH}/golangci-lint" /usr/local/bin/golangci-lint; \
    curl -fsSL "https://go.dev/dl/${GO_VERSION}.linux-${TARGETARCH}.tar.gz" | tar -xz -C /usr/local; \
    case "${TARGETARCH}" in amd64) gnu_arch=x86_64 ;; arm64) gnu_arch=aarch64 ;; esac; \
    curl -fsSL "https://github.com/koalaman/shellcheck/releases/download/${SHELLCHECK_VERSION}/shellcheck-${SHELLCHECK_VERSION}.linux.${gnu_arch}.tar.xz" \
      | tar -xJ -C /tmp "shellcheck-${SHELLCHECK_VERSION}/shellcheck"; \
    install -m 0755 "/tmp/shellcheck-${SHELLCHECK_VERSION}/shellcheck" /usr/local/bin/shellcheck; \
    curl -fsSL -o /usr/local/bin/shfmt "https://github.com/mvdan/sh/releases/download/${SHFMT_VERSION}/shfmt_${SHFMT_VERSION}_linux_${TARGETARCH}"; \
    curl -fsSL -o /usr/local/bin/hadolint "https://github.com/hadolint/hadolint/releases/download/${HADOLINT_VERSION}/hadolint-linux-${alt_arch}"; \
    chmod 0755 /usr/local/bin/shfmt /usr/local/bin/hadolint; \
    curl -fsSL "https://github.com/rhysd/actionlint/releases/download/${ACTIONLINT_VERSION}/actionlint_${ACTIONLINT_VERSION#v}_linux_${TARGETARCH}.tar.gz" | tar -xz -C /tmp actionlint; \
    curl -fsSL "https://github.com/go-delve/delve/releases/download/${DELVE_VERSION}/dlv_${DELVE_VERSION#v}_linux_${TARGETARCH}.tar.gz" | tar -xz -C /tmp dlv; \
    install -m 0755 /tmp/actionlint /tmp/dlv /usr/local/bin/; \
    rm -rf /tmp/*

ARG GOPLS_VERSION
ARG OAPI_CODEGEN_VERSION
ARG GOFUMPT_VERSION
ARG GOVULNCHECK_VERSION
RUN export PATH="/usr/local/go/bin:${PATH}" GOFLAGS=-trimpath GOBIN=/usr/local/bin GOPATH=/tmp/go GOCACHE=/tmp/go-build \
    && go install "golang.org/x/tools/gopls@${GOPLS_VERSION}" \
    && go install "github.com/oapi-codegen/oapi-codegen/v2/cmd/oapi-codegen@${OAPI_CODEGEN_VERSION}" \
    && go install "mvdan.cc/gofumpt@${GOFUMPT_VERSION}" \
    && go install "golang.org/x/vuln/cmd/govulncheck@${GOVULNCHECK_VERSION}" \
    && rm -rf /tmp/go /tmp/go-build

# The pod user owns /opt/nvm, so `npm install -g` and `nvm install` work. Those writes are shared by all
# sessions and vanish on restart. /opt/nvm/current is the default Node for processes that never load nvm.
# The npm that ships with each Node bundles an undici and a brace-expansion with fixable CVEs, so install a pinned npm.
ARG NVM_VERSION
ARG NODE24_VERSION
ARG NODE26_VERSION
ARG NPM_VERSION
ENV NVM_DIR=/opt/nvm
# hadolint ignore=SC1091
RUN mkdir -p "${NVM_DIR}" \
    && curl -fsSL "https://raw.githubusercontent.com/nvm-sh/nvm/${NVM_VERSION}/install.sh" | PROFILE=/dev/null bash \
    && unset NPM_CONFIG_PREFIX \
    && . "${NVM_DIR}/nvm.sh" \
    && nvm install "${NODE24_VERSION}" \
    && nvm exec "${NODE24_VERSION}" npm install -g --no-audit --no-fund "npm@${NPM_VERSION}" \
    && nvm install "${NODE26_VERSION}" \
    && nvm exec "${NODE26_VERSION}" npm install -g --no-audit --no-fund "npm@${NPM_VERSION}" \
    && nvm alias default "${NODE26_VERSION}" \
    && ln -s "versions/node/${NODE26_VERSION}" "${NVM_DIR}/current" \
    && nvm cache clear \
    && chown -R agent:agent "${NVM_DIR}"

# Every apt-get update from here on reads packages.sury.org and runs through retry.sh, so it comes before rootfs.
COPY --chmod=0755 rootfs/usr/local/lib/claudetainer/retry.sh /usr/local/lib/claudetainer/retry.sh

# packages.sury.org is the PHP repository of the Debian PHP maintainer. It keeps only the newest patch of each
# version, so the packages stay unpinned and the apt-get upgrade step below updates them.
# mise link makes each /usr/bin/phpX.Y the mise version X.Y, so MISE_PHP_VERSION and .tool-versions select it.
# An empty php.ini gives PHP's built-in defaults, and apt upgrades keep a php.ini that was changed.
# mise reshim makes shims only for tools a config or env names, and /etc/mise/config.toml arrives later with rootfs.
RUN curl -fsSL -o /tmp/debsuryorg-archive-keyring.deb https://packages.sury.org/debsuryorg-archive-keyring.deb \
    && dpkg -i /tmp/debsuryorg-archive-keyring.deb \
    && echo "deb [signed-by=/usr/share/keyrings/debsuryorg-archive-keyring.gpg] https://packages.sury.org/php/ $(sed -n "s/^VERSION_CODENAME=//p" /etc/os-release) main" \
      > /etc/apt/sources.list.d/php.list \
    && /usr/local/lib/claudetainer/retry.sh apt-get update \
    && set -- \
    && for v in 8.3 8.4 8.5 8.6; do \
      for e in cli bcmath bz2 curl dba gd gmp intl mbstring mysql pgsql readline soap sqlite3 xml zip xdebug pcov; do \
        set -- "$@" "php$v-$e"; \
      done; \
    done \
    && apt-get install -y --no-install-recommends "$@" \
    && for v in 8.3 8.4 8.5 8.6; do \
      truncate -s 0 "/etc/php/$v/cli/php.ini" \
      && mkdir -p "/opt/php/$v/bin" \
      && ln -s "/usr/bin/php$v" "/opt/php/$v/bin/php" \
      && MISE_CACHE_DIR=/tmp/mise mise link "php@$v" "/opt/php/$v" \
      || exit 1; \
    done \
    && phpdismod xdebug pcov \
    && MISE_CACHE_DIR=/tmp/mise MISE_PHP_VERSION=8.6 mise reshim \
    && rm -rf /var/lib/apt/lists/* /tmp/mise /tmp/debsuryorg-archive-keyring.deb \
    && chown -R agent:agent /opt/mise

ENV PATH=/opt/mise/shims:/opt/nvm/current/bin:/usr/local/go/bin:/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin

ARG COMPOSER_VERSION
RUN curl -fsSL -o /usr/local/bin/composer "https://getcomposer.org/download/${COMPOSER_VERSION}/composer.phar" \
    && curl -fsSL "https://getcomposer.org/download/${COMPOSER_VERSION}/composer.phar.sha256sum" \
      | sed 's|composer.phar$|/usr/local/bin/composer|' | sha256sum -c - \
    && chmod 0755 /usr/local/bin/composer

# Intelephense is the language server of the php-lsp plugin.
ARG INTELEPHENSE_VERSION
RUN npm install --prefix /opt/intelephense --no-audit --no-fund "intelephense@${INTELEPHENSE_VERSION}" \
    && ln -s /opt/intelephense/node_modules/.bin/intelephense /usr/local/bin/intelephense \
    && chmod -R a+rX /opt/intelephense \
    && rm -rf /root/.npm

# uv tools install under $HOME by default, which is per session here, so bake them at a shared path.
ARG PGCLI_VERSION
ARG YAMLLINT_VERSION
RUN export UV_TOOL_DIR=/opt/uv-tools UV_TOOL_BIN_DIR=/usr/local/bin \
    && uv tool install --no-cache --python /usr/bin/python3 "pgcli==${PGCLI_VERSION}" \
    && uv tool install --no-cache --python /usr/bin/python3 "yamllint==${YAMLLINT_VERSION}" \
    && chmod -R a+rX /opt/uv-tools

ARG PRETTIER_VERSION
RUN npm install --prefix /opt/prettier --no-audit --no-fund "prettier@${PRETTIER_VERSION}" \
    && ln -s /opt/prettier/node_modules/.bin/prettier /usr/local/bin/prettier \
    && chmod -R a+rX /opt/prettier \
    && rm -rf /root/.npm

# Renovate refuses any Node but 24, so its commands run on Node 24 whatever the session's default is.
ARG RENOVATE_VERSION
ARG NODE24_VERSION
RUN node24="${NVM_DIR}/versions/node/${NODE24_VERSION}/bin" \
    && PATH="${node24}:${PATH}" npm install --prefix /opt/renovate --no-audit --no-fund "renovate@${RENOVATE_VERSION}" \
    && for bin in renovate renovate-config-validator; do \
         printf '#!/bin/sh\nexec %s/node /opt/renovate/node_modules/.bin/%s "$@"\n' "${node24}" "${bin}" > "/usr/local/bin/${bin}"; \
         chmod 0755 "/usr/local/bin/${bin}"; \
       done \
    && chmod -R a+rX /opt/renovate \
    && rm -rf /root/.npm

# The browser comes from the MCP server's own playwright, so its revision always matches the server's.
ARG PLAYWRIGHT_MCP_VERSION
ENV PLAYWRIGHT_BROWSERS_PATH=/opt/ms-playwright
RUN npm install --prefix /opt/playwright-mcp --no-audit --no-fund "@playwright/mcp@${PLAYWRIGHT_MCP_VERSION}" \
    && ln -s /opt/playwright-mcp/node_modules/.bin/playwright-mcp /usr/local/bin/playwright-mcp \
    && /usr/local/lib/claudetainer/retry.sh node /opt/playwright-mcp/node_modules/playwright/cli.js install-deps chromium \
    && node /opt/playwright-mcp/node_modules/playwright/cli.js install chromium \
    && chmod -R a+rX /opt/playwright-mcp /opt/ms-playwright \
    && rm -rf /var/lib/apt/lists/* /root/.npm

# The marketplace is renamed because Claude Code reserves claude-plugins-official for the GitHub source.
# Only the five plugins the pod enables are kept. playwright runs the pinned server above, not @latest, and
# context7 reads its API key from a Secret file through a headersHelper, not from an environment variable.
ARG CLAUDE_PLUGINS_REF
RUN mkdir -p /opt/claudetainer-plugins \
    && curl -fsSL "https://codeload.github.com/anthropics/claude-plugins-official/tar.gz/${CLAUDE_PLUGINS_REF}" \
      | tar -xz -C /opt/claudetainer-plugins --strip-components=1 \
        "claude-plugins-official-${CLAUDE_PLUGINS_REF}/.claude-plugin" \
        "claude-plugins-official-${CLAUDE_PLUGINS_REF}/plugins/gopls-lsp" \
        "claude-plugins-official-${CLAUDE_PLUGINS_REF}/plugins/feature-dev" \
        "claude-plugins-official-${CLAUDE_PLUGINS_REF}/plugins/php-lsp" \
        "claude-plugins-official-${CLAUDE_PLUGINS_REF}/external_plugins/context7" \
        "claude-plugins-official-${CLAUDE_PLUGINS_REF}/external_plugins/playwright" \
    && m=/opt/claudetainer-plugins/.claude-plugin/marketplace.json \
    && jq '.name = "claudetainer-plugins" \
      | .plugins |= map(select(.name | IN("gopls-lsp", "php-lsp", "feature-dev", "context7", "playwright")))' "$m" > /tmp/m.json \
    && mv /tmp/m.json "$m" \
    && test "$(jq '.plugins | length' "$m")" = 5 \
    && p=/opt/claudetainer-plugins/external_plugins/playwright/.mcp.json \
    && jq '.playwright.command = "playwright-mcp" | .playwright.args = []' "$p" > /tmp/p.json \
    && mv /tmp/p.json "$p" \
    && c=/opt/claudetainer-plugins/external_plugins/context7/.mcp.json \
    && jq '.mcpServers.context7 |= (del(.headers) | .headersHelper = "/usr/local/lib/claudetainer/context7-headers.sh")' "$c" > /tmp/c.json \
    && mv /tmp/c.json "$c" \
    && chmod -R a+rX /opt/claudetainer-plugins

# Root-owned, so no session can replace the binary. The updater stays off through DISABLE_AUTOUPDATER.
ARG CLAUDE_VERSION
RUN HOME=/opt/claude sh -c "mkdir -p /opt/claude && curl -fsSL https://claude.ai/install.sh | bash -s ${CLAUDE_VERSION}" \
    && ln -s /opt/claude/.local/bin/claude /usr/local/bin/claude \
    && chmod -R a+rX /opt/claude \
    && claude --version

COPY rootfs/ /
COPY --from=exporter /login-exporter /usr/local/bin/login-exporter
RUN chmod 0755 /usr/local/bin/claudetainer-start /usr/local/bin/claudetainer-login /usr/local/bin/uvx /usr/local/lib/claudetainer/*.sh \
    && mkdir -p /workspace \
    && chown agent:agent /workspace /home/agent \
    && install -d -m 0700 -o agent -g agent /run/user/1000

# The release build sets OS_UPDATES_RUN to its run ID. The new value skips the layer cache for this step
# only, so every image gets current Ubuntu and PHP updates while the tool installs above stay cached.
ARG OS_UPDATES_RUN
RUN /usr/local/lib/claudetainer/retry.sh apt-get update && apt-get upgrade -y && rm -rf /var/lib/apt/lists/*

# Empty values override the base image's, which pointed at the removed shared files. The start script
# unsets them entirely before Claude starts.
# CLAUDE_CODE_TMPDIR keeps scratchpads and background-command output across restarts. Claude Code would put its
# sockets there too, but it prefers XDG_RUNTIME_DIR, which a restart empties like /tmp.
ENV LANG=C.UTF-8 \
    BASH_ENV= \
    CLAUDE_ENV_FILE= \
    NPM_CONFIG_PREFIX= \
    DISABLE_AUTOUPDATER=1 \
    CLAUDE_CONFIG_DIR=/home/agent/.claude \
    CLAUDE_CODE_TMPDIR=/workspace/.tmp \
    XDG_RUNTIME_DIR=/run/user/1000 \
    GH_CONFIG_DIR=/home/agent/.config/gh \
    GIT_CONFIG_GLOBAL=/home/agent/.gitconfig \
    GOMODCACHE=/workspace/.cache/go-mod \
    GOCACHE=/workspace/.cache/go-build \
    npm_config_cache=/workspace/.cache/npm \
    COMPOSER_CACHE_DIR=/workspace/.cache/composer \
    COMPOSER_MEMORY_LIMIT=1G \
    PHP_INI_SCAN_DIR=:/etc/php/claudetainer \
    UV_CACHE_DIR=/workspace/.cache/uv \
    XDG_CACHE_HOME=/workspace/.cache/xdg \
    PLAYWRIGHT_MCP_BROWSER=chromium \
    PLAYWRIGHT_MCP_HEADLESS=true \
    PLAYWRIGHT_MCP_NO_SANDBOX=true \
    PLAYWRIGHT_MCP_USER_DATA_DIR=/home/agent/.claude/playwright-profile

USER 1000
WORKDIR /workspace
ENTRYPOINT ["tini", "--"]
CMD ["claudetainer-start"]
