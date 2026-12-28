#!/usr/bin/env bash
# AgentOS Core on-prem profile — clean VM → working bot + Mini App.
#
#   curl -fsSL https://raw.githubusercontent.com/try-agent-os/agentos/main/install.sh -o install.sh
#   less install.sh                              # download first, read, then run it
#   bash install.sh --domain agent.example.com
#
# Do not pipe it into bash: a truncated download then runs half a script, and
# you never see what you ran with root rights.
#
# Non-interactive (a client install, CI, or a re-run) — every answer has a flag:
#
#   --token <bot-token>        @BotFather token. Prefer `read -rs TELEGRAM_BOT_TOKEN; export
#                              TELEGRAM_BOT_TOKEN` (keep it across sudo with -E) or the prompt, which
#                              does not echo: a value in argv shows in `ps` and stays in shell history.
#   --create-bot               No BotFather: the AgentOS manager bot creates YOUR bot. The script
#                              prints a t.me link (+ QR), you confirm in Telegram, and the new bot's
#                              token arrives sealed to a key this run generated — never in your hands,
#                              argv or logs. Asks "bot @x, created by @you — use it?" (--yes skips);
#                              --admin defaults to the account that created the bot. Needs python3.
#   --manager-url <url>        Base URL of the manager node for --create-bot (or $AGENTOS_MANAGER_URL).
#   --no-telegram              A node WITHOUT a Telegram bot (a release canary, a test contour; or
#                              AGENTOS_NO_TELEGRAM=1 in the environment). No token is asked for, .env
#                              gets an empty TELEGRAM_BOT_TOKEN= plus the marker AGENTOS_NO_TELEGRAM=1,
#                              and a later re-run or --upgrade on that .env stays in this mode without
#                              the flag. Node notifications (routines, alerts, notify) are NOT delivered
#                              anywhere and the Mini App stays closed, so automatic HTTPS is not turned
#                              on (an explicit --domain/--quick still is). Connect a bot later: re-run
#                              with --token or --create-bot — that leaves the mode and drops the marker.
#                              Refused together with --token / --create-bot / $TELEGRAM_BOT_TOKEN.
#                              Without this flag (or the marker) a missing token is still fatal.
#   --admin <id|username>      Auto-approved admin: a numeric Telegram id (123510069) or a Telegram
#                              username (vasily, or @vasily — the @ is optional). Comma-separate to
#                              name several, in any mix. Omit it entirely and the node is UNCLAIMED:
#                              the first person who DMs the bot becomes its admin — once, no time
#                              limit. (Else: prompt, or $TELEGRAM_ADMIN_USER_IDS.)
#   (no HTTPS flag)            On a FRESH install of the default instance: automatic. A host with its own
#                              public IP and free 80/443 gets <ip-with-dashes>.sslip.io via Caddy + real
#                              certs (no DNS record needed); anything else (NAT, a laptop, no certificate
#                              in ~2 min) gets a Cloudflare quick tunnel — a trial mode, the address
#                              changes when the tunnel restarts and live updates (SSE) do not stream
#                              through it (view only); if neither works, bot only. A re-run or
#                              a named instance (--user) keeps the old behaviour: bot only unless asked.
#                              Before all of that, when the installer knows an AgentOS names service
#                              ($AGENTOS_NAMES_URL + $AGENTOS_NAMES_PUBKEY) and has an invite, the node
#                              first takes an AgentOS name: <name>.<zone> through a tunnel relay, with
#                              its own certificate, on any network. Bare metal, default instance only.
#                              Any refusal (names, relay, quota, certificate) rolls it back and the
#                              ladder above runs as if it had never been tried; the install never fails.
#   --auto-https               The automatic choice above, also on a re-run or a named instance.
#   --agentos-name-invite <code>  The operator's invite for an AgentOS name (or $AGENTOS_NAME_INVITE;
#                              the env form keeps it out of `ps`). Never put on any command line here.
#   --name <slug>              The readable alias the operator set aside for that invite: the node is
#                              then <slug>.<zone>. An alias that is taken or not on the invite is a
#                              warning: the install goes on with the random name.
#   --no-agentos-name          Skip the AgentOS name: go straight to the ladder above.
#   --domain <host>            HTTPS via Caddy + real certs. Needs an A record → this host, 80+443 open.
#   --tunnel-token <token>     HTTPS via a named Cloudflare tunnel. No open ports needed. (Docker mode.)
#   --quick                    HTTPS via a throwaway trycloudflare hostname. Demo only. (Selects Docker
#                              mode unless --no-docker is given.)
#   --no-https                 Bot only. No Mini App button (the bot itself is fully functional).
#   --docker                   Run the node as a Docker container instead of the default systemd
#                              service. Required for --tunnel-token/--quick/--channel/--image, and for
#                              any host that is not x86_64 + apt. Implied by those flags.
#   --no-docker                The DEFAULT (bare-metal systemd unit, no Docker daemon) — still accepted
#                              so existing command lines keep working. Needs x86_64 + apt (Debian 12 /
#                              Ubuntu 24.04); --tunnel-token is not supported in this mode yet — use
#                              --domain, --quick or --no-https.
#   --dir <path>               Install root. Default /opt/<user>.
#   --user <name>              Unix service account to run the node as. Default agentos. Everything
#                              else keys off it, so a second instance on the same host is just a
#                              second --user: install root /opt/<user>, unit agentos-<user>.service,
#                              CLI /usr/local/bin/agentos-<user>. Pair it with --port. (systemd mode.)
#   --port <n>                 Loopback port for the node + Mini App origin. Default 8787. Two
#                              instances on one host need two ports. (systemd mode.)
#   --channel <name>           Release channel to resolve. Default stable. (Docker mode.)
#   --image <ref>              Pin an exact image (repo@sha256:...). Skips the channel. (Docker mode.)
#   --upgrade                  Re-running over an existing install? By default the installed version
#                              is KEPT (config is refreshed, the version is not moved) — moving it
#                              belongs to `agentos upgrade`, which backs up the database first and
#                              can roll back. Pass --upgrade to follow the channel; the version
#                              change is then performed BY that CLI, backup and all.
#   --scoped-sudo              Do NOT grant the service account root. By default the install gives it
#                              passwordless sudo over the whole host, because administering the box is
#                              the job; this narrows the grant to restart/status/journal on its own
#                              unit. Pick it when the node shares a host with something off-limits.
#   -y, --yes                  Never prompt; fail instead of asking.
#
# EXIT CODES: 0 — the node is running with the host authority above in place
# (the closing headline is exactly "AgentOS Node is running."). 3 — systemd mode
# only: the node is running, but its sudoers drop-in could NOT be installed (no
# visudo, a render visudo rejected, or an unwritable /etc/sudoers.d), so it has
# NO root; the closing banner says why and how to fix it. Anything else — the
# install failed.
#
# CONTOUR ACCESS — an instance gets ALL of its contour's access at install time,
# so nothing has to be handed to it by hand afterwards (secrets, gh/git to its
# repos, checkouts). Three flags declare it; all are systemd-mode and re-run safe:
#   --secrets <file>           Env-file (KEY=VALUE per line) of the contour's secrets. Its keys are merged
#                              into /opt/<user>/.env (0600) on install AND every re-run. Values are read
#                              from the FILE, never from argv — nothing lands in `ps`, a journal or a log.
#   --repo <url>               A contour repo to check out under the instance ($INSTALL_DIR/repos/<name>),
#                              cloned as the service account with the token below. Repeatable — pass the
#                              context-repo and every working repo (e.g. platform).
#   --gh-token-key <KEY>       Which key in the merged .env holds the GitHub token used for `gh auth
#                              setup-git` and the clones above. Default: GH_TOKEN, then GITHUB_TOKEN.
#   --secret-reader <user>     A host account that must keep READ access to this instance's
#                              operator-placed secrets ($INSTALL_DIR/secrets) across updates — e.g. a
#                              host-side monitor or backup job. Its ACL (traverse on the install root,
#                              rX on secrets/ + a default ACL so new drops inherit) is re-applied on
#                              install AND every re-run, and the grant is remembered in
#                              /var/lib/<service>/secret-readers (root-owned) so the auto-updater keeps
#                              it without the flag. Repeatable. systemd-mode only. Requires `acl`.
#   --usage-group <group>      Join this node to the shared usage-sampler store of contours on ONE
#                              subscription account: declares <group> in /var/lib/<service>/usage-group
#                              (root-owned), creates the system group and /var/lib/agentos-shared/
#                              usage-sampler (root:<group> 3770) and adds SupplementaryGroups=<group> in
#                              the unit's own drop-in. Re-applied by every `agentos upgrade`; remove the
#                              declaration file and upgrade to leave. systemd-mode only.
#   --mtproto install|remove   Manage the MTProto session worker of an EXISTING node (unit
#                              <service>-mtproto, keys in /etc/<service>/mtproto.env) and exit.
#                              `remove` logs every account out, then wipes the worker's state
#                              directory whatever the logout answered — run it BEFORE removing
#                              a node. systemd-mode only.
#
# TWO NODES ON ONE HOST: same install, twice, with a different --user/--port and
# its own .env — that is the whole story. Nothing is shared between instances
# except the machine: separate service account, separate install root (its $HOME,
# so separate ~/.ssh deploy key and ~/.claude state), separate data dir, separate
# unit, separate auto-update timer, separate CLI entry point. The default install
# is unchanged down to the last path — `agentos`, /opt/agentos, agentos.service —
# so an existing single-node box sees no rename.
#
# WHO IS ADMIN: an id is the durable form. A username is resolved to its numeric
# id on that person's first private message and the id is canonical from then on,
# because usernames are mutable and can be re-registered by someone else — so a
# username is a first-contact convenience, not an identity. With no admin
# configured at all the node is unclaimed and the first DM claims it, one shot
# and no time window: message the bot yourself as soon as this finishes.
#
# WHAT NEEDS HTTPS AND WHAT DOES NOT: the bot long-polls Telegram, so it works
# behind NAT with no domain, no certificate and no inbound port — that path is
# --no-https and it is a legitimate install. HTTPS buys exactly one thing:
# Telegram will only open a Mini App on a public https origin (grabla #7).
#
# NOTHING IS BUILT HERE. The default (bare metal) path resolves the release
# channel's stable.json, downloads the matching release tarball straight onto
# disk, and runs it under a systemd unit — there is no docker daemon to install
# first, which is also one less thing to race with a cloud VM's own first boot.
# --docker instead resolves the channel to an image digest, pulls it, and
# extracts the compose run profile the image carries. Either way: no git clone,
# no compiler, no toolchain on the target machine.
#
# Re-running is safe: in docker mode the .env is preserved (flags override
# individual keys); bare metal rewrites .env from the current flags, EXCEPT the
# admin pair, which is inherited in both modes when no --admin is passed (a
# forgotten flag must not strip the operator of their own admin rights). The data
# volume is untouched either way. To upgrade an existing install use `agentos upgrade`
# (both modes install this CLI onto PATH) — it backs up the data first.

set -euo pipefail

# ─── macOS (12418agmf0a) ────────────────────────────────────────────────────
#
# A Mac needs none of what follows this block: no apt, no systemd, no service
# account, no root, no Docker, no Homebrew. The node lives in ~/.agentos of the
# person who runs this and is kept up by launchd. This block fetches Node and
# the release tree; the rest (config, launch agents, health) is `macos-setup` of
# the CLI inside that tree (scripts/lib/macos.sh), so it always matches the
# release. bash 3.2 and BSD tools only: /bin/bash of macOS reads this.
if [ "${AGENTOS_OS_OVERRIDE:-$(uname -s)}" = Darwin ]; then
  mac_say()  { printf '\n==> %s\n' "$*"; }
  mac_ok()   { printf '    %s\n' "$*"; }
  mac_die()  { printf '\nERROR: %s\n' "$*" >&2; exit 1; }
  mac_help() {
    cat <<'HELP'
AgentOS on macOS (Apple silicon, macOS 13.5 or newer). No Docker, no root.

  curl -fsSL https://raw.githubusercontent.com/try-agent-os/agentos/main/install.sh -o install.sh
  bash install.sh

  --token <bot-token>     @BotFather token; better: export TELEGRAM_BOT_TOKEN, or
                          let the script ask (it does not echo the answer)
  --admin <id|username>   who is admin, comma-separated; without it the first
                          person who writes to the bot becomes the admin
  --no-telegram           a node without a bot
  --port <n>              loopback port, default 8787
  --dir <path>            install root, default ~/.agentos (no spaces)
  --version <vX.Y.Z>      this release instead of the latest one
  --upgrade               re-run over an existing install: move to that release
                          through `agentos upgrade` (snapshot, health gate)
  -y, --yes               never ask
HELP
  }
  mac_root="${AGENTOS_DIR:-$HOME/.agentos}"; mac_port="${AGENTOS_PORT:-}"
  mac_bot="${TELEGRAM_BOT_TOKEN:-}"; mac_admin=""; mac_nobot="${AGENTOS_NO_TELEGRAM:-}"
  mac_want=""; mac_yes=0; mac_upgrade=0
  while [ $# -gt 0 ]; do
    case "$1" in
      --token|--admin|--port|--dir|--version) [ -n "${2:-}" ] || mac_die "$1 needs a value" ;;
    esac
    case "$1" in
      --token)       mac_bot="$2"; shift 2 ;;
      --admin)       mac_admin="$2"; shift 2 ;;
      --port)        mac_port="$2"; shift 2 ;;
      --dir)         mac_root="$2"; shift 2 ;;
      --version)     mac_want="$2"; shift 2 ;;
      --no-telegram) mac_nobot=1; shift ;;
      --upgrade)     mac_upgrade=1; shift ;;
      --no-https|--no-docker) shift ;;   # what a Mac install is anyway
      -y|--yes)      mac_yes=1; shift ;;
      -h|--help)     mac_help; exit 0 ;;
      *) mac_die "$1 is not available on macOS — see: bash install.sh --help" ;;
    esac
  done

  # Everything that can refuse does so before anything is downloaded.
  [ "$(id -u)" != 0 ] || mac_die "run this as yourself, without sudo: the node lives in your account and needs no root"
  case "$mac_root" in /*) ;; *) mac_die "--dir must be an absolute path" ;; esac
  case "$mac_root" in *[!A-Za-z0-9/._-]*) mac_die "the install root may hold only letters, digits and / . _ - (got: $mac_root)" ;; esac
  mac_conf="$mac_root/.env"
  if [ -z "$mac_port" ]; then
    mac_port="$(awk -F= '$1 == "PORT" { p = $2 } END { print p }' "$mac_conf" 2>/dev/null || true)"
    mac_port="${mac_port:-8787}"
  fi
  case "$mac_port" in *[!0-9]*) mac_die "--port must be a number" ;; esac
  case "$mac_want" in ''|v[0-9]*.[0-9]*.[0-9]*) ;; *) mac_die "--version must look like v4.285.0" ;; esac
  if [ "$(sysctl -n hw.optional.arm64 2>/dev/null || echo 0)" = 1 ]; then
    mac_arch=arm64
  else
    case "$(uname -m)" in arm64) mac_arch=arm64 ;; x86_64) mac_arch=x64 ;; *) mac_die "unknown Mac architecture: $(uname -m)" ;; esac
  fi
  mac_os="$(sw_vers -productVersion)"
  if ! awk -v v="$mac_os" 'BEGIN { split(v, a, "."); exit !(a[1] > 13 || (a[1] == 13 && a[2] >= 5)) }'; then
    mac_die "macOS $mac_os is too old: the Node runtime of AgentOS needs macOS 13.5 or newer"
  fi
  if ! xcode-select -p >/dev/null 2>&1; then
    mac_die "git is missing. Install Apple's command line tools first (a window opens, about 5 minutes): xcode-select --install — then run this again"
  fi
  mkdir -p "$mac_root/bin" "$mac_root/versions"
  mac_free="$(df -Pk "$mac_root" | awk 'NR == 2 { print int($4 / 1024 / 1024) }')"
  [ "${mac_free:-0}" -ge 6 ] || mac_die "about 6 GB of free disk space is needed, ${mac_free:-0} GB is free"

  mac_have=""
  [ ! -L "$mac_root/current" ] || mac_have="$(basename "$(readlink "$mac_root/current")")"
  if [ -z "$mac_have" ] && nc -z 127.0.0.1 "$mac_port" >/dev/null 2>&1; then
    mac_die "port $mac_port is already in use on this Mac — pick another one: --port 8790"
  fi

  # The bot: a flag, the environment, an earlier install, or a question.
  if [ -z "$mac_bot" ] && [ "$mac_nobot" != 1 ] \
     && ! grep -qE '^(TELEGRAM_BOT_TOKEN=.|AGENTOS_NO_TELEGRAM=1$)' "$mac_conf" 2>/dev/null; then
    if [ "$mac_yes" = 1 ] || ! ( : < /dev/tty ) 2>/dev/null; then
      mac_die "a bot token is needed: export TELEGRAM_BOT_TOKEN, or pass --no-telegram for a node without a bot"
    fi
    printf '\nCreate a bot in Telegram with @BotFather (/newbot) and paste its token here.\nThe token is not shown while you paste. Token: ' > /dev/tty
    IFS= read -rs mac_bot < /dev/tty; printf '\n' > /dev/tty
    [ -n "$mac_bot" ] || mac_die "no token given"
    if [ -z "$mac_admin" ]; then
      printf 'Your Telegram username (or numeric id), who will be the admin.\nEmpty: the first person who writes to the bot. Admin: ' > /dev/tty
      IFS= read -r mac_admin < /dev/tty
    fi
  fi
  if [ -n "$mac_bot" ]; then
    grep -qE '^[0-9]+:[A-Za-z0-9_-]{20,}$' <<<"$mac_bot" || mac_die "that does not look like a bot token (123456789:AA...)"
    mac_nobot=""
  fi
  mac_ids=""; mac_names=""
  for mac_a in $(printf '%s' "$mac_admin" | tr ',' ' '); do
    mac_a="${mac_a#@}"
    case "$mac_a" in
      *[!A-Za-z0-9_]*) mac_die "--admin: '$mac_a' is neither an id nor a username" ;;
      *[!0-9]*) mac_names="${mac_names:+$mac_names,}$mac_a" ;;
      *)        mac_ids="${mac_ids:+$mac_ids,}$mac_a" ;;
    esac
  done

  mac_tmp="$(mktemp -d "$mac_root/.install.XXXXXX")"
  trap 'rm -rf "$mac_tmp"' EXIT
  mac_get() { curl -fL --retry 5 --retry-delay 3 "$@"; }
  mac_sum() { # mac_sum <file> <sha256>
    [ -n "$2" ] && [ "$(shasum -a 256 "$1" | cut -d' ' -f1)" = "$2" ] \
      || mac_die "checksum mismatch: $(basename "$1") — nothing was installed, run this again"
  }

  # jq ships with macOS 15; older systems get the pinned upstream binary.
  PATH="$mac_root/bin:$PATH"
  if ! command -v jq >/dev/null 2>&1; then
    mac_say "jq 1.7.1"
    case "$mac_arch" in
      arm64) mac_f=jq-macos-arm64; mac_s=0bbe619e663e0de2c550be2fe0d240d076799d6f8a652b70fa04aea8a8362e8a ;;
      *)     mac_f=jq-macos-amd64; mac_s=4155822bbf5ea90f5c79cf254665975eb4274d426d0709770c21774de5407443 ;;
    esac
    mac_get -sS -o "$mac_tmp/jq" "https://github.com/jqlang/jq/releases/download/jq-1.7.1/$mac_f"
    mac_sum "$mac_tmp/jq" "$mac_s"
    chmod 0755 "$mac_tmp/jq"; mv "$mac_tmp/jq" "$mac_root/bin/jq"
  fi

  mac_say "Release"
  mac_rel="${AGENTOS_RELEASES_URL:-https://github.com/try-agent-os/agentos/releases}"
  mac_key="darwin-$mac_arch"
  if [ -n "$mac_want" ]; then mac_url="$mac_rel/download/$mac_want/stable.json"; else mac_url="$mac_rel/latest/download/stable.json"; fi
  mac_get -sS -o "$mac_tmp/stable.json" "$mac_url" || mac_die "cannot read $mac_url"
  mac_tag="$(jq -r '.version // empty' "$mac_tmp/stable.json")"
  mac_node="$(jq -r '.node_version // empty' "$mac_tmp/stable.json")"
  mac_file="$(jq -r --arg k "$mac_key" '.tarballs[$k].tarball // empty' "$mac_tmp/stable.json")"
  mac_sha="$(jq -r --arg k "$mac_key" '.tarballs[$k].tarball_sha256 // empty' "$mac_tmp/stable.json")"
  [ -n "$mac_tag" ] && [ -n "$mac_node" ] || mac_die "the release manifest at $mac_url is not readable"
  # Same rule as on Linux (#106): a re-run refreshes the config and never moves
  # the version by itself; --upgrade hands the move to the CLI, below.
  mac_target="$mac_tag"
  if [ -n "$mac_have" ]; then
    mac_ok "installed: $mac_have, channel: $mac_tag"
    mac_tag="$mac_have"
  elif [ -z "$mac_file" ] || [ -z "$mac_sha" ]; then
    if [ "$mac_arch" = x64 ]; then
      mac_die "release $mac_tag has no build for Macs with an Intel processor; AgentOS runs natively on Apple silicon (M1 and newer)"
    fi
    mac_die "release $mac_tag has no macOS build ($mac_key) — try again after the next release"
  else
    mac_ok "$mac_tag ($mac_key)"
  fi

  if [ ! -x "$mac_root/node/bin/node" ]; then
    mac_say "Node $mac_node (nodejs.org)"
    mac_n="node-v$mac_node-darwin-$mac_arch.tar.gz"
    mac_get -sS -o "$mac_tmp/$mac_n" "https://nodejs.org/dist/v$mac_node/$mac_n"
    mac_get -sS -o "$mac_tmp/SHASUMS256.txt" "https://nodejs.org/dist/v$mac_node/SHASUMS256.txt"
    mac_sum "$mac_tmp/$mac_n" "$(awk -v f="$mac_n" '$2 == f { print $1 }' "$mac_tmp/SHASUMS256.txt")"
    mkdir "$mac_tmp/node"
    tar -xzf "$mac_tmp/$mac_n" -C "$mac_tmp/node" --strip-components 1
    rm -rf "$mac_root/node"; mv "$mac_tmp/node" "$mac_root/node"
  fi
  mac_ok "node $("$mac_root/node/bin/node" --version)"

  if [ ! -d "$mac_root/versions/$mac_tag" ]; then
    [ -n "$mac_file" ] && [ "$mac_tag" = "$mac_target" ] \
      || mac_die "the installed release $mac_tag is gone from $mac_root/versions — reinstall it with --version $mac_tag after removing $mac_root/current"
    mac_say "AgentOS $mac_tag (about 450 MB)"
    mac_get --progress-bar -o "$mac_tmp/$mac_file" "$mac_rel/download/$mac_tag/$mac_file"
    mac_sum "$mac_tmp/$mac_file" "$mac_sha"
    mac_ok "checksum verified, unpacking"
    mkdir "$mac_tmp/tree"
    # macOS has no zstd; Node has it built in.
    "$mac_root/node/bin/node" -e '
      const fs = require("fs"), zlib = require("zlib"), { pipeline } = require("stream");
      pipeline(fs.createReadStream(process.argv[1]), zlib.createZstdDecompress(), process.stdout,
        (e) => { if (e) { console.error(String(e)); process.exit(1); } });' "$mac_tmp/$mac_file" \
      | tar -xf - -C "$mac_tmp/tree" || mac_die "could not unpack $mac_file"
    [ -f "$mac_tmp/tree/profiles/lib/macos.sh" ] || mac_die "release $mac_tag predates the macOS installer — take a newer one"
    mv "$mac_tmp/tree" "$mac_root/versions/$mac_tag"
    ln -sfn "$mac_root/versions/$mac_tag" "$mac_root/current"
  fi

  if [ ! -x "$mac_root/node/bin/claude" ]; then
    mac_say "Claude Code CLI"
    PATH="$mac_root/node/bin:$PATH" "$mac_root/node/bin/node" "$mac_root/node/bin/npm" install -g \
      --no-fund --no-audit --loglevel=error --prefix "$mac_root/node" "@anthropic-ai/claude-code@2.1.354"
  fi
  mac_ok "claude $("$mac_root/node/bin/claude" --version 2>/dev/null || echo 'is installed, but did not start')"

  AGENTOS_DIR="$mac_root" AGENTOS_PORT="$mac_port" SETUP_BOT="$mac_bot" SETUP_NO_TELEGRAM="$mac_nobot" \
    SETUP_ADMIN_IDS="$mac_ids" SETUP_ADMIN_NAMES="$mac_names" PATH="$mac_root/node/bin:$PATH" \
    /bin/bash "$mac_root/current/profiles/agentos" macos-setup

  if [ -n "$mac_have" ] && [ "$mac_target" != "$mac_have" ]; then
    if [ "$mac_upgrade" = 1 ]; then
      "$mac_root/bin/agentos" upgrade --to "$mac_target"
    else
      mac_ok "the version was not moved; to take $mac_target: $mac_root/bin/agentos upgrade"
    fi
  fi

  # The CLI on PATH: a directory that is already there and writable, else the
  # full path in the lines below.
  mac_cli="$mac_root/bin/agentos"
  for mac_d in "$HOME/.local/bin" /opt/homebrew/bin /usr/local/bin; do
    case ":$PATH:" in *":$mac_d:"*) ;; *) continue ;; esac
    if [ -d "$mac_d" ] && [ -w "$mac_d" ] && { [ ! -e "$mac_d/agentos" ] || [ -L "$mac_d/agentos" ]; }; then
      ln -sfn "$mac_root/bin/agentos" "$mac_d/agentos"; mac_cli=agentos; break
    fi
  done
  printf '\nAgentOS Node is running.\n\n'
  if grep -qE '^TELEGRAM_BOT_TOKEN=.' "$mac_conf"; then
    printf '  Next     write /start to your bot in Telegram, then /login to connect Claude\n'
  else
    printf '  Bot      not connected (add one: bash install.sh --token <bot-token>)\n'
  fi
  printf '  Status   %s status\n  Logs     %s logs\n  Stop     %s stop\n  Remove   %s uninstall\n' "$mac_cli" "$mac_cli" "$mac_cli" "$mac_cli"
  printf '  Updates  install themselves. Stay logged in; on mains power the Mac is kept awake\n\n'
  exit 0
fi

IMAGE_REPO="${AGENTOS_IMAGE_REPO:-ghcr.io/try-agent-os/agentos-core}"
SERVICE_USER="${AGENTOS_USER:-agentos}"
# How much of the host the service account may reach through sudo. `full` is the
# default (see the sudoers section below); `--scoped-sudo` selects `selfmgmt`.
SUDO_SCOPE="${AGENTOS_SUDO_SCOPE:-full}"
# Empty → resolved from SERVICE_USER after args (/opt/<user>), so --user alone is
# enough to move the whole install. An explicit --dir/$AGENTOS_DIR still wins.
INSTALL_DIR="${AGENTOS_DIR:-}"
MTPROTO_ACTION=""                # --mtproto install|remove: manage the MTProto session worker, then exit
SERVICE_NAME=""                  # resolved after args: agentos | agentos-<user>
PORT="${AGENTOS_PORT:-8787}"
CHANNEL="${AGENTOS_CHANNEL:-stable}"
IMAGE_REF="${AGENTOS_IMAGE:-}"   # set → skip channel resolution, pin exactly this
# Did the OPERATOR name the image (env now, --image below)? A named version is a
# deliberate choice and outranks the "keep what is installed" rule; the channel
# moving on its own does not.
IMAGE_PINNED_BY_USER=0
[ -n "$IMAGE_REF" ] && IMAGE_PINNED_BY_USER=1
ALLOW_UPGRADE=0                  # re-run over an existing install: follow the channel? (#106)
# ─── contour access (secrets + repos) ───────────────────────────────────────
# An instance's contour — its secrets and its repos — is DECLARED here and laid
# down at install time, so a fresh node can gh/git to its own repos and read its
# own secrets with nothing added by hand afterwards. All read from files/env,
# never argv (secret hygiene): $SECRETS_FILE is a path, tokens live in .env.
SECRETS_FILE="${AGENTOS_SECRETS_FILE:-}"   # env-file whose keys merge into .env
CONTOUR_REPOS=()                            # --repo, repeatable: checkouts under the instance
if [ -n "${AGENTOS_CONTOUR_REPOS:-}" ]; then # space/comma list also accepted via env
  IFS=', ' read -r -a CONTOUR_REPOS <<< "${AGENTOS_CONTOUR_REPOS}"
fi
GH_TOKEN_KEY="${AGENTOS_GH_TOKEN_KEY:-}"    # which .env key holds the gh token (else GH_TOKEN/GITHUB_TOKEN)
SECRET_READERS=()                           # --secret-reader, repeatable: host accounts kept rx on $INSTALL_DIR/secrets across updates
if [ -n "${AGENTOS_SECRET_READERS:-}" ]; then # space/comma list also accepted via env
  IFS=', ' read -r -a SECRET_READERS <<< "${AGENTOS_SECRET_READERS}"
fi
USAGE_GROUP="${AGENTOS_USAGE_GROUP:-}"      # --usage-group: system group of the shared usage-sampler store (declared in /var/lib/<service>/usage-group)
COMPOSE_FILE="docker-compose.node.yml"
INSTALL_MODE=""                  # docker | systemd; empty → resolved after args (default: systemd)
# Prefix for the absolute HOST paths the auto-update channel writes OUTSIDE the
# install root — /etc/systemd/system (its units) and /var/lib/<service> (the
# root-owned outbox). Empty in production, and there is no flag or env var that
# fills it: the dry-run hook below sets it so the unit render, the policy
# migration and the signal-directory ownership are testable without root
# (scripts/tests/agentos-signals.test.sh).
HOST_PREFIX=""

BOT_TOKEN="${TELEGRAM_BOT_TOKEN:-}"
# --create-bot: the bot is created through a managed-bots MANAGER node instead
# of @BotFather (docs/plans/2026-09-23-managed-bot-onboarding.md §4.2).
# DEFAULT_MANAGER_URL is the public origin of the product's manager node; it is
# empty until that origin is published, and while it is empty the installer
# offers the BotFather path only — "create the bot for me" is offered by default
# exactly when a manager URL is known (flag, env, or this constant).
DEFAULT_MANAGER_URL=""
CREATE_BOT="${AGENTOS_CREATE_BOT:-0}"
# --no-telegram (12418aghg0x): a node with no bot at all. Opt-in only — a missing
# token without it is still fatal, so a forgotten secret never yields a silent
# node whose /healthz is green. Sticky through AGENTOS_NO_TELEGRAM=1 in .env
# (resolve_bot_token below), which only this mode writes.
NO_TELEGRAM="${AGENTOS_NO_TELEGRAM:-0}"
[ "$NO_TELEGRAM" = "1" ] || NO_TELEGRAM=0
MANAGER_URL="${AGENTOS_MANAGER_URL:-$DEFAULT_MANAGER_URL}"
CREATED_BOT_USERNAME=""   # filled by create_bot_via_manager
CLAIMER_ID=""             # the Telegram account that created the bot → --admin default
CLAIMER_USERNAME=""
# --admin's raw value: one comma list mixing numeric ids and usernames, split by
# parse_admin (below) into the two keys the core reads. Both env vars keep
# working as the defaults they are today; --admin replaces them wholesale.
ADMIN_INPUT="${TELEGRAM_ADMIN_USER_IDS:-}"
if [ -n "${TELEGRAM_ADMIN_USERNAMES:-}" ]; then
  ADMIN_INPUT="${ADMIN_INPUT:+${ADMIN_INPUT},}${TELEGRAM_ADMIN_USERNAMES}"
fi
ADMIN_IDS=""         # → TELEGRAM_ADMIN_USER_IDS  (all-digit values)
ADMIN_USERNAMES=""   # → TELEGRAM_ADMIN_USERNAMES (no leading @)
DOMAIN=""
TUNNEL_TOKEN=""
HTTPS_MODE=""        # caddy | cloudflared | quick | none | name (stage 0, below)
ASSUME_YES=0
# ─── the AgentOS name (stage 0 of automatic HTTPS, 12418agnq7h) ─────────────
# The names service this installer offers a name from: its base URL and its
# pinned Ed25519 key (the core settings names.url / names.pubkey). Both empty
# until the service is launched for the public — then they become the defaults
# here, like DEFAULT_MANAGER_URL. Empty = no stage 0, exactly the old ladder.
DEFAULT_NAMES_URL=""
DEFAULT_NAMES_PUBKEY=""
NAMES_URL="${AGENTOS_NAMES_URL:-$DEFAULT_NAMES_URL}"
NAMES_PUBKEY="${AGENTOS_NAMES_PUBKEY:-$DEFAULT_NAMES_PUBKEY}"
# The operator's invite. Registration is invite-only in the MVP (spec §5 p.1).
# Kept in the environment only: it reaches `ctl names register` through
# --invite-env, never through an argv another user could read in `ps`.
AGENTOS_NAME_INVITE="${AGENTOS_NAME_INVITE:-}"
NAME_ALIAS=""        # --name <slug>: the alias the invite sets aside (12418agjq3b)
NO_AGENTOS_NAME=0    # --no-agentos-name
# frpc, the tunnel client the core runs (names.frpcPath). Same frp release and
# checksums as the relay (scripts/release/node-relay/install-relay.sh): a bump
# is its own PR with the e2e (scripts/tests/e2e/subdomain-relay) re-run.
FRPC_VERSION="0.72.0"
FRPC_SHA256_amd64="daf719b32ca2778770bb92955e231a07414d754378b9af328aa2642862479804"
FRPC_SHA256_arm64="02180b857480302fd934e9ddbd50fe2f73229f99062f88756abc6de9df5e95cf"
FRPC_BIN="/usr/local/bin/frpc"

# ─── which hop the node may believe ─────────────────────────────────────────
#
# express's `trust proxy` is what makes req.ip / req.protocol / req.secure /
# req.hostname describe the CLIENT instead of the proxy, and the node keeps it
# OFF unless TRUST_PROXY names a hop (apps/api/src/app/trust-proxy.ts). This
# script is the only thing that knows which hop that is, because it is what put
# the proxy there — so it writes the value, and "no proxy" writes nothing.
#
# NOT `true`: that form believes X-Forwarded-For from any peer that can reach
# the port, which on a self-hosted node published past the firewall hands every
# client its own req.ip. Name the hop instead (task 12418agfrv3).
trust_proxy_setting() { # trust_proxy_setting <docker|systemd> — echoes the value for $HTTPS_MODE
  case "${HTTPS_MODE:-}" in
    # name: Caddy on this host's loopback ports behind the tunnel, as for caddy.
    caddy|cloudflared|quick|name)
      # Docker: the caddy / cloudflared / quick sidecar reaches the node over
      # the compose bridge, and the node's port is published on 127.0.0.1 only,
      # so the peers that can exist are that bridge's private addresses.
      # Bare metal (--domain only): Caddy is a unit on this same host proxying
      # to 127.0.0.1:$PORT, so the loopback is the whole of it.
      if [ "$1" = "docker" ]; then echo "uniquelocal"; else echo "loopback"; fi ;;
    # --no-https: no proxy, so no hop, so no header is believed.
    *) echo "" ;;
  esac
}

RED='\033[0;31m'; GREEN='\033[0;32m'; YELLOW='\033[0;33m'; CYAN='\033[0;36m'
BOLD='\033[1m'; DIM='\033[2m'; NC='\033[0m'

step()  { echo -e "\n${CYAN}${BOLD}▸${NC} ${BOLD}$*${NC}"; }
info()  { echo -e "  ${DIM}$*${NC}"; }
ok()    { echo -e "  ${GREEN}✓${NC} $*"; }
warn()  { echo -e "  ${YELLOW}!${NC} $*"; }
die()   { echo -e "\n${RED}✗ $*${NC}\n" >&2; exit 1; }

# ─── is this name safe for root to create and chown? ────────────────────────
#
# Every directory this script hands to the service account lives under
# $INSTALL_DIR, and $INSTALL_DIR belongs to that account — install_systemd
# chowns the whole tree to it on every re-run, and the core runs unconfined
# (agentos.service ships no systemd sandbox), so it can write anywhere its POSIX
# permissions reach. So for any such name the core may have got there
# first and left a symlink, and root's `mkdir -p`/`chmod`/`chown` all FOLLOW
# symlinks: aimed at /etc/systemd/system, the chown hands the service account
# every unit root runs.
#
# No string check reaches this. The paths are the product's own legitimate
# defaults; the attack is on what the name points AT.
#
# Three call sites share this rule (the two signal directories and the contour
# repos checkout), and the CLI carries the same function under the same name for
# its own copy of the signal directories. It is ONE function per file rather
# than one per caller because hand-copied parity between these two files has
# already produced two wrong comments and one unreachable helper.
#
# Returns 0 when <path> is free (the caller's mkdir is what creates it) or is a
# real directory. Never for a symlink, and never for anything else that exists.
plain_dir_ok() { # plain_dir_ok <path> <label> -> 0 when it is safe to create/chmod/chown
  # -L FIRST. A dangling symlink is -L true, -e false and -d false, so every
  # other test reads it as "not there yet" and goes on to mkdir — which fails
  # EEXIST over a link, and under `set -e` that took the whole install down
  # before this guard could say a word about it.
  if [ -L "$1" ]; then
    warn "refusing to touch the $2 ($1): it is a symlink, not a directory — nothing was created, chmod'ed or chowned. Move it aside and re-run"
    return 1
  fi
  [ ! -e "$1" ] && return 0        # free: the caller's mkdir is what creates it
  [ -d "$1" ] && return 0
  warn "refusing to touch the $2 ($1): it exists but is not a directory — nothing was created, chmod'ed or chowned"
  return 1
}

# ─── usage-group: the shared usage-sampler store's root-owned half ───────────
#
# Contours that share ONE subscription account can share one usage-sampler
# schedule, but only through a store every one of them can reach: os.tmpdir() is
# private under PrivateTmp=yes, so the core looks for the fixed root
# /var/lib/agentos-shared/usage-sampler (root:<group> 3770) and uses it when its
# process is a member of that root's group (12418aggu5w). The core never creates
# or repairs that root — it is root-owned, and THIS is the root path that lays it
# down (spec 2026-09-27-usage-sampler-shared-store §4, ClickUp 12418aggu5x).
#
# The decision is DECLARED, never inferred: one line, the group name, in
# /var/lib/<service>/usage-group, root:root 0644 in a root-owned directory —
# outside the install root the core can rewrite, because a process that could
# write it could join any group on the host. `install.sh --usage-group <g>`
# writes it; on an existing node a fleet admin does. install.sh AND both exits of
# `agentos upgrade` ("already at" and a healthy new release) run the reconcile:
#
#   1. the declaration and every component of its path are checked (no symlink,
#      root-owned, nobody else can write them); a bad one is REFUSED, never fixed;
#   2. the system group is created if missing, /var/lib/agentos-shared root:root
#      0755 and the usage root root:<g> 3770 if missing — an existing root is never
#      changed: one owned by ANOTHER group is an explicit refusal (one fixed root
#      cannot belong to two groups, so no chgrp), one with a wrong mode is refused;
#   3. only our own drop-in, <service>.service.d/50-usage-group.conf, carries
#      SupplementaryGroups=<g> (systemd adds such lists across drop-ins, so no
#      other setting of the unit is touched); daemon-reload only when it changed;
#   4. with the declaration gone, only that drop-in is removed — the root and the
#      group stay for the other members — and a membership granted some OTHER way
#      (/etc/group, primary group) is named, because removing the drop-in does not
#      revoke it.
#
# It NEVER restarts the unit: a process keeps the groups it started with, so a
# change is reported as "restart required" both when access is added and when
# it is removed, and the operator restarts each node (`agentos restart`).
#
# The function bodies below are identical in install.sh and scripts/agentos
# (install.sh arrives by curl, the CLI ships in the release); the suite
# scripts/tests/usage-group.test.sh fails the moment they drift.
# AGENTOS_USAGE_ROOT_UID is that suite's seam for "owned by root" (it runs
# without root); never set in production.
usage_group_root_uid() { printf '%s' "${AGENTOS_USAGE_ROOT_UID:-0}"; }

usage_group_name_ok() { # usage_group_name_ok <name> -> 0 for a plain system group name
  case "$1" in
    ''|*[!a-z0-9_-]*|[!a-z_]*) return 1 ;;
  esac
  [ "${#1}" -le 32 ]
}

usage_group_owner_ok() { # usage_group_owner_ok <uid> -> 0 when that uid is root (or the suite's stand-in)
  [ "$1" = 0 ] || [ "$1" = "$(usage_group_root_uid)" ]
}

usage_group_trusted_path() { # usage_group_trusted_path <path> <label> -> 0 when <path> and every parent are root-owned, real and not writable by others
  local p="$1" st uid mode
  while :; do
    if [ -L "$p" ]; then
      warn "usage-group: refusing ${2}: ${p} is a symlink — nothing was changed"
      return 1
    fi
    st="$(${SUDO:-} stat -c '%u %a' "$p" 2>/dev/null)" || { warn "usage-group: refusing ${2}: cannot stat ${p}"; return 1; }
    uid="${st%% *}"; mode="${st##* }"
    if ! usage_group_owner_ok "$uid"; then
      warn "usage-group: refusing ${2}: ${p} is owned by uid ${uid}, not root — nothing was changed"
      return 1
    fi
    # Writable by group/other is only tolerable on a sticky root-owned dir (/tmp).
    if [ $(( 8#$mode & 8#022 )) -ne 0 ] && [ $(( 8#$mode & 8#1000 )) -eq 0 ]; then
      warn "usage-group: refusing ${2}: ${p} is writable by others (mode ${mode}) — nothing was changed"
      return 1
    fi
    [ "$p" = / ] && return 0
    p="$(dirname "$p")"
  done
}

usage_group_read_declaration() { # usage_group_read_declaration <file> -> sets USAGE_GROUP_DECLARED; 1 when refused
  # A global, not stdout: the refusals below are warn lines the operator must
  # SEE, and a $(...) capture would swallow them.
  local f="$1" st uid mode body
  USAGE_GROUP_DECLARED=""
  usage_group_trusted_path "$(dirname "$f")" "the usage-group declaration" || return 1
  if [ -L "$f" ] || ! ${SUDO:-} test -f "$f"; then
    warn "usage-group: refusing the declaration ${f}: not a regular file — nothing was changed"
    return 1
  fi
  st="$(${SUDO:-} stat -c '%u %a' "$f" 2>/dev/null)" || { warn "usage-group: cannot stat ${f}"; return 1; }
  uid="${st%% *}"; mode="${st##* }"
  if ! usage_group_owner_ok "$uid" || [ $(( 8#$mode & 8#022 )) -ne 0 ]; then
    warn "usage-group: refusing the declaration ${f}: owned by uid ${uid}, mode ${mode} — it must be root-owned and writable by root alone"
    return 1
  fi
  # nofollow makes the -L check above binding; 256 bytes is plenty for one name.
  body="$(${SUDO:-} dd if="$f" iflag=nofollow bs=256 count=1 status=none 2>/dev/null)" \
    || { warn "usage-group: cannot read ${f} without following links"; return 1; }
  # Exactly one line: the name, optionally newline-terminated. $(...) strips the
  # trailing newlines, so any newline left inside means a second line.
  case "$body" in
    *$'\n'*) warn "usage-group: refusing the declaration ${f}: more than one line"; return 1 ;;
  esac
  if ! usage_group_name_ok "$body"; then
    warn "usage-group: refusing the declaration ${f}: '${body}' is not a group name ([a-z_][a-z0-9_-]*, at most 32)"
    return 1
  fi
  USAGE_GROUP_DECLARED="$body"
}

usage_group_dropin_body() { # usage_group_dropin_body <group>
  printf '%s\n' \
    "# Managed by agentos (usage-group reconcile, /var/lib/<service>/usage-group)." \
    "# Edits are overwritten; remove the declaration and upgrade to drop it." \
    "[Service]" \
    "SupplementaryGroups=$1"
}

usage_group_foreign_membership() { # usage_group_foreign_membership <group> <account> -> warns when <account> is in <group> by other means
  local g="$1" acct="$2" ent members pgid
  ent="$(getent group "$g" 2>/dev/null)" || return 0
  members=",$(printf '%s' "$ent" | cut -d: -f4),"
  case "$members" in
    *",${acct},"*) warn "usage-group: ${acct} is still listed in group ${g} (/etc/group) — removing the drop-in does NOT revoke that; drop it with \`gpasswd -d ${acct} ${g}\` if access must end" ;;
  esac
  pgid="$(getent passwd "$acct" 2>/dev/null | cut -d: -f4)"
  if [ -n "$pgid" ] && [ "$pgid" = "$(printf '%s' "$ent" | cut -d: -f3)" ]; then
    warn "usage-group: ${g} is ${acct}'s PRIMARY group — removing the drop-in does NOT revoke access"
  fi
  return 0
}

reconcile_usage_group() { # reconcile_usage_group <state-root> <units-dir> <service> <account> -> 0 done/nothing to do, 1 refused
  local state_root="$1" units="$2" svc="$3" acct="$4"
  local decl="${state_root}/${svc}/usage-group"
  local shared="${state_root}/agentos-shared" root="${state_root}/agentos-shared/usage-sampler"
  local ddir="${units}/${svc}.service.d" conf="${units}/${svc}.service.d/50-usage-group.conf"
  local g gid st uid rgid mode want have old tmp
  local marker="# Managed by agentos (usage-group reconcile"

  # ── no declaration: take back only what we put there ──
  if [ ! -e "$decl" ] && [ ! -L "$decl" ]; then
    [ -e "$conf" ] || [ -L "$conf" ] || return 0
    if [ -L "$conf" ] || ! ${SUDO:-} test -f "$conf" \
       || ! ${SUDO:-} grep -qF "$marker" "$conf" 2>/dev/null; then
      warn "usage-group: ${conf} is not the drop-in this reconcile writes — left in place"
      return 1
    fi
    old="$(${SUDO:-} sed -n '/^SupplementaryGroups=/{s///p;q;}' "$conf" 2>/dev/null)"
    ${SUDO:-} rm -f "$conf" || { warn "usage-group: could not remove ${conf}"; return 1; }
    ${SUDO:-} systemctl daemon-reload || warn "usage-group: daemon-reload failed; the change applies on next boot"
    ok "usage-group: declaration removed — dropped ${conf}; the shared root and group stay for the other members"
    [ -n "$old" ] && usage_group_foreign_membership "$old" "$acct"
    warn "usage-group: restart required — ${svc} keeps group ${old:-?} until \`systemctl restart ${svc}\`"
    return 0
  fi

  # ── 1. the declaration ──
  usage_group_read_declaration "$decl" || return 1
  g="$USAGE_GROUP_DECLARED"

  # ── 2. group, shared parent, usage root ──
  if ! getent group "$g" >/dev/null 2>&1; then
    ${SUDO:-} groupadd --system "$g" || { warn "usage-group: could not create system group ${g}"; return 1; }
    ok "usage-group: created system group ${g}"
  fi
  gid="$(getent group "$g" 2>/dev/null | cut -d: -f3)"
  [ -n "$gid" ] || { warn "usage-group: group ${g} has no gid"; return 1; }

  usage_group_trusted_path "$state_root" "the shared usage root's parent" || return 1
  if [ -L "$shared" ]; then
    warn "usage-group: refusing ${shared}: it is a symlink — nothing was changed"
    return 1
  elif [ -e "$shared" ]; then
    ${SUDO:-} test -d "$shared" || { warn "usage-group: refusing ${shared}: not a directory"; return 1; }
    usage_group_trusted_path "$shared" "the shared directory" || return 1
  else
    ${SUDO:-} mkdir -m 0755 "$shared" || { warn "usage-group: could not create ${shared}"; return 1; }
    ${SUDO:-} chown root:root "$shared" 2>/dev/null || true
  fi

  if [ -L "$root" ]; then
    warn "usage-group: refusing ${root}: it is a symlink — nothing was changed"
    return 1
  elif [ -e "$root" ]; then
    ${SUDO:-} test -d "$root" || { warn "usage-group: refusing ${root}: not a directory"; return 1; }
    st="$(${SUDO:-} stat -c '%u %g %a' "$root" 2>/dev/null)" || { warn "usage-group: cannot stat ${root}"; return 1; }
    uid="${st%% *}"; rgid="$(printf '%s' "$st" | cut -d' ' -f2)"; mode="${st##* }"
    if ! usage_group_owner_ok "$uid"; then
      warn "usage-group: refusing ${root}: owned by uid ${uid}, not root — nothing was changed"
      return 1
    fi
    if [ "$rgid" != "$gid" ]; then
      warn "usage-group: REFUSED — ${root} belongs to gid ${rgid}, but this node declares ${g} (gid ${gid}). One fixed root cannot belong to two groups; nothing was chgrp'ed. Declare the root's group or leave this node out"
      return 1
    fi
    if [ "$mode" != 3770 ]; then
      warn "usage-group: refusing ${root}: mode ${mode}, expected 3770 — not repaired; the core will not trust it either"
      return 1
    fi
  else
    # 0700 first, group and mode after: never a moment with the wrong group on an open dir.
    ${SUDO:-} mkdir -m 0700 "$root" || { warn "usage-group: could not create ${root}"; return 1; }
    ${SUDO:-} chown "root:${g}" "$root" || { warn "usage-group: could not hand ${root} to group ${g}"; return 1; }
    ${SUDO:-} chmod 3770 "$root" || { warn "usage-group: could not set mode 3770 on ${root}"; return 1; }
    ok "usage-group: created ${root} root:${g} 3770"
  fi

  # ── 3. our drop-in ──
  if [ -L "$ddir" ] || { [ -e "$ddir" ] && ! ${SUDO:-} test -d "$ddir"; }; then
    warn "usage-group: refusing ${ddir}: not a plain directory — nothing was changed"
    return 1
  fi
  if [ -L "$conf" ] || { [ -e "$conf" ] && ! ${SUDO:-} test -f "$conf"; }; then
    warn "usage-group: refusing ${conf}: not a regular file — nothing was changed"
    return 1
  fi
  want="$(usage_group_dropin_body "$g")"
  have=""
  [ -e "$conf" ] && have="$(${SUDO:-} cat "$conf" 2>/dev/null || true)"
  if [ "$have" = "$want" ]; then
    ok "usage-group: ${svc} is in group ${g} (drop-in current, nothing reloaded)"
    return 0
  fi
  ${SUDO:-} mkdir -p "$ddir" || { warn "usage-group: could not create ${ddir}"; return 1; }
  tmp="${ddir}/.50-usage-group.conf.$$"
  if ! printf '%s\n' "$want" | ${SUDO:-} bash -c 'umask 022; set -C; exec cat > "$1"' _ "$tmp" 2>/dev/null \
     || ! ${SUDO:-} mv -f -T "$tmp" "$conf"; then
    ${SUDO:-} rm -f "$tmp" 2>/dev/null || true
    warn "usage-group: could not write ${conf}"
    return 1
  fi
  ${SUDO:-} systemctl daemon-reload || warn "usage-group: daemon-reload failed; the change applies on next boot"
  ok "usage-group: ${conf} -> SupplementaryGroups=${g}"
  warn "usage-group: restart required — ${svc} joins group ${g} only at its next start (\`systemctl restart ${svc}\`); until then it keeps its private store"
  return 0
}

# ─── automatic HTTPS for a newcomer with no domain (12418agh2ky) ───────────
#
# Telegram opens a Mini App only on a public https origin, and "go buy a domain
# and point an A record here" is where a first install used to stop. When no
# HTTPS flag is given on a FRESH install of the default instance (or with
# --auto-https), the script picks the origin itself, without a question:
#
#   1. the host has a public IPv4 bound to one of its own interfaces (a cloud VM,
#      not a laptop behind NAT) and :80/:443 are free  ->  <ip-with-dashes>.sslip.io
#      through the ordinary --domain chain (Caddy + Let's Encrypt). sslip.io is a
#      public wildcard DNS that answers 1-2-3-4.sslip.io with 1.2.3.4, so there is
#      no record to create. A public address on a local interface is a hint, not
#      a proof — a cloud firewall can still drop :80 — so the certificate itself
#      is the external reachability check: the https://<name>/healthz probe runs
#      with full TLS verification, and only a valid certificate keeps this mode.
#   2. anything else (NAT, busy ports, no public address, or the certificate did
#      not come — including Let's Encrypt's per-domain rate limit, which sslip.io
#      shares with the whole internet because it is NOT on the Public Suffix
#      List)  ->  a Cloudflare quick tunnel. Its hostname changes whenever the
#      tunnel restarts, so it is announced as a TRIAL mode, not a production one.
#   3. the tunnel cannot be set up either  ->  bot only, exactly as --no-https.
#      Automatic HTTPS never fails an install: the bot works without it.
#
# What it never does: override an explicit flag (--domain, --tunnel-token,
# --quick, --no-https always win), change a RE-RUN (an existing install keeps
# whatever its flags say, as before), or touch a named instance (--user X: those
# share the host's single Caddyfile and are wired by their contour). The manual
# path — --domain / --no-https / your own proxy in front of 127.0.0.1:$PORT —
# stays the fully independent last resort.
AUTO_HTTPS=""          # "" | sslip | quick — set once HTTPS_MODE=auto is resolved
AUTO_HTTPS_REASON=""
AUTO_HTTPS_CADDY_FAILED=""  # 1 when caddy itself failed for the automatic sslip.io name

# The host's public IPv4 as the internet sees it. Two independent echo services,
# IPv4 forced: the sslip.io name is built from a dotted quad.
detect_public_ip() {
  local ip=""
  command -v curl >/dev/null 2>&1 || return 0
  ip="$(curl -4 -fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
  [ -n "$ip" ] || ip="$(curl -4 -fsS --max-time 5 https://ifconfig.me/ip 2>/dev/null || true)"
  printf '%s' "$ip"
}

# Every IPv4 bound to a local interface, space-separated. A public address that
# is NOT in this list means a NAT in front of the host: inbound :80 lands on the
# router, never here.
host_ipv4s() {
  if command -v ip >/dev/null 2>&1; then
    ip -4 -o addr show 2>/dev/null | awk '{print $4}' | cut -d/ -f1 | tr '\n' ' '
  elif command -v hostname >/dev/null 2>&1; then
    hostname -I 2>/dev/null || true
  fi
}

port_in_use() { # port_in_use <port> -> 0 when something already listens on it
  local listeners
  listeners="$(command -v ss >/dev/null 2>&1 && ss -ltn "( sport = :$1 )" 2>/dev/null || true)"
  grep -q ":$1\b" <<<"$listeners"
}

is_ipv4() {
  [[ "$1" =~ ^([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})\.([0-9]{1,3})$ ]] || return 1
  local o
  for o in "${BASH_REMATCH[@]:1}"; do [ "$((10#$o))" -le 255 ] || return 1; done
}

# Resolve HTTPS_MODE=auto into a concrete mode. Sets HTTPS_MODE, DOMAIN,
# AUTO_HTTPS and AUTO_HTTPS_REASON; prints nothing. The AGENTOS_AUTO_* variables
# replace the three probes for scripts/tests/install-https.test.sh — no network,
# no root.
auto_https_pick() {
  local ip local_ips busy="" p
  if [ -n "${AGENTOS_AUTO_PUBLIC_IP+x}" ]; then ip="$AGENTOS_AUTO_PUBLIC_IP"; else ip="$(detect_public_ip)"; fi
  if [ -n "${AGENTOS_AUTO_LOCAL_IPS+x}" ]; then local_ips="$AGENTOS_AUTO_LOCAL_IPS"; else local_ips="$(host_ipv4s)"; fi
  if [ -n "${AGENTOS_AUTO_BUSY_PORTS+x}" ]; then
    busy="$AGENTOS_AUTO_BUSY_PORTS"
  else
    for p in 80 443; do
      if port_in_use "$p"; then busy="${busy:+$busy }$p"; fi
    done
  fi
  DOMAIN=""; TUNNEL_TOKEN=""
  if ! is_ipv4 "$ip"; then
    AUTO_HTTPS_REASON="no public IPv4 detected"
  elif ! grep -qwF -- "$ip" <<<" $local_ips "; then
    AUTO_HTTPS_REASON="public IP $ip is not on this host (NAT)"
  elif [ -n "$busy" ]; then
    AUTO_HTTPS_REASON="port(s) $busy already in use"
  else
    HTTPS_MODE="caddy"; AUTO_HTTPS="sslip"
    DOMAIN="${ip//./-}.sslip.io"
    AUTO_HTTPS_REASON="public IP $ip on this host, ports 80/443 free"
    return 0
  fi
  HTTPS_MODE="quick"; AUTO_HTTPS="quick"
}

# Does a missing HTTPS flag mean "pick automatically" on this run? --auto-https
# always does; no flag at all does only on a fresh install of the default
# instance — see the block comment above.
auto_https_applies() { # auto_https_applies <existing-install 0|1>
  [ "$HTTPS_MODE" = "auto" ] && return 0
  # No bot → no Mini App to publish (it is closed without a token), so a node
  # without Telegram gets no public address unless one is asked for explicitly.
  [ -z "$HTTPS_MODE" ] && [ "$1" = "0" ] && [ "$SERVICE_USER" = "agentos" ] && [ "$NO_TELEGRAM" != "1" ]
}

# The sslip.io name only counts once a browser would accept it: a real
# certificate, fetched over the public name, through Caddy, to the node. Polls
# up to ~2 minutes (ACME HTTP-01 plus the node's own boot).
verify_auto_https() { # verify_auto_https <domain>
  local _
  for _ in $(seq 1 40); do
    curl -fsS --max-time 5 -o /dev/null "https://$1/healthz" 2>/dev/null && return 0
    sleep 3
  done
  return 1
}

auto_https_announce() {
  case "$AUTO_HTTPS" in
    sslip)
      ok "no domain given — using ${DOMAIN} (${AUTO_HTTPS_REASON})"
      info "sslip.io resolves that name to this host's own IP; Caddy gets a real certificate for it."
      info "Your own domain always wins: re-run with --domain <host>. Bot only: --no-https." ;;
    quick)
      warn "no domain given and no direct public access (${AUTO_HTTPS_REASON}) — using a Cloudflare quick tunnel."
      warn "TRIAL MODE: the address changes whenever the tunnel restarts (the node re-registers"
      warn "the Mini App button each time), and Cloudflare gives it no uptime guarantee."
      warn "VIEW ONLY: live updates (SSE streams: session feed, run output) do not pass through"
      warn "a quick tunnel — the Mini App opens, but nothing streams into it."
      warn "For a stable Mini App: re-run with --domain <host>. Bot only: --no-https." ;;
  esac
}

# ─── bare-metal quick tunnel (systemd mode) ─────────────────────────────────
#
# cloudflared from Cloudflare's signed apt repository, run as the service
# account in its own unit next to the node. The hostname exists only once the
# tunnel has connected and changes on every tunnel restart, so the unit's
# ExecStartPost hook reads it from cloudflared's local metrics endpoint
# (/quicktunnel) and writes MINIAPP_URL into the node's env file, and a second
# ExecStartPost (as root, `+`, nothing but systemctl) restarts the node — the
# node registers the Mini App menu button from MINIAPP_URL at boot. A reboot
# therefore ends with a working button, not a dead URL.
# The env-file rewrite runs as the SERVICE ACCOUNT, never as root: the account
# owns $INSTALL_DIR, so a root mktemp/chown/chmod/mv there could be raced into
# following its symlink (e.g. onto /etc/sudoers) — a root escalation it could
# retry at will by killing its own cloudflared. Root keeps exactly one fixed
# command line with no file access.
quick_tunnel_unit() { echo "${SERVICE_NAME}-tunnel"; }
quick_tunnel_metrics_port() { echo $((PORT + 20000)); }

install_cloudflared_apt() {
  command -v cloudflared >/dev/null 2>&1 && return 0
  $SUDO mkdir -p --mode=0755 /usr/share/keyrings
  curl -fsSL --max-time 30 https://pkg.cloudflare.com/cloudflare-main.gpg \
    | $SUDO tee /usr/share/keyrings/cloudflare-main.gpg >/dev/null || return 1
  echo 'deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main' \
    | $SUDO tee /etc/apt/sources.list.d/cloudflared.list >/dev/null
  $SUDO apt-get -o DPkg::Lock::Timeout=120 update -qq >/dev/null 2>&1 || return 1
  $SUDO apt-get -o DPkg::Lock::Timeout=120 install -y -qq cloudflared >/dev/null 2>&1 || return 1
  command -v cloudflared >/dev/null 2>&1
}

# Returns 0 with MINIAPP_URL set when the tunnel is up and the node knows its
# URL; 1 (and nothing half-installed left running) when it could not be set up.
install_quick_tunnel_systemd() {
  local unit hook mport bin envf
  unit="$(quick_tunnel_unit)"; mport="$(quick_tunnel_metrics_port)"
  hook="/usr/local/lib/${SERVICE_NAME}/quick-tunnel-url"
  envf="$INSTALL_DIR/.env"
  step "HTTPS (Cloudflare quick tunnel)"
  if ! install_cloudflared_apt; then
    warn "could not install cloudflared from pkg.cloudflare.com"
    return 1
  fi
  bin="$(command -v cloudflared)"
  $SUDO mkdir -p "$(dirname "$hook")"
  $SUDO tee "$hook" >/dev/null <<HOOK
#!/usr/bin/env bash
# Written by install.sh (12418agh2ky). Runs as the service account (${SERVICE_USER})
# after ${unit} starts: reads the quick tunnel's hostname and publishes it as
# MINIAPP_URL in the node's env file. The node restart is the unit's separate
# root ExecStartPost. Never fails the tunnel unit.
umask 077
env_file='${envf}'
host=""
for _ in \$(seq 1 60); do
  host="\$(curl -fsS --max-time 2 http://127.0.0.1:${mport}/quicktunnel 2>/dev/null | jq -r '.hostname // empty' 2>/dev/null || true)"
  [ -n "\$host" ] && break
  sleep 1
done
[ -n "\$host" ] || { echo "quick tunnel: no hostname after 60s" >&2; exit 0; }
# Only a trycloudflare.com name may reach the env file (no newline, no '=').
if ! [[ "\$host" =~ ^[a-z0-9-]+\.trycloudflare\.com\$ ]]; then
  echo "quick tunnel: refusing unexpected hostname" >&2; exit 0
fi
url="https://\${host}/app"
cur="\$(cat "\$env_file" 2>/dev/null || true)"
old="\$(sed -n 's/^MINIAPP_URL=//p' <<<"\$cur" | tail -1)"
[ "\$old" = "\$url" ] && exit 0
tmp="\$(mktemp "\${env_file}.XXXXXX")" || exit 0
{ grep -v '^MINIAPP_URL=' <<<"\$cur" || true; echo "MINIAPP_URL=\${url}"; } > "\$tmp"
chmod 600 "\$tmp"
mv -f "\$tmp" "\$env_file" || { rm -f "\$tmp"; exit 0; }
echo "quick tunnel: MINIAPP_URL=\${url}"
exit 0
HOOK
  $SUDO chmod 755 "$hook"
  $SUDO tee "/etc/systemd/system/${unit}.service" >/dev/null <<UNIT
# Written by install.sh: throwaway Cloudflare quick tunnel for the AgentOS Mini App.
# The hostname changes on every restart; ExecStartPost republishes it.
# --config /dev/null: a host-wide /etc/cloudflared/config.yml (a named tunnel
# already on this box) would otherwise load its ingress rules and answer 404.
[Unit]
Description=AgentOS quick tunnel (${SERVICE_NAME})
After=network-online.target ${SERVICE_NAME}.service
Wants=network-online.target

[Service]
User=${SERVICE_USER}
ExecStart=${bin} tunnel --config /dev/null --no-autoupdate --metrics 127.0.0.1:${mport} --url http://127.0.0.1:${PORT}
ExecStartPost=${hook}
ExecStartPost=+/bin/systemctl try-restart --no-block ${SERVICE_NAME}.service
TimeoutStartSec=120
Restart=on-failure
RestartSec=10

[Install]
WantedBy=multi-user.target
UNIT
  $SUDO systemctl daemon-reload
  $SUDO systemctl enable "$unit" >/dev/null 2>&1 || true
  # restart, not `enable --now`: a re-run just rewrote the env file without
  # MINIAPP_URL, and only a fresh tunnel start puts it back.
  if ! $SUDO systemctl restart "$unit"; then
    warn "the tunnel unit did not start: journalctl -u $unit"
    remove_quick_tunnel_systemd
    return 1
  fi
  MINIAPP_URL="$(read_maybe_sudo "$envf" 2>/dev/null | sed -n 's/^MINIAPP_URL=//p' | tail -1 || true)"
  if [ -z "$MINIAPP_URL" ]; then
    warn "the tunnel did not report a hostname — journalctl -u $unit"
    remove_quick_tunnel_systemd
    return 1
  fi
  ok "quick tunnel → ${MINIAPP_URL%/app}"
}

# A run in any other HTTPS mode leaves no tunnel behind publishing the node.
remove_quick_tunnel_systemd() {
  local unit; unit="$(quick_tunnel_unit)"
  [ -e "/etc/systemd/system/${unit}.service" ] || return 0
  $SUDO systemctl disable --now "$unit" >/dev/null 2>&1 || true
  $SUDO rm -f "/etc/systemd/system/${unit}.service" "/usr/local/lib/${SERVICE_NAME}/quick-tunnel-url"
  $SUDO systemctl daemon-reload
}

# Caddy for --domain / the automatic sslip.io name. Returns 1 instead of
# exiting under `set -e`, so an automatic choice can fall back (the caller
# dies only for an explicit --domain).
install_caddy_systemd() {
  $SUDO apt-get -o DPkg::Lock::Timeout=120 install -y -qq caddy || return 1
  # Same $SUDO-on-the-read reasoning as the unit render: this template also
  # lives under $INSTALL_DIR (the service account's $HOME).
  $SUDO sed -e "s/{\$AGENTOS_DOMAIN}/${DOMAIN}/" -e "s/node:8787/127.0.0.1:${PORT}/" \
    "$INSTALL_DIR/current/profiles/docker/Caddyfile" | $SUDO tee /etc/caddy/Caddyfile >/dev/null || return 1
  # enable as well: a host where an earlier automatic run fell back to the
  # tunnel left caddy disabled.
  $SUDO systemctl enable caddy >/dev/null 2>&1 || true
  $SUDO systemctl reload caddy 2>/dev/null || $SUDO systemctl restart caddy || return 1
}

# Bare metal, after the node and Caddy are up: keep sslip.io only with a valid
# certificate, else fall back to the tunnel, else to bot only. Each fallback
# drops what the previous mode wrote — no Mini App button may point at an origin
# that is not serving (12418agfwfy).
settle_auto_https_systemd() {
  local envf="$INSTALL_DIR/.env"
  if [ "$AUTO_HTTPS" = "sslip" ]; then
    if [ "$AUTO_HTTPS_CADDY_FAILED" = "1" ]; then
      warn "Falling back to a Cloudflare quick tunnel."
    else
      step "Checking https://${DOMAIN} from the outside"
      if verify_auto_https "$DOMAIN"; then
        ok "certificate issued — the Mini App is at https://${DOMAIN}/app"
        return 0
      fi
      warn "https://${DOMAIN} did not come up with a valid certificate in ~2 minutes"
      warn "(inbound :80/:443 blocked by a cloud firewall, or the Let's Encrypt limit for sslip.io)."
      warn "Falling back to a Cloudflare quick tunnel."
    fi
    $SUDO systemctl disable --now caddy >/dev/null 2>&1 || true
    DOMAIN=""; HTTPS_MODE="quick"; AUTO_HTTPS="quick"
    $SUDO sed -i '/^MINIAPP_URL=/d' "$envf"
  fi
  if [ "$HTTPS_MODE" = "quick" ]; then
    install_quick_tunnel_systemd && return 0
    warn "no automatic HTTPS available — continuing bot only (re-run with --domain <host> to add the Mini App)."
    HTTPS_MODE="none"; AUTO_HTTPS=""; MINIAPP_URL=""
    $SUDO sed -i -e '/^MINIAPP_URL=/d' -e 's/^TRUST_PROXY=.*/TRUST_PROXY=/' "$envf"
    $SUDO systemctl restart "$SERVICE_NAME" || true
  fi
}

# ─── stage 0: an AgentOS name before sslip.io (12418agnq7h) ─────────────────
#
# Context spec product/specs/2026-10-10-node-subdomain-relay.md §3.3, §3.6, §5
# p.3. The node takes a name <name>.<zone> from the names service, the core runs
# frpc to a relay (names.frpcPath), and Caddy serves the name on LOOPBACK ports
# behind the tunnel (names.localHttpPort/localHttpsPort, 8080/8443) with its own
# Let's Encrypt certificate — so it works behind NAT too, without :80/:443.
#
# Only on a FRESH bare-metal install of the default instance, with the names
# service known (NAMES_URL + NAMES_PUBKEY) and an invite: the registration goes
# through the running node (`agentos ctl names register`, the key is the node's
# own, in its vault), so it happens after the first start. Explicit flags, a
# re-run, a named instance (the host has one Caddyfile) and docker skip it (MVP).
#
# I1 (spec §3.6): the name is a convenience, never a dependency. ANY refusal —
# the names service down, no quota, a bad invite, the relay unreachable, no
# certificate — rolls back what this stage laid down (names client settings,
# Caddy, frpc, MINIAPP_URL) and the ladder above runs as before. Never fatal.
AGENTOS_NAME_FRPC_INSTALLED=""  # 1 when this run put frpc in place (removed on rollback)

agentos_name_applies() { # agentos_name_applies <existing-install 0|1>
  [ "$NO_AGENTOS_NAME" != "1" ] || return 1
  [ "$HTTPS_MODE" = "auto" ] && [ "$1" = "0" ] || return 1
  [ "$SERVICE_USER" = "agentos" ] && [ "$INSTALL_MODE" != "docker" ] || return 1
  [ -n "$NAMES_URL" ] && [ -n "$NAMES_PUBKEY" ] && [ -n "$AGENTOS_NAME_INVITE" ]
}

# Why --name cannot be used on this run, on stdout; empty = it can. The HTTPS
# mode is already resolved. An own domain always wins (relay spec §3.6).
name_alias_ignored() { # name_alias_ignored <existing-install 0|1>
  if [ "$NO_AGENTOS_NAME" = "1" ]; then echo "--no-agentos-name skips the AgentOS name"
  elif [ "$HTTPS_MODE" = "caddy" ]; then echo "--domain gives this node its own address"
  elif [ "$HTTPS_MODE" = "cloudflared" ]; then echo "--tunnel-token gives this node its own address"
  elif [ "$HTTPS_MODE" = "quick" ]; then echo "--quick publishes a tunnel address"
  elif [ "$HTTPS_MODE" = "none" ]; then echo "this install publishes no address (--no-https)"
  elif [ "$1" != "0" ]; then echo "an existing install keeps its address"
  elif [ "$SERVICE_USER" != "agentos" ]; then echo "a named instance (--user) takes no AgentOS name"
  elif [ "$INSTALL_MODE" = "docker" ]; then echo "a Docker install takes no AgentOS name"
  elif [ -z "$AGENTOS_NAME_INVITE" ]; then echo "it needs the operator's invite (--agentos-name-invite)"
  elif [ -z "$NAMES_URL" ] || [ -z "$NAMES_PUBKEY" ]; then echo "no AgentOS names service is configured"
  elif ! [[ "$NAME_ALIAS" =~ ^[a-z0-9]([a-z0-9-]{1,30}[a-z0-9])$ ]]; then
    echo "a name is 3-32 lower-case letters, digits or hyphens"
  fi
}

# Drops --name with one warning when it cannot be used; the install goes on.
settle_name_alias() { # settle_name_alias <existing-install 0|1>
  local why
  [ -n "$NAME_ALIAS" ] || return 0
  why="$(name_alias_ignored "$1")"
  [ -n "$why" ] || return 0
  warn "--name ignored: ${why}"
  NAME_ALIAS=""
}

frpc_arch_sha() { # frpc_arch_sha → "<arch> <sha256>" for this machine, fails on another arch
  case "$(uname -m)" in
    x86_64|amd64)  echo "amd64 ${FRPC_SHA256_amd64}" ;;
    aarch64|arm64) echo "arm64 ${FRPC_SHA256_arm64}" ;;
    *) return 1 ;;
  esac
}

# frpc of the pinned release, its tarball checked against the pinned sha256
# BEFORE anything is unpacked. An frpc already at that version is kept.
install_frpc_pinned() {
  local pin arch want tmp tar_name have
  pin="$(frpc_arch_sha)" || { warn "frpc: no pinned build for $(uname -m)"; return 1; }
  arch="${pin%% *}"; want="${pin#* }"
  if [ -x "$FRPC_BIN" ]; then
    have="$("$FRPC_BIN" --version 2>/dev/null || true)"
    [ "$have" = "$FRPC_VERSION" ] && return 0
  fi
  tmp="$(mktemp -d)"
  tar_name="frp_${FRPC_VERSION}_linux_${arch}.tar.gz"
  if ! curl -fsSL --max-time 120 -o "$tmp/$tar_name" \
      "https://github.com/fatedier/frp/releases/download/v${FRPC_VERSION}/${tar_name}"; then
    rm -rf "$tmp"; warn "frpc: download of frp ${FRPC_VERSION} failed"; return 1
  fi
  if ! echo "${want}  $tmp/$tar_name" | sha256sum --check --status; then
    rm -rf "$tmp"; warn "frpc: checksum mismatch for ${tar_name} — not installed"; return 1
  fi
  if ! tar -xzf "$tmp/$tar_name" -C "$tmp" "frp_${FRPC_VERSION}_linux_${arch}/frpc" \
     || ! $SUDO install -m 0755 "$tmp/frp_${FRPC_VERSION}_linux_${arch}/frpc" "$FRPC_BIN"; then
    rm -rf "$tmp"; warn "frpc: could not install ${FRPC_BIN}"; return 1
  fi
  rm -rf "$tmp"
  AGENTOS_NAME_FRPC_INSTALLED=1
  ok "frpc ${FRPC_VERSION} (sha256 verified) → ${FRPC_BIN}"
}

# `agentos ctl ...` of THIS install, as its service account. The invite rides in
# the environment (--preserve-env), so it never lands on an argv.
agentos_name_ctl() { # agentos_name_ctl <ctl args...>
  local cli="$INSTALL_DIR/current/profiles/agentos"
  if [ "$(id -u)" = 0 ]; then
    AGENTOS_NAME_INVITE="$AGENTOS_NAME_INVITE" HOME="$INSTALL_DIR" \
      runuser -u "$SERVICE_USER" -- "$cli" ctl "$@"
  else
    AGENTOS_NAME_INVITE="$AGENTOS_NAME_INVITE" \
      $SUDO -u "$SERVICE_USER" --preserve-env=AGENTOS_NAME_INVITE env HOME="$INSTALL_DIR" "$cli" ctl "$@"
  fi
}

# Undo everything stage 0 laid down; best effort, never fails.
agentos_name_rollback() {
  local envf="$INSTALL_DIR/.env"
  # Empty names.url/names.pubkey switch the core's names client off: it stops frpc.
  agentos_name_ctl settings set names.url "" >/dev/null 2>&1 || true
  agentos_name_ctl settings set names.pubkey "" >/dev/null 2>&1 || true
  $SUDO systemctl disable --now caddy >/dev/null 2>&1 || true
  if [ "$AGENTOS_NAME_FRPC_INSTALLED" = "1" ]; then $SUDO rm -f "$FRPC_BIN"; fi
  $SUDO sed -i -e '/^MINIAPP_URL=/d' -e '/^PUBLIC_URL=/d' "$envf" 2>/dev/null || true
  DOMAIN=""; MINIAPP_URL=""
}

# 0 with DOMAIN = the AgentOS name, served with a valid certificate; 1 otherwise
# (the caller rolls back). The node is already running.
agentos_name_stage() {
  local envf="$INSTALL_DIR/.env" answer name caddyfile refusal alias_args=()
  if [ -n "$NAME_ALIAS" ]; then alias_args=(--alias "$NAME_ALIAS"); fi
  step "HTTPS — an AgentOS name (stage 0)"
  wait_healthz || { warn "the node did not answer /healthz — no AgentOS name"; return 1; }
  install_frpc_pinned || return 1
  if ! agentos_name_ctl settings set names.url "$NAMES_URL" >/dev/null \
     || ! agentos_name_ctl settings set names.pubkey "$NAMES_PUBKEY" >/dev/null \
     || ! agentos_name_ctl settings set names.frpcPath "$FRPC_BIN" >/dev/null; then
    warn "the node refused the names client settings"; return 1
  fi
  if ! answer="$(agentos_name_ctl names register --invite-env AGENTOS_NAME_INVITE \
      ${alias_args[@]+"${alias_args[@]}"} --json 2>/dev/null)"; then
    local why
    why="$(jq -r '.error // empty' <<<"$answer" 2>/dev/null || true)"
    warn "the names service did not give this node a name: ${why:0:300}"
    return 1
  fi
  # The host the node serves: its alias when names gave it one, else the random name.
  name="$(jq -r '.origin // .name // empty' <<<"$answer" 2>/dev/null || true)"
  case "$name" in
    ''|*[!a-z0-9.-]*) warn "the names service answered without a usable name"; return 1 ;;
  esac
  if [ -n "$NAME_ALIAS" ]; then
    refusal="$(jq -r '.alias_refusal // empty | "\(.code): \(.message)"' <<<"$answer" 2>/dev/null || true)"
    if [ -n "$refusal" ]; then
      warn "the name \"${NAME_ALIAS}\" was not given (${refusal:0:300}) — continuing as ${name}"
    fi
  fi
  ok "AgentOS name: ${name}"
  if ! caddyfile="$(agentos_name_ctl names caddyfile)" || [ -z "$caddyfile" ]; then
    warn "the node rendered no Caddyfile for ${name}"; return 1
  fi
  $SUDO apt-get -o DPkg::Lock::Timeout=120 install -y -qq caddy || { warn "caddy could not be installed"; return 1; }
  printf '%s\n' "$caddyfile" | $SUDO tee /etc/caddy/Caddyfile >/dev/null || return 1
  $SUDO systemctl enable caddy >/dev/null 2>&1 || true
  $SUDO systemctl reload caddy 2>/dev/null || $SUDO systemctl restart caddy || { warn "caddy did not start"; return 1; }
  # The Mini App button is registered from MINIAPP_URL at boot.
  DOMAIN="$name"; MINIAPP_URL="https://${name}/app"
  env_upsert "$envf" MINIAPP_URL "$MINIAPP_URL"
  env_upsert "$envf" PUBLIC_URL "https://${name}"
  $SUDO systemctl restart "$SERVICE_NAME" || return 1
  wait_healthz || return 1
  step "Checking https://${name} from the outside"
  if ! verify_auto_https "$name"; then
    warn "https://${name} did not come up with a valid certificate in ~2 minutes"
    warn "(the relay unreachable, or it refused the tunnel: agentos domain status)."
    return 1
  fi
  ok "certificate issued — the Mini App is at https://${name}/app"
}

# The name did not come: roll back, then resolve the old ladder in place of it.
# The node was started without MINIAPP_URL; an sslip.io pick writes it (the
# caddy block and settle_auto_https_systemd below do the rest, as before).
agentos_name_fallback() {
  local envf="$INSTALL_DIR/.env"
  agentos_name_rollback
  warn "no AgentOS name — falling back to the automatic ladder (sslip.io, quick tunnel, bot only)."
  HTTPS_MODE="auto"; AUTO_HTTPS=""
  auto_https_pick
  auto_https_announce
  if [ -n "$DOMAIN" ]; then env_upsert "$envf" MINIAPP_URL "https://${DOMAIN}/app"; fi
  env_upsert "$envf" TRUST_PROXY "$(trust_proxy_setting systemd)"
  $SUDO systemctl restart "$SERVICE_NAME" || true
}

# ─── args ───────────────────────────────────────────────────────────────────

while [ $# -gt 0 ]; do
  case "$1" in
    --token)        BOT_TOKEN="${2:?--token needs a value}"; shift 2 ;;
    --create-bot)   CREATE_BOT=1; shift ;;
    --no-telegram)  NO_TELEGRAM=1; shift ;;
    --manager-url)  MANAGER_URL="${2:?--manager-url needs a value}"; shift 2 ;;
    --admin)        ADMIN_INPUT="${2:?--admin needs a value}"; shift 2 ;;
    --domain)       DOMAIN="${2:?--domain needs a value}"; HTTPS_MODE="caddy"; shift 2 ;;
    --tunnel-token) TUNNEL_TOKEN="${2:?--tunnel-token needs a value}"; HTTPS_MODE="cloudflared"; shift 2 ;;
    --quick)        HTTPS_MODE="quick"; shift ;;
    --no-https)     HTTPS_MODE="none"; shift ;;
    --auto-https)   HTTPS_MODE="auto"; shift ;;
    --no-agentos-name) NO_AGENTOS_NAME=1; shift ;;
    --name)         NAME_ALIAS="${2:?--name needs a value}"; shift 2 ;;
    --agentos-name-invite) AGENTOS_NAME_INVITE="${2:?--agentos-name-invite needs a value}"; shift 2 ;;
    --docker)       INSTALL_MODE="docker"; shift ;;
    --no-docker)    INSTALL_MODE="systemd"; shift ;;
    --dir)          INSTALL_DIR="${2:?--dir needs a value}"; shift 2 ;;
    --user)         SERVICE_USER="${2:?--user needs a value}"; shift 2 ;;
    --port)         PORT="${2:?--port needs a value}"; shift 2 ;;
    --channel)      CHANNEL="${2:?--channel needs a value}"; shift 2 ;;
    --upgrade)      ALLOW_UPGRADE=1; shift ;;
    --secrets)      SECRETS_FILE="${2:?--secrets needs a value}"; shift 2 ;;
    --repo)         CONTOUR_REPOS+=("${2:?--repo needs a value}"); shift 2 ;;
    --gh-token-key) GH_TOKEN_KEY="${2:?--gh-token-key needs a value}"; shift 2 ;;
    --secret-reader) SECRET_READERS+=("${2:?--secret-reader needs a value}"); shift 2 ;;
    --usage-group)  USAGE_GROUP="${2:?--usage-group needs a value}"; shift 2 ;;
    --image)        IMAGE_REF="${2:?--image needs a value}"; IMAGE_PINNED_BY_USER=1; shift 2 ;;
    --scoped-sudo)  SUDO_SCOPE="selfmgmt"; shift ;;
    --mtproto)      MTPROTO_ACTION="${2:?--mtproto needs install or remove}"; shift 2 ;;
    -y|--yes)       ASSUME_YES=1; shift ;;
    # Line range = the whole header block above (ends one line before
    # `set -euo pipefail`). Grow the header, grow this range, or --help truncates.
    -h|--help)      sed -n '2,159p' "$0" | sed 's/^# \{0,1\}//'; exit 0 ;;
    *)              die "unknown option: $1 (try --help)" ;;
  esac
done

# ─── HTTPS flags are last-one-wins, values included ─────────────────────────
#
# --domain / --tunnel-token / --quick / --no-https each pick HTTPS_MODE, but the
# first two also stash a value, and a later mode flag used to overwrite only the
# mode. `--domain x --no-https` then ran with HTTPS_MODE=none AND DOMAIN=x: no
# Caddy, no certificate, yet MINIAPP_URL=https://x/app landed in .env (systemd
# write_env keys it off DOMAIN) and AGENTOS_DOMAIN in the docker .env — a Mini
# App button pointing nowhere under a "bot-only install" banner. A stale
# TUNNEL_TOKEN likewise dragged `--tunnel-token t --no-https` into Docker mode.
# So the mode that won decides which value survives; everything else is dropped.
case "$HTTPS_MODE" in
  caddy)       TUNNEL_TOKEN="" ;;
  cloudflared) DOMAIN="" ;;
  *)           DOMAIN=""; TUNNEL_TOKEN="" ;;
esac

# "Which HTTPS setup would these flags produce?" — resolved mode plus the values
# that survived, without touching the machine. scripts/tests/install-https.test.sh.
if [ -n "${AGENTOS_PRINT_HTTPS:-}" ]; then
  printf 'mode=%s domain=%s tunnel=%s\n' "${HTTPS_MODE:-unset}" "${DOMAIN:-}" \
    "$([ -n "$TUNNEL_TOKEN" ] && echo set || echo unset)"
  exit 0
fi

# "What would the automatic choice pick here?" — auto_https_applies with the
# existing-install bit from AGENTOS_AUTO_EXISTING (default 0), then
# auto_https_pick with its probes replaced by AGENTOS_AUTO_PUBLIC_IP /
# AGENTOS_AUTO_LOCAL_IPS / AGENTOS_AUTO_BUSY_PORTS. scripts/tests/install-https.test.sh.
if [ -n "${AGENTOS_PRINT_AUTO_HTTPS:-}" ]; then
  if auto_https_applies "${AGENTOS_AUTO_EXISTING:-0}"; then
    HTTPS_MODE="auto"   # what the install paths do once auto_https_applies holds
    settle_name_alias "${AGENTOS_AUTO_EXISTING:-0}"
    if agentos_name_applies "${AGENTOS_AUTO_EXISTING:-0}"; then
      printf 'mode=name domain= auto=name\n'
      exit 0
    fi
    auto_https_pick
    printf 'mode=%s domain=%s auto=%s\n' "$HTTPS_MODE" "${DOMAIN:-}" "$AUTO_HTTPS"
  else
    settle_name_alias "${AGENTOS_AUTO_EXISTING:-0}"
    printf 'mode=%s domain=%s auto=off\n' "${HTTPS_MODE:-unset}" "${DOMAIN:-}"
  fi
  exit 0
fi

# ─── instance identity: user → install root, unit name, CLI name ────────────
#
# One knob. A second node on the same host is the same install run again with a
# different --user (and --port), each with its own .env — there is no instance
# registry, no templating, nothing to keep in sync. Everything derives here so
# no later step has to re-decide it.
#
# The default user reproduces the historical layout EXACTLY (/opt/agentos,
# agentos.service, /usr/local/bin/agentos): a box installed before this flag
# existed must not see a rename on its next re-run.
case "$SERVICE_USER" in
  ''|*[!a-z0-9_-]*|[!a-z_]*)
    die "--user: expected a lowercase unix account name ([a-z_][a-z0-9_-]*), got '${SERVICE_USER}'" ;;
esac
case "$PORT" in
  ''|*[!0-9]*) die "--port: expected a number, got '${PORT}'" ;;
esac

# Contour declarations are validated for SHAPE here (existence, url form) — never
# for content, and the secrets file is never read into a variable at this stage:
# a value must not enter the process just to be shape-checked. Real ingestion is
# merge_contour_secrets, which streams the file straight into .env.
if [ -n "$SECRETS_FILE" ] && [ ! -e "$SECRETS_FILE" ]; then
  die "--secrets: no such file: ${SECRETS_FILE}"
fi
if [ -n "$USAGE_GROUP" ] && ! usage_group_name_ok "$USAGE_GROUP"; then
  die "--usage-group: expected a system group name ([a-z_][a-z0-9_-]*, at most 32 characters), got '${USAGE_GROUP}'"
fi
for _repo in ${CONTOUR_REPOS+"${CONTOUR_REPOS[@]}"}; do
  case "$_repo" in
    https://*|git@*|ssh://*) : ;;
    *) die "--repo: expected an https://, git@ or ssh:// git URL, got '${_repo}'" ;;
  esac
done

[ -n "$INSTALL_DIR" ] || INSTALL_DIR="/opt/${SERVICE_USER}"
if [ "$SERVICE_USER" = "agentos" ]; then
  SERVICE_NAME="agentos"
else
  # Always prefixed, never doubled: --user acme and --user agentos-acme
  # both land on agentos-acme.service, so the unit is findable by `systemctl
  # list-units 'agentos*'` no matter which spelling the operator picked.
  SERVICE_NAME="agentos-${SERVICE_USER#agentos-}"
fi

# ─── contour access: secrets + repo checkouts ───────────────────────────────
#
# The whole point of these helpers is that an instance leaves install.sh with
# EVERYTHING its contour needs — its secrets in .env, gh authenticated to its
# repos, its checkouts on disk — so a human never has to hand-carry a token or
# clone a repo into a running node afterwards (the failure this task fixes).
#
# Secret hygiene is load-bearing here, not decoration: a token value never
# appears on a command line (world-readable /proc/<pid>/cmdline), never in a log
# or an `ok`/`info` line, and never in a variable that outlives the write. Files
# are streamed; the gh token rides the ENVIRONMENT into a child, not its argv.

# Read a file we may not own as the invoking user, falling back to $SUDO. Used
# for the operator's --secrets file and for the 0600 .env root writes.
read_maybe_sudo() { # read_maybe_sudo <path> — echoes contents, or fails
  local f="$1"
  if [ -r "$f" ]; then cat "$f"; return 0; fi
  [ -n "${SUDO:-}" ] && $SUDO cat "$f" 2>/dev/null && return 0
  return 1
}

# Merge the contour secrets env-file into $INSTALL_DIR/.env, idempotently: any
# key the file declares REPLACES that key in .env (last write wins), every other
# line in .env is left exactly as it was. The result is rewritten 0600 in one
# shot. Values move file→file only; the log prints key NAMES, never values.
merge_contour_secrets() {
  [ -n "$SECRETS_FILE" ] || return 0
  local envfile="$INSTALL_DIR/.env" secrets declared keypat current filtered lines new n
  # Docker mode owns .env as the INVOKING user (docker compose reads it as them),
  # so writing it through sudo would lock them out; systemd mode's .env is
  # root/service-owned and needs sudo. $su selects the right hand for the write.
  local su="${SUDO:-}"
  [ "${INSTALL_MODE:-}" = "docker" ] && su=""
  secrets="$(read_maybe_sudo "$SECRETS_FILE")" || die "cannot read --secrets file: ${SECRETS_FILE}"
  # Only well-formed KEY=VALUE lines count; comments/blanks in the source are fine
  # and simply ignored. The captured names are safe to print — they are keys.
  declared="$(printf '%s\n' "$secrets" | sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p')"
  if [ -z "$declared" ]; then
    warn "--secrets file has no KEY=VALUE lines — nothing merged (${SECRETS_FILE})"
    return 0
  fi
  keypat="$(printf '%s\n' "$declared" | paste -sd'|' -)"
  # $envfile sits in a directory the core owns, and this runs as root: every
  # touch of that NAME below is written so a link the core planted there cannot
  # steer it (12418agfwfz). The read refuses a link outright: a root `cat`
  # through one would copy any root-readable file (/etc/shadow, another
  # contour's secrets) into this .env, which is then handed to the service account.
  [ -L "$envfile" ] && die "refusing to merge --secrets: ${envfile} is a symlink, not a file — remove it and re-run"
  if [ -e "$envfile" ] && [ ! -f "$envfile" ]; then
    die "refusing to merge --secrets: ${envfile} exists but is not a regular file — remove it and re-run"
  fi
  # iflag=nofollow makes the check above binding rather than advisory: a link
  # swapped in after it fails the open (ELOOP) instead of being read through.
  # A file that exists but cannot be read aborts — merging over "empty" would
  # silently drop every key .env already carried.
  current=""
  if [ -e "$envfile" ]; then
    current="$($su dd if="$envfile" iflag=nofollow status=none 2>/dev/null)" \
      || die "cannot read ${envfile} without following links — refusing to merge --secrets"
  fi
  # Drop the keys we are about to redeclare, and any pre-existing blank lines, so
  # a re-run cannot pile up duplicates or grow a gap on every pass.
  filtered="$(printf '%s\n' "$current" | grep -Ev "^(${keypat})=" | grep -v '^[[:space:]]*$' || true)"
  lines="$(printf '%s\n' "$secrets" | grep -E '^[A-Za-z_][A-Za-z0-9_]*=')"
  new="$(printf '%s\n%s' "$filtered" "$lines")"
  # Never write the secrets THROUGH the name .env. The old form (`install`, then
  # `tee "$envfile"`) opened .env by name twice, so a link planted between those
  # opens sent the merged file — a bot token, a GitHub token — to a path of the
  # core's choosing (12418agfwfz). Instead:
  #   1. create a FRESH file under an unpredictable name in the same directory
  #      with O_CREAT|O_EXCL (bash noclobber on a name that does not exist): an
  #      exclusive create never follows a link, even a dangling one, and never
  #      opens anything that already exists; umask 077 makes it 0600 from birth;
  #   2. stream the content in through that same open — values ride a pipe,
  #      never an argument;
  #   3. hand it to the service account (-h: a link swapped in at the temp name
  #      takes the change on itself), then rename(2) it over .env. rename
  #      replaces the directory ENTRY — a link at .env is replaced, never
  #      followed — and -T stops mv from reading a link to a directory as "move
  #      into it".
  local dir tmp
  dir="$(dirname "$envfile")"
  tmp="${dir}/.env.merge.$(od -An -N8 -tx1 /dev/urandom | tr -d ' \n')"
  if ! printf '%s\n' "$new" | $su bash -c 'umask 077; set -C; exec cat > "$1"' _ "$tmp" 2>/dev/null; then
    $su rm -f "$tmp" 2>/dev/null || true
    die "cannot create a private temp file next to ${envfile} — refusing to merge --secrets"
  fi
  # Hand it to the service account only in systemd mode (docker leaves it with the
  # invoking user). Guarded: the account may not exist yet in a dry run.
  [ "${INSTALL_MODE:-}" = "systemd" ] && [ -n "${SUDO:-}" ] \
    && $SUDO chown -h "${SERVICE_USER}:${SERVICE_USER}" "$tmp" 2>/dev/null || true
  if ! $su mv -f -T "$tmp" "$envfile"; then
    $su rm -f "$tmp" 2>/dev/null || true
    die "cannot move the merged secrets into place at ${envfile}"
  fi
  n="$(printf '%s\n' "$declared" | grep -c . || true)"
  ok "merged ${n} contour secret key(s) into .env: $(printf '%s ' $declared)"
}

# ─── extra secret readers — durable rx access to operator-placed secrets ─────
#
# The install root is the service account's $HOME at mode 0700: by default no
# other account can even traverse it, which is exactly right for a node's own
# secrets. But some contours have a LEGITIMATE external reader — a host-side
# monitor, a backup job — that must read a credential the operator drops under
# $INSTALL_DIR/secrets. A one-off `setfacl` grant does not survive: this install
# chowns/refreshes the tree on every re-run and the auto-updater re-materialises
# the version tree, so an ACL laid by hand silently lapses on the next update
# (a freshness monitor went blind for a day this way, 2026-08-24 — the mask on
# the secrets dir came back `---`, neutralising the reader's entry). The durable
# form is to make the grant DECLARED and reconciled every run, like secrets/repos.
#
# Each declared reader is remembered in /var/lib/<service>/secret-readers
# (root-owned, OUTSIDE the install root the core can rewrite — a process that
# could edit it could hand any host account read of this node's secrets) so a
# later re-run OR the CLI upgrade path re-applies it with no flag. `scripts/agentos`
# reads the same file on every `agentos upgrade`. Reconciliation grants, per
# reader: traverse (--x) on $INSTALL_DIR (descend, not list), and rX + a matching
# default ACL on $INSTALL_DIR/secrets so a freshly-dropped credential is readable
# without re-running. setfacl recomputes the ACL mask to include each named entry,
# so this ALSO repairs a mask:--- a prior chmod on the dir had zeroed.
secret_readers_list_file() { printf '%s/var/lib/%s/secret-readers' "${HOST_PREFIX}" "${SERVICE_NAME}"; }

persist_secret_readers() {
  [ "${#SECRET_READERS[@]}" -gt 0 ] || return 0
  local f dir existing merged
  f="$(secret_readers_list_file)"; dir="$(dirname "$f")"
  $SUDO mkdir -p "$dir"
  existing="$(read_maybe_sudo "$f" 2>/dev/null || true)"
  merged="$(printf '%s\n' "$existing" "${SECRET_READERS[@]}" \
    | sed 's/[[:space:]]//g; /^$/d' | sort -u)"
  printf '%s\n' "$merged" | $SUDO tee "$f" >/dev/null
  $SUDO chmod 0644 "$f"
  $SUDO chown root:root "$f" 2>/dev/null || true
}

reconcile_secret_reader_acls() {
  local f readers secrets_dir u
  f="$(secret_readers_list_file)"
  readers="$(read_maybe_sudo "$f" 2>/dev/null || true)"
  readers="$(printf '%s\n' "$readers" | sed 's/[[:space:]]//g; /^$/d')"
  [ -n "$readers" ] || return 0
  if ! command -v setfacl >/dev/null 2>&1; then
    warn "setfacl not found — cannot reconcile secret-reader ACLs (install the 'acl' package)"
    return 0
  fi
  secrets_dir="$INSTALL_DIR/secrets"
  while IFS= read -r u; do
    [ -n "$u" ] || continue
    case "$u" in *[!a-z0-9_-]*|[!a-z_]*) warn "secret-reader '${u}': not a valid unix account name — skipping"; continue ;; esac
    if [ "$u" = "$SERVICE_USER" ]; then continue; fi
    if ! id "$u" >/dev/null 2>&1; then warn "secret-reader '${u}': no such account on this host — skipping"; continue; fi
    $SUDO setfacl -m "u:${u}:--x" "$INSTALL_DIR" \
      || { warn "secret-reader '${u}': could not grant traverse on ${INSTALL_DIR}"; continue; }
    if $SUDO test -d "$secrets_dir"; then
      $SUDO setfacl -R -m "u:${u}:rX" "$secrets_dir" \
        || warn "secret-reader '${u}': could not grant read on ${secrets_dir}"
      $SUDO setfacl -R -d -m "u:${u}:rX" "$secrets_dir" 2>/dev/null || true
      ok "secret reader ${u}: rX on ${secrets_dir} (+ traverse on ${INSTALL_DIR})"
    else
      ok "secret reader ${u}: traverse on ${INSTALL_DIR} (create ${secrets_dir} for shared secrets)"
    fi
  done <<< "$readers"
}

# Record --usage-group as the root-owned declaration reconcile_usage_group reads
# (and every later `agentos upgrade` re-reads). Written to a fresh name, then
# renamed over: a link at the final name is replaced, never followed.
persist_usage_group() {
  [ -n "$USAGE_GROUP" ] || return 0
  local dir="${HOST_PREFIX}/var/lib/${SERVICE_NAME}" tmp
  plain_dir_ok "$dir" "usage-group declaration directory" || return 1
  $SUDO mkdir -p "$dir"
  tmp="${dir}/.usage-group.$$"
  if ! printf '%s\n' "$USAGE_GROUP" | $SUDO bash -c 'umask 022; set -C; exec cat > "$1"' _ "$tmp" 2>/dev/null \
     || ! $SUDO mv -f -T "$tmp" "${dir}/usage-group"; then
    $SUDO rm -f "$tmp" 2>/dev/null || true
    warn "could not write the usage-group declaration ${dir}/usage-group"
    return 1
  fi
  $SUDO chown root:root "${dir}/usage-group" 2>/dev/null || true
  $SUDO chmod 0644 "${dir}/usage-group"
  ok "usage-group declared: ${USAGE_GROUP} (${dir}/usage-group)"
}

# Resolve the GitHub token from the merged .env, by the operator's chosen key if
# any, else the two gh honours natively. Echoes the value on stdout for a caller
# to capture into a local and pass by environment — it is never logged.
resolve_gh_token() { # resolve_gh_token — echoes the token, or empty
  local key val
  for key in ${GH_TOKEN_KEY:+"$GH_TOKEN_KEY"} GH_TOKEN GITHUB_TOKEN; do
    val="$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null | sed -n "s/^${key}=//p" | tail -1)"
    [ -n "$val" ] && { printf '%s' "$val"; return 0; }
  done
  return 0
}

# Run a command AS the service account, with its install root as $HOME (so gh
# and git read that account's ~/.config/gh and ~/.gitconfig) and GH_TOKEN carried
# in from the caller's ENVIRONMENT — never placed on argv.
run_as_service() { # run_as_service <cmd> [args...]
  if [ "$(id -u)" = 0 ]; then
    HOME="$INSTALL_DIR" runuser -u "$SERVICE_USER" -- "$@"
  else
    $SUDO -u "$SERVICE_USER" --preserve-env=GH_TOKEN env HOME="$INSTALL_DIR" "$@"
  fi
}

# ─── the GitHub CLI ─────────────────────────────────────────────────────────
#
# The minimum gh this node is allowed to run with. Not a preference and not a
# round number: every gh below 2.60 asks GitHub for a Projects (classic) field
# when it edits a pull request, and GitHub answers that with an error, so
# `gh pr edit` fails on EVERY pull request, in a message that names nothing the
# caller did:
#
#   GraphQL: Projects (classic) is being deprecated in favor of the new Projects
#   experience (repository.pullRequest.projectCards)
#
# Editing a PR body is routine work for the agent on this node (the canonical
# `Task:` line, the verification report, the description after a rebase), so a
# node that cannot do it is a broken node — and the failure reads like a missing
# permission, which is the wrong thing to go fix.
#
# Ubuntu 24.04 ships exactly such a gh (2.45.0-1ubuntu0.3). That is why GitHub's
# own apt repo (cli/cli) is the PRIMARY source below and the distro package is a
# last resort: "try the distro first" used to succeed here, report `gh installed
# (apt)`, and leave every new contour with a gh that cannot edit a PR.
GH_MIN_VERSION="2.60.0"

# `gh version 2.45.0 (2024-03-04)` → `2.45.0`. Empty when the text is not gh's.
gh_version_of() { # gh_version_of <`gh --version` output>
  local all; all="$(sed -n 's/^gh version \([0-9][0-9.]*\).*/\1/p' <<<"${1:-}")"
  printf '%s\n' "${all%%$'\n'*}"
}

# Field-by-field numeric compare — `sort -V` is not everywhere, and a string
# compare gets 2.101.0 vs 2.60.0 backwards (which is this host's real pair).
gh_version_ge() { # gh_version_ge <a> <b> → 0 when a >= b
  local a="${1:-}" b="${2:-}" i av bv
  [ -n "$a" ] || return 1
  for i in 1 2 3; do
    av="$(printf '%s' "$a" | cut -d. -f"$i")"; av="${av:-0}"
    bv="$(printf '%s' "$b" | cut -d. -f"$i")"; bv="${bv:-0}"
    case "$av$bv" in *[!0-9]*) return 1 ;; esac
    [ "$av" -gt "$bv" ] && return 0
    [ "$av" -lt "$bv" ] && return 1
  done
  return 0
}

# What a run should do about gh, as a pure function of the version that is
# already on the box. Kept separate from the install path so the rule is
# testable without root, network or apt: see scripts/tests/install-gh.test.sh.
#
# The second defect this pins: an EXISTING gh is not a good gh. The old check
# was `command -v gh && return 0`, so a box that already had 2.45 kept it
# through every re-run and every node update — the one path an operator would
# expect to heal it.
gh_decision() { # gh_decision <installed-version> → ok <v> | upgrade <v> | install
  local v="${1:-}"
  [ -n "$v" ] || { printf 'install\n'; return 0; }
  if gh_version_ge "$v" "$GH_MIN_VERSION"; then printf 'ok %s\n' "$v"; else printf 'upgrade %s\n' "$v"; fi
}

# Empty means "no usable gh": either the command is not there, or it is there
# and cannot say what it is. Asking the BINARY rather than $PATH is deliberate —
# the only thing that matters downstream is the version it reports.
gh_installed_version() { # gh_installed_version → x.y.z, empty when gh is absent
  gh_version_of "$(gh --version 2>/dev/null || true)"
}

# bubblewrap for the Codex sandbox (task 12418agh8ee) — the `bubblewrap` entry
# of the core-dependency list (apps/api/src/core/deps/core-dependencies.ts).
# Codex runs its read-only / workspace-write sandbox through bwrap. Ubuntu 24.04
# sets kernel.apparmor_restrict_unprivileged_userns=1, and there an unconfined
# bwrap cannot create the user namespace it needs ("No permissions to create a
# new namespace") until an AppArmor profile grants `userns` — one production
# node had both done by hand. The node's default sandbox (danger-full-access)
# never uses bwrap, so nothing here stops the run: a gap is a warning, and an
# existing profile is the operator's and is never overwritten. HOST_PREFIX is
# the test suite's stand-in for /.
BWRAP_APPARMOR_PROFILE="/etc/apparmor.d/bwrap"
bwrap_apparmor_profile() { # bwrap_apparmor_profile <bwrap-path>
  cat <<PROFILE
# AgentOS: let bubblewrap create user namespaces for the Codex sandbox where
# kernel.apparmor_restrict_unprivileged_userns=1 (Ubuntu 24.04 and later).
abi <abi/4.0>,
include <tunables/global>
profile bwrap $1 flags=(unconfined) {
  userns,
  include if exists <local/bwrap>
}
PROFILE
}
ensure_bwrap() { # ensure_bwrap — always 0
  local bwrap profile="${HOST_PREFIX:-}${BWRAP_APPARMOR_PROFILE}"
  if ! bwrap="$(command -v bwrap 2>/dev/null)"; then
    if command -v apt-get >/dev/null 2>&1; then
      ${SUDO:-} apt-get -o DPkg::Lock::Timeout=120 install -y -qq bubblewrap >/dev/null 2>&1 || true
    fi
    if ! bwrap="$(command -v bwrap 2>/dev/null)"; then
      warn "bubblewrap is not installed: the Codex sandbox modes read-only/workspace-write will not start (the default danger-full-access does not need it)"
      return 0
    fi
    ok "bubblewrap installed (Codex sandbox)"
  fi
  [ "$(cat "${HOST_PREFIX:-}/proc/sys/kernel/apparmor_restrict_unprivileged_userns" 2>/dev/null)" = 1 ] || return 0
  [ -d "${HOST_PREFIX:-}/etc/apparmor.d" ] || return 0
  [ -e "$profile" ] && return 0
  if ! bwrap_apparmor_profile "$bwrap" | ${SUDO:-} tee "$profile" >/dev/null 2>&1; then
    warn "could not write ${BWRAP_APPARMOR_PROFILE}: bubblewrap cannot create user namespaces here, so the Codex sandbox modes read-only/workspace-write will not start"
    return 0
  fi
  if command -v apparmor_parser >/dev/null 2>&1 && ${SUDO:-} apparmor_parser -r "$profile" >/dev/null 2>&1; then
    ok "bubblewrap may create user namespaces (AppArmor profile ${BWRAP_APPARMOR_PROFILE})"
  else
    warn "wrote ${BWRAP_APPARMOR_PROFILE} but could not load it — run: apparmor_parser -r ${BWRAP_APPARMOR_PROFILE}"
  fi
  return 0
}

# Declare GitHub's own apt source (cli/cli) — the source that actually carries a
# current gh. Every step used to end in `|| true`, which made a failure here
# invisible: the only symptom was gh missing, or gh silently staying old. Now
# each half that can fail says so once, and the caller decides.
add_gh_apt_repo() {
  local keyring=/usr/share/keyrings/githubcli-archive-keyring.gpg
  if ! curl -fsSL https://cli.github.com/packages/githubcli-archive-keyring.gpg 2>/dev/null \
       | $SUDO tee "$keyring" >/dev/null 2>&1; then
    warn "could not fetch the GitHub CLI signing key from cli.github.com"
    return 1
  fi
  $SUDO chmod go+r "$keyring" 2>/dev/null || true
  if ! echo "deb [arch=$(dpkg --print-architecture) signed-by=$keyring] https://cli.github.com/packages stable main" \
       | $SUDO tee /etc/apt/sources.list.d/github-cli.list >/dev/null 2>&1; then
    warn "could not declare the GitHub CLI apt source"
    return 1
  fi
  $SUDO apt-get -o DPkg::Lock::Timeout=120 update -qq >/dev/null 2>&1 || true
  return 0
}

# Ensure a WORKING GitHub CLI is present — the acceptance is `gh pr view/checks`
# and `gh pr edit`, which needs the binary at >= $GH_MIN_VERSION, not just a
# token. Primary source: GitHub's own apt repo. The distro package is tried only
# when that repo could not be reached at all, and never silences the version
# rule. Degrades to a warning rather than failing the install (git-over-https
# still works through the credential helper) — but the warning now NAMES the
# version that came out, so a contour born with an unusable gh says so.
ensure_gh() {
  local have decision
  have="$(gh_installed_version)"
  decision="$(gh_decision "$have")"
  case "$decision" in
    ok\ *)
      return 0 ;;
    upgrade\ *)
      info "gh ${have} is below ${GH_MIN_VERSION} — 'gh pr edit' fails on every PR with it; upgrading from cli.github.com" ;;
    *)
      info "installing the GitHub CLI from cli.github.com" ;;
  esac

  if add_gh_apt_repo; then
    $SUDO apt-get -o DPkg::Lock::Timeout=120 install -y -qq gh >/dev/null 2>&1 || true
    have="$(gh_installed_version)"
    if [ -n "$have" ] && gh_version_ge "$have" "$GH_MIN_VERSION"; then
      ok "gh ${have} (cli.github.com)"
      return 0
    fi
  fi

  # Last resort, and only when there is NO gh at all: the distro package is
  # known to be older than the minimum on Ubuntu 24.04, so it can never satisfy
  # the rule — it is strictly better than nothing (`gh pr view/checks` work),
  # and strictly worse than what the repo above would have given us.
  if [ -z "$have" ]; then
    $SUDO apt-get -o DPkg::Lock::Timeout=120 install -y -qq gh >/dev/null 2>&1 || true
    have="$(gh_installed_version)"
  fi

  if [ -z "$have" ]; then
    warn "could not install gh — 'gh pr view/checks' stays unavailable until it is; git over https still works"
    return 0
  fi
  warn "gh ${have} is below ${GH_MIN_VERSION}: 'gh pr edit' will fail on every PR (Projects classic). Install a current gh from https://cli.github.com and re-run."
  return 0
}

# Lay down the contour's checkouts under the instance and authenticate gh/git to
# them, all as the service account. Clones/fetches are best-effort per repo: one
# unreachable repo must not abort the install or the others.
setup_contour_repos() {
  [ "${#CONTOUR_REPOS[@]}" -gt 0 ] || return 0
  step "Contour repos"
  ensure_gh
  local token reposdir="$INSTALL_DIR/repos" url name
  token="$(resolve_gh_token)"
  if [ -z "$token" ]; then
    warn "no GitHub token in .env (looked for ${GH_TOKEN_KEY:+${GH_TOKEN_KEY}, }GH_TOKEN, GITHUB_TOKEN)"
    warn "repos will be attempted unauthenticated — declare the token in --secrets for private repos"
  fi
  # Same guard as the signal directories, and this site needs it MORE. There is
  # no race to win here: the installer has just blocked in wait_healthz until the
  # core answered, and there is no `systemctl stop` anywhere in the install path,
  # so on a re-run the core is live and running while root does this. It owns
  # $INSTALL_DIR; it can point `repos` wherever it likes and be certain root will
  # arrive.
  #
  # `return 0`, not a skipped chown: the clone loop below writes into
  # $reposdir/$name, so continuing would clone THROUGH the link — root creating
  # trees wherever it points. `return`, never `die`: a refusal must not abort an
  # otherwise healthy install, exactly as in create_signal_dirs.
  plain_dir_ok "$reposdir" "contour repos directory" || return 0
  $SUDO mkdir -p "$reposdir"
  # -h for the same reason it is on the signal directories: it cannot follow a
  # link, so if one is planted between the guard and here, the ownership change
  # lands on the link and not on what it names.
  $SUDO chown -h "${SERVICE_USER}:${SERVICE_USER}" "$reposdir"
  # Authenticate git to GitHub via gh's credential helper, once, for the account.
  # GH_TOKEN is exported into run_as_service's environment — never onto its argv.
  if [ -n "$token" ] && command -v gh >/dev/null 2>&1; then
    if GH_TOKEN="$token" run_as_service gh auth setup-git >/dev/null 2>&1; then
      ok "gh auth setup-git configured for ${SERVICE_USER}"
    else
      warn "gh auth setup-git failed — check the token's scope (repo, read:org)"
    fi
  fi
  for url in "${CONTOUR_REPOS[@]}"; do
    name="$(basename "${url%.git}")"
    if [ -d "$reposdir/$name/.git" ]; then
      if GH_TOKEN="$token" run_as_service git -C "$reposdir/$name" fetch --all --prune >/dev/null 2>&1; then
        ok "fetched ${name}"
      else
        warn "git fetch ${name} failed — check the token or the URL"
      fi
    else
      if GH_TOKEN="$token" run_as_service git clone "$url" "$reposdir/$name" >/dev/null 2>&1; then
        # A checkout that did not exist when the node booted: the node reads its
        # context registry once, at boot, so this clone is invisible to it until
        # the next start. adopt_contour_changes restarts on this count.
        CONTOUR_REPOS_NEW=$((CONTOUR_REPOS_NEW + 1))
        ok "cloned ${name} → ${reposdir}/${name}"
      else
        warn "git clone ${name} failed — check the token or the URL (${url})"
      fi
    fi
  done
}

# ─── adopting what a run changed (systemd) ──────────────────────────────────
#
# The node reads .env (EnvironmentFile=) and its context registry exactly once,
# at boot. `systemctl enable --now` starts a STOPPED unit and does nothing to a
# running one, and the contour repos are cloned only after the node has already
# answered /healthz. So a re-run over a live node used to merge new secrets into
# .env and clone the context checkout, report both as done — and leave the node
# running on the old environment with no idea the checkout exists (no
# `[contexts]` line, MainPID unchanged) until someone ran `systemctl restart` by
# hand. That is not a race; it happened every time (ClickUp 12418agfwfr). The
# same holds on a very first install that passes --repo: the clone lands after
# the boot that read the registry.
#
# The rule: restart the unit once, at the end, when this run changed something
# the running process read at boot — its config (the .env contents or the unit
# file) while it was already running, or a checkout that did not exist at boot.
# A re-run that changed nothing does not bounce the node.
CONTOUR_REPOS_NEW=0

# A digest of what the running process read at boot: the .env contents (order-
# insensitive — write_env_systemd and the secrets merge re-emit the same keys in
# a different order without changing anything) plus the rendered unit and the
# release the `current` link points at. Only a hash leaves this function; the
# .env values it covers are never printed.
node_config_fingerprint() { # node_config_fingerprint → sha256 hex
  {
    read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null \
      | grep -Ev '^[[:space:]]*(#|$)' | LC_ALL=C sort || true
    echo "--- unit"
    read_maybe_sudo "${HOST_PREFIX}/etc/systemd/system/${SERVICE_NAME}.service" 2>/dev/null || true
    echo "--- current"
    ${SUDO:-} readlink "$INSTALL_DIR/current" 2>/dev/null || true
  } | sha256sum | cut -d' ' -f1
}

# Pure decision, testable without a box: scripts/tests/install-restart.test.sh.
restart_decision() { # restart_decision <was-active 0|1> <config-changed 0|1> <new-checkouts N> → none | restart <reason>
  local was_active="$1" changed="$2" new="${3:-0}" why=""
  case "$new" in ''|*[!0-9]*) new=0 ;; esac
  [ "$was_active" = 1 ] && [ "$changed" = 1 ] && why="config changed under the running node"
  if [ "$new" -gt 0 ]; then
    why="${why:+${why}; }${new} contour checkout(s) cloned after boot"
  fi
  if [ -n "$why" ]; then echo "restart ${why}"; else echo "none"; fi
}

# What the node said about AGENTOS_REPO_DIR in the log written since the restart.
# Reads the log chunk on stdin → adopted | not-a-checkout | registry-kept | silent
adoption_verdict() {
  local chunk; chunk="$(cat)"
  if grep -q '\[contexts\] adoption: AGENTOS_REPO_DIR adopted' <<<"$chunk"; then echo adopted
  elif grep -q '\[contexts\] adoption: AGENTOS_REPO_DIR=.* is not a git checkout' <<<"$chunk"; then echo not-a-checkout
  elif grep -q '\[contexts\] bootstrap:' <<<"$chunk"; then echo registry-kept
  else echo silent
  fi
}

# Restart when restart_decision says so, gate on health, and read the verdict on
# AGENTOS_REPO_DIR out of the node's own log (the unit appends to logs/node.log,
# not the journal).
adopt_contour_changes() { # adopt_contour_changes <was-active 0|1> <fingerprint-before>
  local was_active="$1" before="$2" changed=0 decision log offset repo_dir verdict
  [ "$(node_config_fingerprint)" = "$before" ] || changed=1
  decision="$(restart_decision "$was_active" "$changed" "$CONTOUR_REPOS_NEW")"
  [ "$decision" = none ] && return 0
  step "Restart to adopt this run's changes"
  info "${decision#restart }"
  log="$INSTALL_DIR/logs/node.log"
  offset="$($SUDO stat -c %s "$log" 2>/dev/null || echo 0)"
  $SUDO systemctl restart "$SERVICE_NAME"
  # `systemctl restart` returns once the new process is started, and /healthz
  # below is then answered by the new process only.
  wait_healthz || { $SUDO tail -n 50 "$log" 2>/dev/null || true; die "node did not become healthy after the restart"; }
  ok "node restarted and healthy"
  repo_dir="$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null | sed -n 's/^AGENTOS_REPO_DIR=//p' | tail -1 || true)"
  [ -n "$repo_dir" ] || return 0
  verdict="$({ $SUDO tail -c "+$((offset + 1))" "$log" 2>/dev/null || true; } | adoption_verdict)"
  case "$verdict" in
    adopted)        ok "context adopted: ${repo_dir}" ;;
    registry-kept)  info "the node already has a context — AGENTOS_REPO_DIR (${repo_dir}) is adopted only into an empty registry" ;;
    not-a-checkout) warn "the node skipped AGENTOS_REPO_DIR=${repo_dir}: not a git checkout — check the --repo clone above" ;;
    *)              warn "no [contexts] line in ${log} after the restart — check: grep '\[contexts\]' ${log}" ;;
  esac
}

# Dry-run hooks for scripts/tests/install-restart.test.sh — same early-exit
# contract as AGENTOS_PRINT_MODE below: no machine, network or root touched.
if [ -n "${AGENTOS_PRINT_RESTART_DECISION:-}" ]; then
  restart_decision "${AGENTOS_TEST_WAS_ACTIVE:-0}" "${AGENTOS_TEST_CONFIG_CHANGED:-0}" "${AGENTOS_TEST_NEW_CHECKOUTS:-0}"
  exit 0
fi
if [ -n "${AGENTOS_PRINT_ADOPTION:-}" ]; then
  adoption_verdict
  exit 0
fi
if [ -n "${AGENTOS_PRINT_CONFIG_FINGERPRINT:-}" ]; then
  HOST_PREFIX="$AGENTOS_PRINT_CONFIG_FINGERPRINT"   # the hook's value is the stand-in for /
  SUDO=""
  node_config_fingerprint
  exit 0
fi

# ─── install mode ───────────────────────────────────────────────────────────
#
# Bare metal is the DEFAULT channel. Not a preference: on a box created a
# minute ago the provider's own first boot still holds the dpkg lock, and
# get.docker.com's internal apt-get does not wait for it — installing a docker
# daemon first is a race the user did not sign up for. The systemd path needs
# nothing but apt (which does wait, see install_systemd) plus a tarball.
#
# Docker remains a first-class channel: opt-in with --docker, and selected
# automatically by the flags only the compose run profile can honour, so an
# existing command line asking for a tunnel or a pinned image keeps working.
#
# A RE-RUN NEVER CHANGES CHANNEL BY ITSELF. Re-running the installer is
# advertised as safe, and this flip must not turn that into "systemd unit
# raised next to your running container": same port, same bot token, two
# getUpdates consumers, one 409 loop. An existing docker install therefore
# keeps docker unless --no-docker is passed explicitly.
if [ -z "$INSTALL_MODE" ]; then
  if [ -n "$TUNNEL_TOKEN" ] || [ "$HTTPS_MODE" = "quick" ] || \
     [ -n "$IMAGE_REF" ] || [ "$CHANNEL" != "stable" ]; then
    INSTALL_MODE="docker"
    info "docker mode: --tunnel-token/--quick/--channel/--image are container-profile only"
  elif [ -f "$INSTALL_DIR/$COMPOSE_FILE" ] || \
       grep -qs '^AGENTOS_IMAGE=' "$INSTALL_DIR/.env"; then
    INSTALL_MODE="docker"
    info "existing Docker install in $INSTALL_DIR — staying on the container profile (--no-docker migrates)"
  else
    INSTALL_MODE="systemd"
  fi
fi

# The shared usage store is a systemd-host arrangement (a root-owned /var/lib
# root and a unit drop-in); a container shares it through a volume instead.
if [ "$INSTALL_MODE" = "docker" ] && [ -n "$USAGE_GROUP" ]; then
  die "--usage-group is systemd-mode only (a docker node shares the usage store through a volume)"
fi

# Answer "which channel would this command pick?" without touching the machine.
# scripts/tests/install-mode.test.sh drives the whole matrix through it, and it
# is a straight answer to give a user who is about to re-run the installer on a
# node they inherited.
if [ -n "${AGENTOS_PRINT_MODE:-}" ]; then
  echo "$INSTALL_MODE"
  exit 0
fi

# What a run should do about VERSIONS, as a pure function of (channel, what is
# already installed, --upgrade). Kept separate from the install path so the rule
# is testable without root, network or a box: see scripts/tests/install-upgrade.test.sh.
#
# The rule (#106): a re-run over an existing install refreshes config but never
# moves the version on its own. Moving versions belongs to `agentos upgrade`,
# which snapshots the database first and leaves a rollback pointer; this script
# does neither, so following the channel silently would run new migrations on
# live data with no way back.
version_decision() { # version_decision <channel-tag> <installed-tag> <allow-upgrade> → install|keep|upgrade
  local channel="$1" installed="$2" allow="$3"
  if [ -z "$installed" ]; then printf 'install %s\n' "$channel"; return 0; fi
  if [ "$installed" = "$channel" ]; then printf 'install %s\n' "$channel"; return 0; fi
  if [ "$allow" = "1" ]; then printf 'upgrade %s %s\n' "$installed" "$channel"; return 0; fi
  printf 'keep %s\n' "$installed"
}

if [ -n "${AGENTOS_PRINT_VERSION_DECISION:-}" ]; then
  version_decision "${AGENTOS_TEST_CHANNEL_TAG:-}" "${AGENTOS_TEST_INSTALLED_TAG:-}" "$ALLOW_UPGRADE"
  exit 0
fi

# "What would this box do about gh?" — the rule alone, as a pure function of the
# installed version, without root, apt or network. Same early-exit contract as
# the print hooks around it; driven by scripts/tests/install-gh.test.sh.
if [ -n "${AGENTOS_PRINT_GH_DECISION:-}" ]; then
  gh_decision "$(gh_version_of "${AGENTOS_TEST_GH_VERSION:-}")"
  exit 0
fi

# The same question asked of the REAL ensure_gh: it runs here against whatever
# `gh`/`apt-get`/`curl`/`dpkg`/`tee` the caller put on $PATH, so the suite can
# assert the ORDER of the sources (cli/cli first, distro last) and what each
# outcome reports, which is where both defects lived. Prints ensure_gh's own
# output, then the version it left behind.
# Test hook: run the REAL ensure_bwrap against the stub `bwrap`/`apt-get`/
# `apparmor_parser`/`tee` on $PATH, with the value as the stand-in for /.
# Driven by scripts/tests/install-bwrap.test.sh — no root, apt or kernel.
if [ -n "${AGENTOS_PRINT_BWRAP_PLAN:-}" ]; then
  SUDO="${SUDO:-}"
  HOST_PREFIX="$AGENTOS_PRINT_BWRAP_PLAN"
  _bw_rc=0
  ensure_bwrap || _bw_rc=$?
  echo "rc=${_bw_rc}"
  exit 0
fi

if [ -n "${AGENTOS_PRINT_GH_PLAN:-}" ]; then
  SUDO="${SUDO:-}"                       # not resolved this early; every call tolerates empty
  _gh_rc=0
  ensure_gh || _gh_rc=$?                 # `|| rc=$?` and not a bare call: `set -e` would take
                                         # a non-zero ensure_gh out before the report is printed,
                                         # and "never aborts the install" is one of the assertions
  echo "rc=${_gh_rc}"
  echo "gh=$(gh_installed_version)"
  exit 0
fi

# Multi-instance is a bare-metal capability today. Docker mode keys everything —
# project name, volume, published port — off one compose file per host, so
# honouring --user there would need a second compose project, not a second flag.
# Fail loudly instead of installing something that quietly collides.
if [ "$INSTALL_MODE" = "docker" ] && { [ "$SERVICE_USER" != "agentos" ] || [ "$PORT" != "8787" ]; }; then
  die "--user/--port are systemd-mode only today — drop --docker, or run the second instance bare metal"
fi

# "Where would this command line install to?" — answered without touching the
# machine, same contract as AGENTOS_PRINT_MODE above.
# scripts/tests/install-identity.test.sh drives the matrix through it.
if [ -n "${AGENTOS_PRINT_IDENTITY:-}" ]; then
  echo "${SERVICE_USER}|${INSTALL_DIR}|${SERVICE_NAME}|${PORT}"
  exit 0
fi

# The instance label the core prints in front of its owner-facing alerts
# (`[<label>/routine:foo] error: ...`, apps/api/src/core/instance-label.ts).
# Several named instances share one host, so the machine hostname would sign an
# agentos-aos failure with the box's name (agentos-hub) - 12418agfrm8. A named
# instance is written its unit name as an explicit AGENTOS_INSTANCE; the default
# unit `agentos` is the only instance on its box, where the hostname already
# says the right thing, so it gets no key. Dry-run: AGENTOS_PRINT_INSTANCE.
default_instance_label() {
  if [ "$SERVICE_NAME" != "agentos" ]; then echo "$SERVICE_NAME"; fi
}
if [ -n "${AGENTOS_PRINT_INSTANCE:-}" ]; then
  echo "instance=$(default_instance_label)"
  exit 0
fi

# ─── install passport: where this node came from ────────────────────────────
#
# A node asked "where was I installed from?" used to guess (12418agjuhx): the
# release tree carries the core, not the install.sh run that laid it down, so
# the bot found the public repo only when a person named it and still could not
# confirm it. The installer therefore leaves a small, secret-free JSON file in
# the node's data dir — the one place the running core already reads — and the
# core serves it to the agent (system_get_status → install, agentos_docs topic
# `install`) and to the owner (/status).
#
# The passport is a fact about the INSTALL, not about the running version:
#   - `installed` is written once, by the run that created the install, and every
#     later run carries it over from the previous passport. A run over an install
#     that predates the passport did NOT create it and cannot know who did, so it
#     writes `installed: null` (unknown) rather than its own version and date:
#     the field is carried over forever, so a wrong value would never heal;
#   - `last_run` is rewritten by every run (a re-run, a contour backfill);
#   - the version the node runs NOW is the core's own build info — `agentos
#     upgrade` and the autoupdate timer move it without this script.
# It never holds a token, an admin id or anything from .env.
#
# Where it came from: install.sh is downloaded and then run, so the script cannot
# see its own URL. The default is the documented one; a wrapper that fetched it
# elsewhere (cloud-init, a mirror, the agent-install prompt) says so through
# AGENTOS_INSTALLER_URL and AGENTOS_INSTALL_VIA.
INSTALLER_URL_DEFAULT="https://raw.githubusercontent.com/try-agent-os/agentos/main/install.sh"
RELEASE_REPO="try-agent-os/agentos"

install_passport_path() { echo "$INSTALL_DIR/data/install-passport.json"; }

# The human behind this run: the account that typed `sudo`, else whoever runs it.
install_actor() {
  if [ -n "${SUDO_USER:-}" ] && [ "${SUDO_USER}" != "root" ]; then echo "$SUDO_USER"; return; fi
  id -un 2>/dev/null || echo "unknown"
}

# render_install_passport <version> <previous passport JSON or empty> <existing install 0|1>
#   -> JSON on stdout.
# Pure apart from the clock and the host name, both overridable for tests
# (AGENTOS_TEST_NOW, AGENTOS_TEST_HOST). A previous passport that is not valid
# JSON is ignored, never fatal: the install must not die on a damaged file.
render_install_passport() {
  local version="$1" previous="$2" existing="${3:-0}" now host by cli prev_installed="null"
  now="${AGENTOS_TEST_NOW:-$(date -u +%Y-%m-%dT%H:%M:%SZ)}"
  host="${AGENTOS_TEST_HOST:-$(hostname 2>/dev/null || echo unknown)}"
  by="$(install_actor)"
  cli="$SERVICE_NAME"
  if [ -n "$previous" ]; then
    prev_installed="$(jq -c '.installed // null' <<<"$previous" 2>/dev/null || echo null)"
    [ -n "$prev_installed" ] || prev_installed="null"
  fi
  jq -n \
    --arg installer "${AGENTOS_INSTALLER_URL:-$INSTALLER_URL_DEFAULT}" \
    --arg via "${AGENTOS_INSTALL_VIA:-install.sh}" \
    --arg release_repo "$RELEASE_REPO" \
    --arg channel "$CHANNEL" \
    --arg mode "$INSTALL_MODE" \
    --arg host "$host" \
    --arg user "$SERVICE_USER" \
    --arg unit "${SERVICE_NAME}.service" \
    --arg dir "$INSTALL_DIR" \
    --arg port "$PORT" \
    --arg cli "$cli" \
    --arg version "$version" \
    --arg now "$now" \
    --arg by "$by" \
    --arg existing "$existing" \
    --argjson prev "$prev_installed" '
    {
      schema: 1,
      source: { installer: $installer, via: $via, release_repo: $release_repo },
      channel: $channel,
      mode: $mode,
      host: $host,
      service_user: $user,
      unit: $unit,
      install_dir: $dir,
      port: ($port | tonumber),
      cli: $cli,
      installed: (if ($prev | type) == "object" and ($prev.at // "") != ""
                  then $prev
                  elif $existing == "1" then null
                  else { version: $version, at: $now, by: $by } end),
      last_run: { version: $version, at: $now, by: $by }
    }'
}

# Write the passport into the data dir. Best effort: a passport that cannot be
# written costs the node its answer to "where am I from", never the install.
write_install_passport() { # write_install_passport <version> <existing install 0|1>
  local file previous body
  file="$(install_passport_path)"
  previous="$(read_maybe_sudo "$file" 2>/dev/null || true)"
  if ! body="$(render_install_passport "$1" "$previous" "${2:-0}")"; then
    warn "install passport: could not be rendered (jq?) — the node will not know where it came from"
    return 0
  fi
  ${SUDO:-} mkdir -p "$(dirname "$file")" 2>/dev/null || true
  if printf '%s\n' "$body" | ${SUDO:-} tee "$file" >/dev/null 2>&1; then
    ${SUDO:-} chmod 0644 "$file" 2>/dev/null || true
    ok "install passport → ${file}"
  else
    warn "install passport: could not write ${file}"
  fi
}

# Is <port> already promised to ANOTHER AgentOS instance on this host? A second
# instance is the same script with another --user; picking a port a stopped
# neighbour owns is not caught by a listener probe, and the two units then fight
# for it on the next boot. Reads each agentos*.service unit's EnvironmentFile and
# its PORT=; the instance's own unit is skipped. Prints the neighbour's unit name.
port_claimed_by_other_instance() { # port_claimed_by_other_instance <port>
  local want="$1" unit envf p units_dir="${HOST_PREFIX}/etc/systemd/system"
  for unit in "$units_dir"/agentos*.service; do
    [ -e "$unit" ] || continue
    case "$(basename "$unit")" in
      *-autoupdate.service|"${SERVICE_NAME}.service") continue ;;
    esac
    envf="$(sed -n '/^EnvironmentFile=/{s/^EnvironmentFile=-\{0,1\}//p;q;}' "$unit" 2>/dev/null || true)"
    [ -n "$envf" ] || continue
    [ "$envf" = "$INSTALL_DIR/.env" ] && continue
    p="$(read_maybe_sudo "${HOST_PREFIX}${envf}" 2>/dev/null | sed -n 's/^PORT=//p' | tail -1 || true)"
    if [ "$p" = "$want" ]; then basename "$unit" .service; return 0; fi
  done
  return 1
}

# Does something listen on <port>? AGENTOS_TEST_LISTENING_PORTS (a space-separated
# list) replaces the probe for scripts/tests/install-passport.test.sh: no socket
# on the machine that runs the suite decides its result.
port_listener_here() { # port_listener_here <port>
  if [ -n "${AGENTOS_TEST_LISTENING_PORTS+x}" ]; then
    case " ${AGENTOS_TEST_LISTENING_PORTS} " in *" $1 "*) return 0 ;; *) return 1 ;; esac
  fi
  [ -z "${AGENTOS_TEST_SKIP_LISTEN_PROBE:-}" ] && port_in_use "$1"
}

# The hint of a refusal: the nearest port above <port> this script would accept,
# so the command it suggests is not refused in turn. Prints ", e.g. --port N", or
# nothing when no port above it is free.
free_port_hint() { # free_port_hint <port>
  local p
  for ((p = $1 + 1; p <= 65535; p++)); do
    port_claimed_by_other_instance "$p" >/dev/null && continue
    port_listener_here "$p" && continue
    printf ', e.g. --port %s' "$p"
    return 0
  done
}

# A FRESH systemd instance refuses a port that is taken — by a listener or by a
# neighbour instance's .env. A re-run of an existing install keeps its own port
# (it is the listener), so the check only applies when this root has no .env yet.
check_instance_port_free() {
  local owner
  [ -n "$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null || true)" ] && return 0
  if owner="$(port_claimed_by_other_instance "$PORT")"; then
    die "--port ${PORT} is already the port of ${owner} on this host — pick another one$(free_port_hint "$PORT")"
  fi
  if port_listener_here "$PORT"; then
    die "--port ${PORT}: something already listens on it — pick a free port$(free_port_hint "$PORT")"
  fi
  return 0
}

# "What passport would this run write?" — answered without touching the machine.
# AGENTOS_PRINT_PASSPORT_PREV names a file holding a PREVIOUS passport (unset for
# a fresh install); AGENTOS_PRINT_PASSPORT_EXISTING=1 says the install was already
# there. Driven by scripts/tests/install-passport.test.sh.
if [ -n "${AGENTOS_PRINT_PASSPORT:-}" ]; then
  _prev=""
  [ -n "${AGENTOS_PRINT_PASSPORT_PREV:-}" ] && _prev="$(cat "$AGENTOS_PRINT_PASSPORT_PREV")"
  render_install_passport "${AGENTOS_TEST_TAG:-v0.0.0-dryrun}" "$_prev" "${AGENTOS_PRINT_PASSPORT_EXISTING:-0}"
  exit 0
fi
# "Would a fresh instance with this --port be refused?" — exit code and message
# only. The hook's value is the stand-in for / (its etc/systemd/system holds the
# neighbours' units).
if [ -n "${AGENTOS_PRINT_PORT_CHECK:-}" ]; then
  HOST_PREFIX="$AGENTOS_PRINT_PORT_CHECK"
  SUDO="${SUDO:-}"
  AGENTOS_TEST_SKIP_LISTEN_PROBE=1
  check_instance_port_free
  echo "port=${PORT} free"
  exit 0
fi

# ─── host authority: the sudoers drop-in ─────────────────────────────────────
#
# install_selfmgmt_sudoers (systemd path) drops a file at
# /etc/sudoers.d/<user>-selfmgmt. What it grants is one knob, and the DEFAULT is
# full: `<user> ALL=(ALL) NOPASSWD: ALL`.
#
# Why full by default. AgentOS is an operator — the thing people install it to do
# is administer the box it runs on: edit a config under /etc, restart a
# neighbouring service, read a journal, install a package. A scoped grant does
# not make that safe, it makes it fail HALFWAY: the agent gets far enough to be
# trusted with the task and then dead-ends on a permission it was never given,
# and the human is back in the loop for the last step. The node also runs its
# sessions with the harness's bypass-equivalent permission mode (see
# apps/api/src/core/harness/acp-harnesses.ts) — an agent that may run any command
# but may not become root is not a security boundary, it is a limp.
#
# This is a REAL grant of the whole host to a software agent, and it is opt-out,
# not opt-in. `--scoped-sudo` selects the old narrow drop-in instead: NOPASSWD on
# exactly three commands against its OWN unit (restart, status, journal) and
# nothing else on the box. Pick it when the node shares a host with something it
# must not be able to touch. On a machine installed FOR AgentOS, the default is
# the honest setting.
#
# Either body carries absolute binary paths (a sudoers requirement — a bare name
# would let $PATH decide which `systemctl` runs) and, in the scoped form, matches
# the unit token exactly, so a neighbour instance's unit (agentos-<other>) can
# never satisfy the rules. render_selfmgmt_sudoers is a pure function of
# (user, unit, scope) so the exact drop-in body is testable without root — see
# AGENTOS_PRINT_SUDOERS below and scripts/tests/install-sudoers.test.sh.
#
# The scoped journal is NOT `journalctl -u <unit> *` (12418agk010). journalctl
# merges repeated `-u` (and `--unit=`, `-M`, `-D`, `--file`, positional matches),
# so the wildcard let the account append `-u agentos-<neighbour>` and read the
# neighbour's journal. The grant names a ROOT-OWNED wrapper instead
# (/usr/local/libexec/<unit>/journal, render_scoped_journal_wrapper): it pins
# `-u <unit>`, forces `--no-pager`, and re-emits only an allowlist of read
# options with checked values; anything else is refused before journalctl runs.
# The two systemctl commands carry `noexec`, so a pager they open cannot spawn
# a shell (`!sh` in less) as root.
scoped_journal_wrapper_path() { echo "/usr/local/libexec/$1/journal"; }
# A sudoers alias name for <unit>: uppercase, `_` → `__`, `-` → `_D`, so two
# units never map to one alias (a duplicate alias across drop-ins breaks sudo).
sudoers_alias_token() { local t="$1"; t="${t//_/__}"; t="${t//-/_D}"; echo "${t^^}"; }
render_scoped_journal_wrapper() { # render_scoped_journal_wrapper <unit> → wrapper body on stdout
  local unit="$1"
  cat <<EOF
#!/bin/sh
# AgentOS scoped journal reader for ${unit}.service (install.sh --scoped-sudo).
# Written by install.sh as root:root 0755 — do NOT edit by hand. The sudoers
# drop-in lets the instance run THIS file as root; it reads ${unit}'s journal and
# nothing else: the unit is pinned, the pager is off, and only the options below
# pass (each value checked). Another -u/--unit, -M, -D, --file, --root, -k or a
# positional match is refused before journalctl runs.
set -u
PATH=/usr/sbin:/usr/bin:/sbin:/bin
export PATH
unset SYSTEMD_PAGER SYSTEMD_LESS PAGER LESS LESSOPEN LESSCLOSE 2>/dev/null || true
refuse() { echo "journal: \$1 (only ${unit}'s journal is readable here)" >&2; exit 2; }
num() { case "\$1" in ''|*[!0-9]*) refuse "not a number: \$1" ;; esac; }
when() { case "\$1" in ''|*[!0-9A-Za-z\\ :.+-]*) refuse "bad time: \$1" ;; esac; }
prio() { case "\$1" in ''|*[!a-z0-9.]*) refuse "bad priority: \$1" ;; esac; }
boot() { case "\$1" in ''|*[!0-9a-f-]*|?*-*) refuse "bad boot id: \$1" ;; esac; }
fmt() {
  case "\$1" in
    short|short-full|short-iso|short-iso-precise|short-precise|short-monotonic|short-unix|short-delta|verbose|export|json|json-pretty|json-sse|json-seq|cat|with-unit) ;;
    *) refuse "bad output format: \$1" ;;
  esac
}
n=\$#
take() { [ "\$n" -gt 0 ] || refuse "\$1 needs a value"; }
while [ "\$n" -gt 0 ]; do
  a="\$1"; shift; n=\$((n-1))
  case "\$a" in
    -n|--lines) take "\$a"; v="\$1"; shift; n=\$((n-1)); num "\$v"; set -- "\$@" "--lines=\$v" ;;
    --lines=*) num "\${a#*=}"; set -- "\$@" "\$a" ;;
    -S|--since) take "\$a"; v="\$1"; shift; n=\$((n-1)); when "\$v"; set -- "\$@" "--since=\$v" ;;
    --since=*) when "\${a#*=}"; set -- "\$@" "\$a" ;;
    -U|--until) take "\$a"; v="\$1"; shift; n=\$((n-1)); when "\$v"; set -- "\$@" "--until=\$v" ;;
    --until=*) when "\${a#*=}"; set -- "\$@" "\$a" ;;
    -p|--priority) take "\$a"; v="\$1"; shift; n=\$((n-1)); prio "\$v"; set -- "\$@" "--priority=\$v" ;;
    --priority=*) prio "\${a#*=}"; set -- "\$@" "\$a" ;;
    -o|--output) take "\$a"; v="\$1"; shift; n=\$((n-1)); fmt "\$v"; set -- "\$@" "--output=\$v" ;;
    --output=*) fmt "\${a#*=}"; set -- "\$@" "\$a" ;;
    -g|--grep) take "\$a"; v="\$1"; shift; n=\$((n-1)); set -- "\$@" "--grep=\$v" ;;
    --grep=*) set -- "\$@" "\$a" ;;
    -b|--boot) set -- "\$@" "--boot" ;;
    --boot=*) boot "\${a#*=}"; set -- "\$@" "\$a" ;;
    -f|--follow) set -- "\$@" "--follow" ;;
    -r|--reverse) set -- "\$@" "--reverse" ;;
    -q|--quiet) set -- "\$@" "--quiet" ;;
    -x|--catalog) set -- "\$@" "--catalog" ;;
    -a|--all) set -- "\$@" "--all" ;;
    --no-hostname|--utc|--no-tail) set -- "\$@" "\$a" ;;
    *) refuse "option not allowed: \$a" ;;
  esac
done
exec /usr/bin/journalctl --no-pager -u ${unit} "\$@"
EOF
}
render_selfmgmt_sudoers() { # render_selfmgmt_sudoers <user> <unit> [scope] → drop-in body on stdout
  local user="$1" unit="$2" scope="${3:-full}"
  if [ "$scope" = "selfmgmt" ]; then
    local alias wrapper
    alias="AGENTOS_SELFMGMT_$(sudoers_alias_token "$unit")_SYSTEMCTL"
    wrapper="$(scoped_journal_wrapper_path "$unit")"
    cat <<EOF
# AgentOS per-instance self-management for the '${user}' instance (--scoped-sudo).
# Written by install.sh — do NOT edit by hand; a re-run or upgrade rewrites it,
# an uninstall removes it. Grants ${user} NOPASSWD sudo for EXACTLY three
# commands against its own unit (${unit}.service) and nothing else on this host:
# restart it, read its status, and read its journal. No bare systemctl, no other
# unit's journal: the journal is read through the root-owned wrapper
# ${wrapper}, which pins -u ${unit} and refuses any
# other unit, machine, directory or file. systemctl runs with noexec, so its
# pager cannot start a shell.
Cmnd_Alias ${alias} = /usr/bin/systemctl restart ${unit}, /usr/bin/systemctl status ${unit}
Defaults!${alias} noexec
${user} ALL=(root) NOPASSWD: /usr/bin/systemctl restart ${unit}, /usr/bin/systemctl status ${unit}, ${wrapper}
EOF
  else
    cat <<EOF
# AgentOS host authority for the '${user}' instance (${unit}.service).
# Written by install.sh — do NOT edit by hand; a re-run or upgrade rewrites it,
# an uninstall removes it.
#
# This grants ${user} passwordless root on this host — the whole box, not just
# its own unit. That is the default because AgentOS is installed to ADMINISTER
# the machine, and an operator that cannot become root dead-ends mid-task.
# Re-run install.sh with --scoped-sudo to replace this with a drop-in limited to
# restart/status/journal on ${unit}.service alone.
${user} ALL=(ALL) NOPASSWD: ALL
EOF
  fi
}

# "What sudoers drop-in would this command line write?" — answered without root
# or a box, same dry-run contract as AGENTOS_PRINT_IDENTITY above.
if [ -n "${AGENTOS_PRINT_SUDOERS:-}" ]; then
  render_selfmgmt_sudoers "$SERVICE_USER" "$SERVICE_NAME" "$SUDO_SCOPE"
  exit 0
fi
# The scoped journal wrapper's body, same contract (driven by the same suite).
if [ -n "${AGENTOS_PRINT_JOURNAL_WRAPPER:-}" ]; then
  render_scoped_journal_wrapper "$SERVICE_NAME"
  exit 0
fi

# ─── node software from the dependency list (12418agn2cw) ───────────────────
#
# The base set is the core's list (apps/api/src/core/deps/core-dependencies.ts,
# field `install`), read from the release this script just unpacked:
# `check-core-dependencies --install` installs the apt entries the host does
# not satisfy. A release that predates the mode falls back to the same names.
core_deps_cli() { # core_deps_cli <release-root> → path of check-core-dependencies.js
  local c
  for c in "$1/dist/core/deps/check-core-dependencies.js" \
           "$1/apps/api/dist/core/deps/check-core-dependencies.js" \
           "$1/node_modules/@agent-os/api/dist/core/deps/check-core-dependencies.js"; do
    [ -f "$c" ] && { echo "$c"; return 0; }
  done
  return 1
}
install_core_deps_from_list() { # install_core_deps_from_list <release-root> <node> — always 0
  local cli out
  if cli="$(core_deps_cli "$1")" && out="$($SUDO "$2" "$cli" --install 2>&1)"; then
    ok "${out:-base set installed from the core dependency list}"
    return 0
  fi
  if [ -n "${cli:-}" ] && [ -n "${out:-}" ]; then
    warn "base set from the list failed: ${out}"
  else
    warn "this release cannot install the base set from its list — installing the known names"
  fi
  $SUDO apt-get -o DPkg::Lock::Timeout=300 install -y -qq git bubblewrap python3 >/dev/null 2>&1 \
    || warn "could not install git/bubblewrap/python3 — see: agentos ctl deps status"
  return 0
}

# The apt snapshot (spec §3.2): `apt-mark showmanual` as it was when the node
# was installed, so the drift check does not report every OS package as
# "installed, not declared". Taken ONCE: a re-run never moves the baseline, or
# a package the agent installed by hand would vanish into it.
apt_snapshot_path() { echo "${HOST_PREFIX:-}$INSTALL_DIR/data/.aop/apt-baseline.txt"; }
snapshot_apt_manual() { # always 0
  local snap; snap="$(apt_snapshot_path)"
  [ -e "$snap" ] && return 0
  command -v apt-mark >/dev/null 2>&1 || return 0
  $SUDO mkdir -p "$(dirname "$snap")" \
    && apt-mark showmanual 2>/dev/null | $SUDO tee "$snap" >/dev/null \
    && ok "apt snapshot → ${snap} ($(wc -l < "$snap") packages)" \
    || warn "could not write the apt snapshot ${snap}: the drift check will report apt as not checked"
  return 0
}

# apt for the context layer (`system:` in .agentos/deps.yaml) on a node that is
# not root (spec §7.2): one root-owned wrapper per service user, and a sudoers
# drop-in that allows exactly it. The wrapper refuses a package the contour's
# deps.yaml does not declare and runs apt-get install -y --no-install-recommends.
# The core reaches it as `sudo -n <wrapper> <deps.yaml> <package>`
# (apps/api/src/core/deps/core-install.ts, depsAptWrapperPath).
deps_apt_wrapper_path() { echo "/usr/local/libexec/agentos-deps/$1/apt-install"; }
render_deps_apt_wrapper() { # render_deps_apt_wrapper <data-root> <apt-get> → body on stdout
  cat <<EOF
#!/bin/bash
# AgentOS deps apt wrapper (12418agn2cw), written by install.sh. Root-owned.
# Usage: apt-install <path to .agentos/deps.yaml under ${1}> <package[=version]>
set -euo pipefail
DATA_ROOT='${1}'
APT_GET='${2}'
EOF
  cat <<'EOF'
refuse() { echo "agentos-deps: $*" >&2; exit 65; }
[ "$#" -eq 2 ] || { echo "usage: apt-install <deps.yaml> <package[=version]>" >&2; exit 64; }
manifest="$1"; spec="$2"
[[ "$spec" =~ ^[a-z0-9][a-z0-9+.-]*(=[A-Za-z0-9.+:~-]+)?$ ]] || refuse "not a package name: $spec"
real="$(readlink -f -- "$manifest" 2>/dev/null)" || refuse "no such manifest: $manifest"
case "$real" in
  "$DATA_ROOT"/*/.agentos/deps.yaml) ;;
  *) refuse "the manifest must be a .agentos/deps.yaml under $DATA_ROOT" ;;
esac
[ -f "$real" ] || refuse "no such manifest: $real"
name="${spec%%=*}"
declared="$(awk '
  /^system:[[:space:]]*\[/ { l=$0; sub(/^system:[[:space:]]*\[/,"",l); sub(/\].*$/,"",l);
    n=split(l,a,","); for(i=1;i<=n;i++){ x=a[i]; gsub(/[[:space:]"\047]/,"",x); sub(/=.*/,"",x); if(x!="") print x }; insys=0; next }
  /^[^[:space:]#]/ { insys = ($0 ~ /^system:[[:space:]]*$/); next }
  insys && /^[[:space:]]*-/ { l=$0; sub(/^[[:space:]]*-[[:space:]]*/,"",l); sub(/^\{[[:space:]]*/,"",l);
    sub(/^name:[[:space:]]*/,"",l); gsub(/["\047]/,"",l); sub(/[[:space:],}#=].*$/,"",l); if(l!="") print l }
' "$real")"
grep -qxF -- "$name" <<<"$declared" || refuse "$name is not declared under system: in $real"
export DEBIAN_FRONTEND=noninteractive
exec "$APT_GET" -o DPkg::Lock::Timeout=120 install -y --no-install-recommends -- "$spec"
EOF
}
render_deps_sudoers() { # render_deps_sudoers <user>
  echo "# AgentOS (12418agn2cw): ${1} may install the apt packages its deps.yaml declares, through one wrapper only."
  echo "${1} ALL=(root) NOPASSWD: $(deps_apt_wrapper_path "$1")"
}
install_deps_apt_wrapper() { # always 0; a gap is a warning (the node then refuses apt by name)
  local dir target dropin tmp tmpw
  target="${HOST_PREFIX:-}$(deps_apt_wrapper_path "$SERVICE_USER")"
  dir="$(dirname "$target")"
  dropin="${HOST_PREFIX:-}/etc/sudoers.d/${SERVICE_USER}-deps"
  tmpw="$(mktemp)"; tmp="$(mktemp)"
  render_deps_apt_wrapper "$INSTALL_DIR/data" "$(command -v apt-get 2>/dev/null || echo /usr/bin/apt-get)" > "$tmpw"
  render_deps_sudoers "$SERVICE_USER" > "$tmp"
  if ! { $SUDO mkdir -p "$dir" && $SUDO chown root:root "$dir" "$(dirname "$dir")" && $SUDO chmod 0755 "$dir" "$(dirname "$dir")"; } \
     || ! $SUDO install -m 0755 -o root -g root "$tmpw" "$target" 2>/dev/null; then
    warn "could not write ${target} — the node refuses apt packages of its deps.yaml (spec §7.2)"
  elif ! resolve_visudo || ! $SUDO "$VISUDO" -cf "$tmp" >/dev/null 2>&1 \
     || ! $SUDO install -m 0440 -o root -g root "$tmp" "$dropin" 2>/dev/null; then
    warn "could not install ${dropin} — the node refuses apt packages of its deps.yaml (spec §7.2)"
  else
    ok "deps apt → ${dropin} (only ${target})"
  fi
  rm -f "$tmp" "$tmpw"
  return 0
}

# The deps apt wrapper's body (driven by scripts/tests/deps-apt-wrapper.test.sh).
if [ -n "${AGENTOS_PRINT_DEPS_APT_WRAPPER:-}" ]; then
  render_deps_apt_wrapper "${AGENTOS_PRINT_DEPS_APT_DATA:-$INSTALL_DIR/data}" "$AGENTOS_PRINT_DEPS_APT_WRAPPER"
  exit 0
fi
if [ -n "${AGENTOS_PRINT_DEPS_SUDOERS:-}" ]; then
  render_deps_sudoers "$SERVICE_USER"
  exit 0
fi

# ─── admin identity ─────────────────────────────────────────────────────────
#
# --admin takes numeric ids AND usernames, in any mix, comma separated:
#
#   --admin 123510069          → TELEGRAM_ADMIN_USER_IDS=123510069
#   --admin @vasily            → TELEGRAM_ADMIN_USERNAMES=vasily
#   --admin 123510069,vasily   → one value in each key
#
# Classification needs no network lookup and is never ambiguous: a Telegram
# username is 5–32 characters, starts with a letter and then holds only letters,
# digits and underscores ([A-Za-z][A-Za-z0-9_]{4,31}), so it can NEVER be all
# digits. All digits ⇒ an id; anything else ⇒ a username, with one leading @
# stripped because the core stores usernames without it. A value that is neither
# stops the install right here: writing it through would produce a .env the core
# silently ignores — i.e. a node with no admin, quietly claimable by whoever
# messages the bot first.
parse_admin() { # parse_admin <comma-list> — fills ADMIN_IDS + ADMIN_USERNAMES
  local rest="$1" item given
  ADMIN_IDS=""
  ADMIN_USERNAMES=""
  while [ -n "$rest" ]; do
    item="${rest%%,*}"
    if [ "$item" = "$rest" ]; then rest=""; else rest="${rest#*,}"; fi
    # "--admin '123510069, vasily'" is a command line a human writes by hand —
    # the spaces they typed around a comma must not make a value invalid.
    item="${item#"${item%%[![:space:]]*}"}"
    item="${item%"${item##*[![:space:]]}"}"
    [ -n "$item" ] || continue
    given="$item"
    case "$item" in
      *[!0-9]*)
        item="${item#@}"   # exactly one leading @, and only in that position
        grep -qE '^[A-Za-z][A-Za-z0-9_]{4,31}$' <<<"$item" || die \
"--admin: \"${given}\" is neither of the two accepted forms.
    numeric Telegram id    123510069         (DM @userinfobot to get yours)
    Telegram username      vasily, @vasily   (5-32 chars, starts with a letter,
                                              then letters/digits/underscore)"
        case ",${ADMIN_USERNAMES}," in
          *",${item},"*) ;;   # named twice (e.g. vasily and @vasily) — keep one
          *) ADMIN_USERNAMES="${ADMIN_USERNAMES:+${ADMIN_USERNAMES},}${item}" ;;
        esac
        ;;
      *)
        case ",${ADMIN_IDS}," in
          *",${item},"*) ;;
          *) ADMIN_IDS="${ADMIN_IDS:+${ADMIN_IDS},}${item}" ;;
        esac
        ;;
    esac
  done
}

parse_admin "$ADMIN_INPUT"

# THE ADMIN PAIR IS STICKY ACROSS RE-RUNS, IN BOTH CHANNELS. An admin is an
# identity the operator established once — not a per-run switch — so a re-run
# that simply forgets the flag must not strip them of their own rights (and, on
# a node whose claim marker has not been set yet, hand the node to whoever DMs
# the bot next). Docker mode always merged its .env; bare metal used to rewrite
# it from flags, which silently emptied both keys. Now both inherit here.
#
# Only the admin pair is sticky. Every other key bare metal writes still comes
# from the current flags (write_env_systemd rewrites the file) — that is the
# documented behaviour and it stays.
#
# --admin (or its env default) remains an explicit, COMPLETE replacement of both
# keys: nothing is inherited when a value was passed, so switching from a
# username to an id cannot leave the username behind.
ADMIN_INHERITED=0
inherit_admin_from_dotenv() {
  local envfile="$INSTALL_DIR/.env" content=""
  [ -z "$ADMIN_INPUT" ] || return 0                       # flag/env wins outright
  [ -z "${ADMIN_IDS}${ADMIN_USERNAMES}" ] || return 0     # already inherited
  # The file is 0600 and owned by the service account: root reads it directly,
  # `sudo install.sh` only through $SUDO — which is still unset the first time
  # this runs (the hook below is deliberately reachable without root). Both
  # attempts are best effort: an unreadable .env must never fail a run, least of
  # all a --dir dry run by a normal user.
  if [ -r "$envfile" ]; then
    content="$(cat "$envfile" 2>/dev/null || true)"
  elif [ -n "${SUDO:-}" ]; then
    content="$($SUDO cat "$envfile" 2>/dev/null || true)"
  fi
  [ -n "$content" ] || return 0
  # tail -1 mirrors set_env's append-last upsert: the last assignment wins.
  ADMIN_IDS="$(printf '%s\n' "$content" | sed -n 's/^TELEGRAM_ADMIN_USER_IDS=//p' | tail -1)"
  ADMIN_USERNAMES="$(printf '%s\n' "$content" | sed -n 's/^TELEGRAM_ADMIN_USERNAMES=//p' | tail -1)"
  # Verbatim, deliberately: what is already in .env is the operator's, and a
  # re-run is no place to start re-validating a file they may have edited by hand.
  if [ -n "${ADMIN_IDS}${ADMIN_USERNAMES}" ]; then
    ADMIN_INHERITED=1
  fi
}

# First attempt, before the hook below, so what the hook prints is what the run
# would actually use. Silent: the info line belongs in each channel's
# Configuration step, which is where the second attempt (with $SUDO available)
# happens.
inherit_admin_from_dotenv

# "Which admins would this command line configure?", answered without touching
# the machine — the admin counterpart of AGENTOS_PRINT_MODE above, deliberately
# a SEPARATE hook: that one's output is asserted line-for-line by
# scripts/tests/install-mode.test.sh. Driven by scripts/tests/install-admin.test.sh.
if [ -n "${AGENTOS_PRINT_ADMIN:-}" ]; then
  echo "ids=${ADMIN_IDS}"
  echo "usernames=${ADMIN_USERNAMES}"
  exit 0
fi

# "What would this contour declaration DO to .env, and which repos would it check
# out?" — answered against a real (temp, --dir) install root, without touching a
# machine, network, or root. Same early-exit contract as the print hooks above;
# it actually RUNS merge_contour_secrets so the test asserts the real merge (upsert,
# idempotency, 0600, no value ever printed), then prints only key names + repos.
# Driven by scripts/tests/install-contour.test.sh.
if [ -n "${AGENTOS_PRINT_CONTOUR:-}" ]; then
  SUDO="${SUDO:-}"                       # not yet resolved this early; merge tolerates empty
  $SUDO mkdir -p "$INSTALL_DIR"
  merge_contour_secrets >/dev/null 2>&1 || true
  if [ -f "$INSTALL_DIR/.env" ]; then
    # Print KEYS only — a value must never reach stdout, even in a dry run.
    echo "env_keys=$(sed -n 's/^\([A-Za-z_][A-Za-z0-9_]*\)=.*/\1/p' "$INSTALL_DIR/.env" | paste -sd, -)"
    echo "env_mode=$(stat -c '%a' "$INSTALL_DIR/.env" 2>/dev/null || echo '?')"
  else
    echo "env_keys="
    echo "env_mode=none"
  fi
  _rnames=""
  for _r in ${CONTOUR_REPOS+"${CONTOUR_REPOS[@]}"}; do
    _n="$(basename "${_r%.git}")"; _rnames="${_rnames:+${_rnames},}${_n}"
  done
  echo "repos=${_rnames}"
  echo "gh_token_key=${GH_TOKEN_KEY}"
  exit 0
fi

# "What does the usage-group reconcile leave behind?" — persists --usage-group
# and runs the REAL reconcile_usage_group under HOST_PREFIX (the hook's value),
# with whatever getent/groupadd/systemctl the caller put on $PATH. No root, no
# systemd. Driven by scripts/tests/usage-group.test.sh.
if [ -n "${AGENTOS_PRINT_USAGE_GROUP:-}" ]; then
  SUDO="${SUDO:-}"
  HOST_PREFIX="$AGENTOS_PRINT_USAGE_GROUP"
  _ug_rc=0
  persist_usage_group || _ug_rc=$?
  [ "$_ug_rc" = 0 ] && { reconcile_usage_group "${HOST_PREFIX}/var/lib" "${HOST_PREFIX}/etc/systemd/system" "$SERVICE_NAME" "$SERVICE_USER" || _ug_rc=$?; }
  echo "rc=${_ug_rc}"
  exit 0
fi

# ─── MTProto session worker (--mtproto install|remove) ──────────────────────
#
# The worker holds members' Telegram sessions outside the node (context spec
# product/specs/2026-10-13-mtproto-member-connector.md, F-M1/F-M2/F-M6/N3). It
# is a second unit of the SAME instance, `<service>-mtproto`, and everything it
# runs or reads is root-owned:
#
#   /usr/local/libexec/<service>-mtproto/{node,worker/}  code + runtime (copied
#        out of the release tree, which belongs to the node's user — a file
#        that user can rewrite must not be what holds the sessions, nor what
#        the unit's root pre-start step executes)
#   /etc/<service>/mtproto.env                           TG_API_ID/TG_API_HASH, 0600 root (N3)
#   /var/lib/private/<service>-mtproto                   DynamicUser state: the sessions
#   system user <service>-mtproto                        what the unit runs as (see the unit)
#
# Needs systemd: without it the connector is refused, here and by the node.
mtproto_unit()       { echo "${SERVICE_NAME}-mtproto"; }
mtproto_env_file()   { echo "${HOST_PREFIX}/etc/${SERVICE_NAME}/mtproto.env"; }
mtproto_libexec()    { echo "${HOST_PREFIX}/usr/local/libexec/$(mtproto_unit)"; }
mtproto_state_dir()  { echo "${HOST_PREFIX}/var/lib/private/$(mtproto_unit)"; }
mtproto_state_link() { echo "${HOST_PREFIX}/var/lib/$(mtproto_unit)"; }
# The worker's own system account. A user name holds at most 31 characters
# (systemd), a unit name may be longer: then a stable short name stands in.
mtproto_user() {
  local u; u="$(mtproto_unit)"
  if [ "${#u}" -gt 31 ]; then u="mtproto-$(printf '%s' "$u" | sha256sum | cut -c1-16)"; fi
  echo "$u"
}
mtproto_user_exists() { grep -q "^$(mtproto_user):" "${HOST_PREFIX}/etc/passwd" 2>/dev/null; }
mtproto_units_dir()  { echo "${HOST_PREFIX}/etc/systemd/system"; }

mtproto_require_systemd() {
  [ "$INSTALL_MODE" = "systemd" ] \
    || die "--mtproto: the MTProto worker is a systemd unit — it is not available on the Docker profile."
  [ -d "${HOST_PREFIX}/run/systemd/system" ] \
    || die "--mtproto: this host is not running systemd — the MTProto connector is not available here."
}

# Files of the node that may still hold the keys (the vault and .env).
mtproto_vault_files() {
  if $SUDO test -f "$INSTALL_DIR/.env"; then echo "$INSTALL_DIR/.env"; fi
  $SUDO find "$INSTALL_DIR/data" -maxdepth 2 -name 'agent-secrets.env' -type f 2>/dev/null || true
}

# One key of one file, as a normalised `KEY=value` line — or exit 3 when the
# value is not what the key can be: TG_API_ID is digits, TG_API_HASH is hex.
# The node's .env and vault belong to the node's user, and what is copied from
# them lands in a file root and systemd read: nothing but the two plain values
# may cross. Read as DATA by awk — the line is never handed to a shell.
# shellcheck disable=SC2016 # an awk program, not shell
MTPROTO_KEY_AWK='
  index($0, k "=") == 1 { v = substr($0, length(k) + 2); seen = 1 }
  END {
    if (!seen) exit 4
    sub(/\r$/, "", v)
    if (v ~ /^".*"$/ || v ~ /^\047.*\047$/) v = substr(v, 2, length(v) - 2)
    if (k == "TG_API_ID"   && v !~ /^[0-9]+$/)       exit 3
    if (k == "TG_API_HASH" && v !~ /^[0-9a-fA-F]+$/) exit 3
    print k "=" v
  }'

# N3: the keys end up ONLY in the worker's EnvironmentFile. They are taken from
# the file itself (a re-run), else from the node's vault/.env — and removed
# from there. Values are streamed between files, never put on a command line,
# and a value of the wrong shape refuses the install before anything is written.
mtproto_move_keys() {
  local envf dir tmp f key
  envf="$(mtproto_env_file)"; dir="$(dirname "$envf")"
  $SUDO mkdir -p "$dir" && $SUDO chmod 0755 "$dir"
  tmp="$($SUDO mktemp "${dir}/.mtproto.env.XXXXXX")"
  $SUDO chmod 0600 "$tmp"
  for key in TG_API_ID TG_API_HASH; do
    for f in "$envf" $(mtproto_vault_files); do
      $SUDO test -f "$f" || continue
      if $SUDO grep -q "^${key}=" "$f"; then
        # Checked first, on its own: the verdict must not hide behind a pipe.
        if ! $SUDO awk -v k="$key" "$MTPROTO_KEY_AWK" "$f" >/dev/null; then
          $SUDO rm -f "$tmp"
          $SUDO rmdir "$dir" 2>/dev/null || true
          die "--mtproto: ${key} in ${f} is not a valid value (TG_API_ID is digits only, TG_API_HASH is hex only) — fix that line and re-run. Nothing was installed."
        fi
        $SUDO awk -v k="$key" "$MTPROTO_KEY_AWK" "$f" | $SUDO tee -a "$tmp" >/dev/null
        break
      fi
    done
  done
  if [ "$($SUDO grep -c '^TG_API_\(ID\|HASH\)=..*' "$tmp" || true)" != "2" ]; then
    $SUDO rm -f "$tmp"
    die "--mtproto: TG_API_ID and TG_API_HASH were not found. Register an application at my.telegram.org and put both into $(mtproto_env_file) (0600 root), then re-run."
  fi
  $SUDO mv -f "$tmp" "$envf"
  for f in $(mtproto_vault_files); do
    if $SUDO grep -q '^TG_API_\(ID\|HASH\)=' "$f"; then
      $SUDO sed -i '/^TG_API_\(ID\|HASH\)=/d' "$f"
      info "TG_API_ID / TG_API_HASH removed from ${f}"
    fi
  done
  ok "keys → ${envf} (0600 root)"
}

install_mtproto_worker() {
  mtproto_require_systemd
  local unit libexec pdir f
  unit="$(mtproto_unit)"; libexec="$(mtproto_libexec)"; pdir="$INSTALL_DIR/current/profiles"
  step "MTProto session worker (${unit})"
  $SUDO test -f "$pdir/mtproto-worker/dist/cli.js" \
    || die "--mtproto: the installed release does not ship the MTProto worker (${pdir}/mtproto-worker) — upgrade the node first."
  { $SUDO test -f "$pdir/agentos-mtproto.service" && $SUDO test -f "$pdir/agentos-mtproto.socket"; } \
    || die "--mtproto: the installed release does not ship the worker's units — upgrade the node first."
  $SUDO test -x "$INSTALL_DIR/node/bin/node" || die "--mtproto: no Node runtime at $INSTALL_DIR/node"
  id "$SERVICE_USER" >/dev/null 2>&1 || die "--mtproto: no such node user: $SERVICE_USER"

  mtproto_move_keys

  # A copy of the runtime and the worker that the node's user cannot rewrite.
  # Made by root, so it is root's (ownership is deliberately not preserved),
  # and replaced as a whole.
  $SUDO rm -rf "${libexec}.new"
  $SUDO mkdir -p "${libexec}.new"
  $SUDO install -m 0755 "$INSTALL_DIR/node/bin/node" "${libexec}.new/node"
  $SUDO cp -R --no-preserve=ownership "$pdir/mtproto-worker" "${libexec}.new/worker"
  $SUDO chmod -R go-w "${libexec}.new"
  $SUDO rm -rf "$libexec" && $SUDO mv "${libexec}.new" "$libexec"

  if ! mtproto_user_exists; then
    $SUDO useradd --system --user-group --no-create-home --home-dir / \
      --shell /usr/sbin/nologin "$(mtproto_user)" \
      || die "--mtproto: could not create the system user $(mtproto_user)"
  fi

  $SUDO mkdir -p "$(mtproto_units_dir)"
  for f in service socket; do
    $SUDO sed -e "s|@@SERVICE@@|${SERVICE_NAME}|g" \
              -e "s|@@USER@@|${SERVICE_USER}|g" \
              -e "s|@@WORKER_USER@@|$(mtproto_user)|g" \
              -e "s|@@INSTALL_DIR@@|${INSTALL_DIR}|g" \
              "$pdir/agentos-mtproto.${f}" \
      | $SUDO tee "$(mtproto_units_dir)/${unit}.${f}" >/dev/null
  done
  $SUDO systemctl daemon-reload
  $SUDO systemctl enable --now "${unit}.socket" "${unit}.service" \
    || die "--mtproto: ${unit} did not start: see journalctl -u ${unit}"
  ok "${unit}.service is running; socket /run/${unit}/rpc.sock"
  info "the worker opens sessions only when ${SERVICE_USER} has no sudo rule and no elevated group"
  info "(a default install grants sudo — see journalctl -u ${unit} for the unsafe_host reasons)"
}

# F-M6: a session must not outlive its node. Order is the point:
#   1. stop the worker (two processes must not hold the same sessions),
#   2. logout-all — tell Telegram, as root, with the worker's own keys,
#   3. wipe the state directory — ALWAYS, whatever step 2 answered: a key on
#      disk is worse than a live session without a key.
# Then the units, the keys and the code go. Dies when the directory survives.
remove_mtproto_worker() {
  local unit libexec envf state link logout_rc=0
  unit="$(mtproto_unit)"; libexec="$(mtproto_libexec)"; envf="$(mtproto_env_file)"
  state="$(mtproto_state_dir)"; link="$(mtproto_state_link)"
  step "Removing the MTProto session worker (${unit})"
  $SUDO systemctl disable --now "${unit}.service" "${unit}.socket" >/dev/null 2>&1 || true

  if $SUDO test -d "$state" && $SUDO test -f "$libexec/worker/dist/cli.js" && $SUDO test -f "$envf"; then
    # The key file is READ, never sourced: `read` assigns the text of a line
    # and evaluates nothing, and a value of the wrong shape ends the logout
    # (exit 97) — the wipe below still runs. Through the inner sh so that the
    # values reach the worker by environment, not by a command line.
    # shellcheck disable=SC2016 # expanded by the inner sh, on purpose
    $SUDO env -i PATH=/usr/sbin:/usr/bin:/sbin:/bin \
        MTPROTO_ENV="$envf" MTPROTO_STATE_DIR="$state" MTPROTO_LIBEXEC="$libexec" \
      sh -c 'TG_API_ID=""; TG_API_HASH=""
             while IFS="=" read -r k v || [ -n "$k" ]; do
               case "$k" in
                 TG_API_ID)   TG_API_ID="$v" ;;
                 TG_API_HASH) TG_API_HASH="$v" ;;
               esac
             done < "$MTPROTO_ENV"
             case "$TG_API_ID"   in ""|*[!0-9]*)       echo "mtproto.env: TG_API_ID is not a number" >&2; exit 97 ;; esac
             case "$TG_API_HASH" in ""|*[!0-9a-fA-F]*) echo "mtproto.env: TG_API_HASH is not hex" >&2; exit 97 ;; esac
             export TG_API_ID TG_API_HASH
             exec timeout 180 "$MTPROTO_LIBEXEC/node" "$MTPROTO_LIBEXEC/worker/dist/cli.js" logout-all' \
      || logout_rc=$?
    if [ "$logout_rc" = 0 ]; then
      ok "every account is logged out of Telegram"
    else
      warn "logout-all failed (exit ${logout_rc}) — the sessions are wiped anyway; members can end them in Telegram → Settings → Devices"
    fi
  elif $SUDO test -d "$state"; then
    warn "the worker or its keys are gone — nothing can log the accounts out; the sessions are wiped anyway"
  fi

  $SUDO rm -rf "$state" "$link"
  $SUDO rm -f "$(mtproto_units_dir)/${unit}.service" "$(mtproto_units_dir)/${unit}.socket" "$envf"
  $SUDO rm -rf "$libexec" "${libexec}.new" "${HOST_PREFIX}/run/${unit}"
  $SUDO rmdir "$(dirname "$envf")" 2>/dev/null || true
  $SUDO systemctl daemon-reload >/dev/null 2>&1 || true
  if $SUDO test -e "$state" || $SUDO test -L "$link" || $SUDO test -e "$link"; then
    die "the worker's state directory survived: ${state} — remove it by hand, it holds full account keys"
  fi
  # After the wipe: a freed uid must not inherit anything on disk.
  if mtproto_user_exists; then
    $SUDO userdel "$(mtproto_user)" >/dev/null 2>&1 \
      || warn "could not delete the system user $(mtproto_user) — delete it by hand (userdel)"
  fi
  ok "state directory wiped: ${state}"
  return 0
}

# "What does --mtproto leave behind?" — runs the REAL install/remove under
# HOST_PREFIX (the hook's value) with whatever systemctl/timeout the caller put
# on $PATH. No root, no systemd. scripts/tests/install-mtproto.test.sh.
if [ -n "${AGENTOS_PRINT_MTPROTO:-}" ]; then
  SUDO="${SUDO:-}"
  HOST_PREFIX="$AGENTOS_PRINT_MTPROTO"
  case "$MTPROTO_ACTION" in
    install) install_mtproto_worker ;;
    remove)  remove_mtproto_worker ;;
    *)       die "--mtproto: expected install or remove, got '${MTPROTO_ACTION}'" ;;
  esac
  exit 0
fi

# "Which external secret-reader ACLs would this leave on the tree?" — answered
# against a real (temp, --dir) install root, no root or systemd needed. Persists
# the --secret-reader declaration then RUNS reconcile_secret_reader_acls so the
# test asserts the real ACL result (mask repaired, reader granted rX + a default
# ACL). HOST_PREFIX isolates the /var/lib/<service> list file to the temp tree.
# Driven by scripts/tests/install-secret-readers.test.sh.
if [ -n "${AGENTOS_PRINT_SECRET_READERS:-}" ]; then
  SUDO="${SUDO:-}"                       # not yet resolved this early; the ops tolerate empty
  HOST_PREFIX="$AGENTOS_PRINT_SECRET_READERS"   # the hook's value IS the /var/lib prefix (as AGENTOS_PRINT_SIGNAL_DIRS)
  $SUDO mkdir -p "$INSTALL_DIR"
  persist_secret_readers
  reconcile_secret_reader_acls >/dev/null 2>&1 || true
  echo "list_file=$(secret_readers_list_file)"
  echo "readers=$(read_maybe_sudo "$(secret_readers_list_file)" 2>/dev/null | paste -sd, - || true)"
  if command -v getfacl >/dev/null 2>&1; then
    echo "--- installdir_acl ---"
    getfacl -pE "$INSTALL_DIR" 2>/dev/null
    if [ -d "$INSTALL_DIR/secrets" ]; then
      echo "--- secrets_acl ---"
      getfacl -pE "$INSTALL_DIR/secrets" 2>/dev/null
    fi
  fi
  exit 0
fi

ask() { # ask <prompt> <var-value> [secret] ; echoes the answer
  local prompt="$1" current="$2" secret="${3:-}"
  if [ -n "$current" ]; then echo "$current"; return; fi
  if [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then
    die "$prompt is required and there is no terminal to ask on — pass the flag (--help)."
  fi
  local answer=""
  if [ "$secret" = "secret" ]; then
    # A secret is not echoed to the terminal (or to a screen recording of it).
    read -rs -p "$(echo -e "  ${BOLD}${prompt}${NC}: ")" answer </dev/tty
    echo >&2
  else
    read -r -p "$(echo -e "  ${BOLD}${prompt}${NC}: ")" answer </dev/tty
  fi
  echo "$answer"
}

# The admin question, asked identically by both install channels. Sets
# ADMIN_IDS/ADMIN_USERNAMES through parse_admin (so an id, a username, or a
# mixed list all work), and says out loud what an empty answer now means —
# leaving it empty is a real choice, not a "fill this in later" placeholder.
ask_admin() {
  local answer=""
  info "Your numeric Telegram id (DM @userinfobot) or your username — vasily or @vasily."
  info "Empty = this node stays UNCLAIMED and the first person who DMs the bot becomes"
  info "its admin, once. Make that you: message the bot as soon as this finishes."
  read -r -p "$(echo -e "  ${BOLD}Admin Telegram id or username${NC} ${DIM}(optional)${NC}: ")" answer </dev/tty || true
  if [ -n "$answer" ]; then
    parse_admin "$answer"
  fi
}

# ─── --create-bot: a bot without @BotFather (managed bots, stage 2) ─────────
#
# Design: docs/plans/2026-09-23-managed-bot-onboarding.md §4.2-§4.3, threat
# model §3. The manager side is apps/api/src/core/managed-bots (stage 1).
#
#   1. an ephemeral X25519 keypair; the private half lives in a 0600 file in a
#      0700 temp dir that is removed on exit, and never in a variable or argv;
#   2. POST <manager>/managed-bots/claims with the public half → claim id, a
#      poll secret, a t.me link; the link (+ a QR when qrencode exists) is
#      printed and the owner opens it in Telegram and confirms the new bot;
#   3. GET <manager>/managed-bots/claims/<id> with the poll secret in the
#      X-Poll-Secret HEADER — read by curl from a 0600 file (`-H @file`), so
#      it is in neither the URL nor argv — until 200 (once), 404 or the timeout;
#   4. the sealed envelope is opened in-process and the token comes back on the
#      helper's stdout into $BOT_TOKEN, which only ever reaches .env through
#      the builtin printf of set_env / write_env_systemd (threat T8);
#   5. "bot @x, created by @y — use it?" before anything is written (T5).
#
# WHY PYTHON AND NOT OPENSSL: `openssl enc` has no AES-GCM, and every openssl
# subcommand that would do the HKDF or the AES step takes its key as an argv
# hex string — a secret in `ps`. The helper below is the Python standard
# library only (X25519 ladder, HKDF-SHA256, AES-256 + GHASH), pinned to the
# shared test vector apps/api/src/core/managed-bots/seal-vector.v1.json by
# scripts/tests/install-create-bot.test.sh.
managed_bot_helper_source() {
  cat <<'PY'
import base64, hashlib, hmac, json, os, re, sys

# Envelope v1 of apps/api/src/core/managed-bots/seal.ts, opened with nothing but
# the Python standard library. Every secret travels through files and stdout,
# never through argv (threats T7/T8 of the design).

P = 2**255 - 19


def x25519(k, u):
    k = bytearray(k)
    k[0] &= 248
    k[31] &= 127
    k[31] |= 64
    k = int.from_bytes(bytes(k), 'little')
    u = int.from_bytes(u, 'little') & ((1 << 255) - 1)
    x1, x2, z2, x3, z3, swap = u, 1, 0, u, 1, 0
    for t in range(254, -1, -1):
        kt = (k >> t) & 1
        swap ^= kt
        if swap:
            x2, x3, z2, z3 = x3, x2, z3, z2
        swap = kt
        a = x2 + z2; aa = a * a; b = x2 - z2; bb = b * b; e = aa - bb
        c = x3 + z3; d = x3 - z3; da = d * a; cb = c * b
        x3 = (da + cb) ** 2 % P
        z3 = x1 * (da - cb) ** 2 % P
        x2 = aa * bb % P
        z2 = e * (aa + 121665 * e) % P
    if swap:
        x2, z2 = x3, z3
    return (x2 * pow(z2, P - 2, P) % P).to_bytes(32, 'little')


def _sbox():
    box = [0] * 256
    p = q = 1
    while True:
        p = p ^ ((p << 1) & 0xFF) ^ (0x1B if p & 0x80 else 0)
        q ^= q << 1; q ^= q << 2; q ^= q << 4; q &= 0xFF
        if q & 0x80:
            q ^= 0x09
        r = q ^ (((q << 1) | (q >> 7)) & 0xFF) ^ (((q << 2) | (q >> 6)) & 0xFF) \
            ^ (((q << 3) | (q >> 5)) & 0xFF) ^ (((q << 4) | (q >> 4)) & 0xFF)
        box[p] = r ^ 0x63
        if p == 1:
            break
    box[0] = 0x63
    return box


SBOX = _sbox()


def _xt(a):
    return ((a << 1) ^ 0x1B) & 0xFF if a & 0x80 else a << 1


def aes256_round_keys(key):
    w = [list(key[i:i + 4]) for i in range(0, 32, 4)]
    rcon = 1
    for i in range(8, 60):
        t = list(w[i - 1])
        if i % 8 == 0:
            t = [SBOX[b] for b in t[1:] + t[:1]]
            t[0] ^= rcon
            rcon = _xt(rcon)
        elif i % 8 == 4:
            t = [SBOX[b] for b in t]
        w.append([a ^ b for a, b in zip(w[i - 8], t)])
    return [sum(w[r * 4:r * 4 + 4], []) for r in range(15)]


def aes_encrypt_block(rk, block):
    s = [b ^ k for b, k in zip(block, rk[0])]
    for r in range(1, 15):
        s = [SBOX[b] for b in s]
        s = [s[(i + 4 * (i % 4)) % 16] for i in range(16)]  # ShiftRows (column-major)
        if r != 14:
            m = []
            for c in range(4):
                a = s[4 * c:4 * c + 4]
                t = a[0] ^ a[1] ^ a[2] ^ a[3]
                m += [a[i] ^ t ^ _xt(a[i] ^ a[(i + 1) % 4]) for i in range(4)]
            s = m
        s = [b ^ k for b, k in zip(s, rk[r])]
    return bytes(s)


def _gmul(x, y):
    z, v = 0, y
    for i in range(127, -1, -1):
        if (x >> i) & 1:
            z ^= v
        v = (v >> 1) ^ (0xE1 << 120) if v & 1 else v >> 1
    return z


def gcm_open(key, iv, ct, tag):
    if len(iv) != 12 or len(tag) != 16:
        raise ValueError('bad nonce or tag length')
    rk = aes256_round_keys(key)
    h = int.from_bytes(aes_encrypt_block(rk, bytes(16)), 'big')
    x = 0
    for i in range(0, len(ct), 16):
        x = _gmul(x ^ int.from_bytes(ct[i:i + 16].ljust(16, b'\0'), 'big'), h)
    x = _gmul(x ^ (len(ct) * 8), h)
    j0 = iv + b'\0\0\0\1'
    want = (x ^ int.from_bytes(aes_encrypt_block(rk, j0), 'big')).to_bytes(16, 'big')
    if not hmac.compare_digest(want, tag):
        raise ValueError('authentication tag mismatch')
    out = bytearray()
    for n, i in enumerate(range(0, len(ct), 16)):
        ks = aes_encrypt_block(rk, iv + (2 + n).to_bytes(4, 'big'))
        out += bytes(a ^ b for a, b in zip(ct[i:i + 16], ks))
    return bytes(out)


def hkdf_sha256(ikm, salt, info, length=32):
    prk = hmac.new(salt, ikm, hashlib.sha256).digest()
    okm, t, n = b'', b'', 1
    while len(okm) < length:
        t = hmac.new(prk, t + info + bytes([n]), hashlib.sha256).digest()
        okm += t
        n += 1
    return okm[:length]


def open_envelope(env, priv, claim_id):
    if env.get('v') != 1 or env.get('alg') != 'X25519-HKDF-SHA256-AES-256-GCM':
        raise ValueError('unsupported envelope')
    b = lambda k: base64.b64decode(env[k], validate=True)
    epk = b('epk')
    if len(epk) != 32:
        raise ValueError('bad ephemeral key')
    shared = x25519(priv, epk)
    if shared == bytes(32):
        raise ValueError('degenerate shared secret')
    key = hkdf_sha256(shared, claim_id.encode(), b'agentos/managed-bot-token/v1')
    return gcm_open(key, b('iv'), b('ct'), b('tag')).decode('utf-8')


def write_private(path, data):
    fd = os.open(path, os.O_WRONLY | os.O_CREAT | os.O_EXCL, 0o600)
    with os.fdopen(fd, 'wb') as f:
        f.write(data)


def load(path):
    with open(path, 'rb') as f:
        return json.loads(f.read().decode('utf-8'))


def user_fields(u):
    u = u if isinstance(u, dict) else {}
    uid = u.get('id')
    uid = str(uid) if isinstance(uid, int) and not isinstance(uid, bool) and uid > 0 else ''
    name = u.get('username')
    name = name if isinstance(name, str) and re.fullmatch(r'[A-Za-z0-9_]{1,64}', name) else ''
    return uid, name


def main(argv):
    cmd = argv[1] if len(argv) > 1 else ''
    if cmd == 'keygen':  # keygen <private-key-file> -> base64(raw public key)
        priv = os.urandom(32)
        write_private(argv[2], priv)
        print(base64.b64encode(x25519(priv, (9).to_bytes(32, 'little'))).decode())
    elif cmd == 'claim':  # claim <response> <header-file> -> id, link, app link (may be empty); poll secret -> header file
        r = load(argv[2])
        cid, secret, link, app = r.get('id'), r.get('poll_secret'), r.get('link'), r.get('app_link')
        if not (isinstance(cid, str) and re.fullmatch(r'[A-Za-z0-9_-]{8,128}', cid)):
            raise ValueError('bad claim id')
        if not (isinstance(secret, str) and re.fullmatch(r'[A-Za-z0-9_-]{8,256}', secret)):
            raise ValueError('bad poll secret')
        if not (isinstance(link, str) and re.fullmatch(r'https://t\.me/[A-Za-z0-9_]+\?start=[A-Za-z0-9_-]+', link)):
            raise ValueError('bad link')
        # The Mini App link is optional (a manager without a registered Mini App
        # sends none); a malformed one is dropped, never fatal: the chat link works.
        if not (isinstance(app, str) and re.fullmatch(r'https://t\.me/[A-Za-z0-9_]+/[A-Za-z0-9_]{3,30}\?startapp=claim_[A-Za-z0-9_-]+', app)):
            app = ''
        write_private(argv[3], ('X-Poll-Secret: ' + secret + '\n').encode())
        print(cid)
        print(link)
        print(app)
    elif cmd == 'status':  # status <response> -> status, claimer id/username, bot id/username
        r = load(argv[2])
        st = r.get('status') if r.get('status') in ('pending', 'fulfilled') else ''
        print(st)
        print('\n'.join(user_fields(r.get('claimed_by'))))
        print('\n'.join(user_fields(r.get('bot'))))
    elif cmd == 'open':  # open <private-key-file> <claim-id> <response> -> token on stdout
        with open(argv[2], 'rb') as f:
            priv = f.read()
        if len(priv) != 32:
            raise ValueError('bad private key')
        env = load(argv[4]).get('sealed')
        if not isinstance(env, dict):
            raise ValueError('no sealed envelope')
        sys.stdout.write(open_envelope(env, priv, argv[3]))
    else:
        raise SystemExit('usage: keygen|claim|status|open')


try:
    main(sys.argv)
except SystemExit:
    raise
except Exception as e:  # the message never carries key material
    sys.stderr.write('managed-bot helper: %s\n' % e)
    sys.exit(2)
PY
}

CREATE_BOT_TMP=""
create_bot_cleanup() {
  [ -n "$CREATE_BOT_TMP" ] && rm -rf "$CREATE_BOT_TMP"
  CREATE_BOT_TMP=""
}

managed_bot_helper() { # managed_bot_helper <cmd> [args...] — every secret via files/stdout
  python3 -c "$(managed_bot_helper_source)" "$@"
}

# The manager has to be reached over https; plain http is accepted for the
# loopback only (a manager on this same host, and the test suite's stub).
manager_url_ok() { # manager_url_ok <url>
  case "$1" in
    https://?*) return 0 ;;
    http://127.0.0.1:*|http://127.0.0.1|http://localhost:*|http://localhost|http://\[::1\]:*) return 0 ;;
    *) return 1 ;;
  esac
}

ensure_python3_for_create_bot() {
  command -v python3 >/dev/null 2>&1 && return 0
  if command -v apt-get >/dev/null 2>&1; then
    info "installing python3 (opens the sealed bot token)…"
    ${SUDO:-} sh -c 'apt-get update -qq && apt-get install -y -qq python3' >/dev/null 2>&1 || true
  fi
  command -v python3 >/dev/null 2>&1 \
    || die "--create-bot needs python3 to open the sealed token and none could be installed. Install python3, or create the bot in @BotFather and pass --token."
}

create_bot_via_manager() { # sets BOT_TOKEN, CREATED_BOT_USERNAME, CLAIMER_ID, CLAIMER_USERNAME
  local url="${MANAGER_URL%/}" code pub claim claim_id link app_link status lines
  local timeout="${AGENTOS_CREATE_BOT_TIMEOUT_S:-900}" interval="${AGENTOS_CREATE_BOT_POLL_S:-3}"
  [ -n "$url" ] || die "--create-bot needs the manager's URL: pass --manager-url <https://…> (or set \$AGENTOS_MANAGER_URL). Without one, create the bot in @BotFather and pass --token."
  manager_url_ok "$url" || die "--manager-url must be an https:// URL (plain http only for 127.0.0.1/localhost), got '${url}'"
  if [ "$ASSUME_YES" != "1" ] && [ ! -t 0 ]; then
    die "--create-bot asks you to confirm the bot it received and there is no terminal to ask on — pass --yes to accept it unasked."
  fi
  command -v curl >/dev/null 2>&1 || die "--create-bot needs curl."
  ensure_python3_for_create_bot

  CREATE_BOT_TMP="$(umask 077; mktemp -d "${TMPDIR:-/tmp}/agentos-create-bot.XXXXXX")" \
    || die "cannot create a private temp dir for the claim keypair"
  trap create_bot_cleanup EXIT
  local t="$CREATE_BOT_TMP"

  step "Creating your bot through ${url}"
  pub="$(managed_bot_helper keygen "$t/key")" || die "cannot generate the claim keypair"
  printf '{"installer_public_key":"%s"}' "$pub" > "$t/req"
  code="$(curl -sS --max-time 20 -o "$t/claim" -w '%{http_code}' \
    -H 'Content-Type: application/json' --data-binary @"$t/req" \
    "${url}/managed-bots/claims" 2>"$t/curl.err" || true)"
  case "$code" in
    201) : ;;
    404) die "${url} is not a managed-bots manager (404 — the role is off there, or the URL is wrong). Create the bot in @BotFather and pass --token." ;;
    429) die "the manager is rate-limiting claims from this address — wait ten minutes and re-run." ;;
    000) die "cannot reach ${url}: $(head -c 300 "$t/curl.err")" ;;
    *)   die "the manager refused the claim (HTTP ${code}). Create the bot in @BotFather and pass --token." ;;
  esac
  claim="$(managed_bot_helper claim "$t/claim" "$t/poll-header")" \
    || die "the manager answered the claim with something this installer cannot read"
  claim_id="$(sed -n 1p <<<"$claim")"
  link="$(sed -n 2p <<<"$claim")"
  app_link="$(sed -n 3p <<<"$claim")"

  echo
  echo -e "  ${BOLD}Open this link in Telegram and tap \"Create my bot\":${NC}"
  echo
  echo -e "    ${CYAN}${link}${NC}"
  echo
  if [ -n "$app_link" ]; then
    echo -e "  ${BOLD}Or open the manager's Mini App and create the bot there:${NC}"
    echo
    echo -e "    ${CYAN}${app_link}${NC}"
    echo
  fi
  if command -v qrencode >/dev/null 2>&1; then
    qrencode -t ANSIUTF8 -m 2 "$link" 2>/dev/null || true
  else
    info "(no QR code: qrencode is not installed — open the link on your phone)"
  fi
  info "Waiting for the bot (up to $((timeout / 60)) min)…"

  local deadline=$((SECONDS + timeout)) announced="" failures=0
  while :; do
    [ "$SECONDS" -lt "$deadline" ] \
      || die "no bot arrived in time — the claim expired. Re-run to get a new link, or create the bot in @BotFather and pass --token."
    code="$(curl -sS --max-time 20 -o "$t/poll" -w '%{http_code}' \
      -H @"$t/poll-header" "${url}/managed-bots/claims/${claim_id}" 2>"$t/curl.err" || true)"
    case "$code" in
      200|202)
        failures=0
        lines="$(managed_bot_helper status "$t/poll")" || lines=""
        status="$(sed -n 1p <<<"$lines")"
        CLAIMER_ID="$(sed -n 2p <<<"$lines")"
        CLAIMER_USERNAME="$(sed -n 3p <<<"$lines")"
        if [ -n "$CLAIMER_ID" ] && [ -z "$announced" ]; then
          announced=1
          ok "link opened by ${CLAIMER_USERNAME:+@${CLAIMER_USERNAME} }(id ${CLAIMER_ID}) — confirm the new bot in Telegram"
        fi
        if [ "$code" = "200" ] && [ "$status" = "fulfilled" ]; then
          CREATED_BOT_USERNAME="$(sed -n 5p <<<"$lines")"
          break
        fi ;;
      404) die "the claim is gone (expired, or already collected). Re-run to get a new link." ;;
      429) : ;;
      *)
        failures=$((failures + 1))
        [ "$failures" -lt 10 ] || die "the manager stopped answering (last HTTP ${code}). Re-run, or create the bot in @BotFather and pass --token." ;;
    esac
    sleep "$interval"
  done

  # The fulfilled answer is served exactly once; the claim no longer exists on
  # the manager, so from here on a failure means "re-run", never "retry".
  BOT_TOKEN="$(managed_bot_helper open "$t/key" "$claim_id" "$t/poll")" \
    || die "the bot's token arrived but could not be opened (tampered, or not sealed to this run). Nothing was written. Re-run, or use @BotFather and --token."
  create_bot_cleanup
  trap - EXIT
  if ! grep -qE '^[0-9]+:[A-Za-z0-9_-]+$' <<<"$BOT_TOKEN"; then
    BOT_TOKEN=""
    die "the opened token is not a Telegram bot token — nothing was written."
  fi

  local who="${CLAIMER_USERNAME:+@${CLAIMER_USERNAME} }(id ${CLAIMER_ID:-?})"
  ok "bot ${CREATED_BOT_USERNAME:+@${CREATED_BOT_USERNAME} }created by ${who}"
  if [ "$ASSUME_YES" != "1" ]; then
    local answer=""
    read -r -p "$(echo -e "  ${BOLD}Use this bot for the node?${NC} ${DIM}[Y/n]${NC}: ")" answer </dev/tty || answer="n"
    case "$answer" in
      ""|y|Y|yes|YES) : ;;
      *) BOT_TOKEN=""; die "declined — nothing was written. If that is not your account, someone else opened the link first: re-run for a new one." ;;
    esac
  fi
}

# No token given and none to reuse: offer the manager path when a manager URL
# is known and there is a terminal to choose on; otherwise the BotFather prompt,
# exactly as before.
obtain_bot_token() {
  if [ -n "$MANAGER_URL" ] && [ "$ASSUME_YES" != "1" ] && [ -t 0 ]; then
    echo
    info "This node needs its own Telegram bot."
    echo -e "    ${BOLD}1${NC}) Create it for me                  ${DIM}(one tap in Telegram, no token to copy)${NC}"
    echo -e "    ${BOLD}2${NC}) I have a @BotFather token"
    local c=""
    read -r -p "$(echo -e "  ${BOLD}Choice${NC} ${DIM}(1-2)${NC}: ")" c </dev/tty || true
    if [ "${c:-1}" = "1" ]; then
      create_bot_via_manager
      return 0
    fi
  fi
  info "Get one from @BotFather → /newbot. Looks like 123456:ABC-..."
  BOT_TOKEN="$(ask 'Telegram bot token' '' secret)"
}

# --admin defaults to the account that created the bot. Only when no admin was
# named AND none was inherited from .env: an explicit --admin and a re-run's
# sticky admins both outrank it.
default_admin_from_claimer() {
  [ -n "$CLAIMER_ID" ] || return 0
  [ -z "${ADMIN_IDS}${ADMIN_USERNAMES}" ] || return 0
  ADMIN_IDS="$CLAIMER_ID"
  info "admin: ${CLAIMER_USERNAME:+@${CLAIMER_USERNAME} }(id ${CLAIMER_ID}) — the account that created the bot"
}

if [ "$CREATE_BOT" = "1" ] && [ -n "$BOT_TOKEN" ]; then
  die "--create-bot and --token (or \$TELEGRAM_BOT_TOKEN) both given — pick one."
fi
if [ "$NO_TELEGRAM" = "1" ] && [ "$CREATE_BOT" = "1" ]; then
  die "--no-telegram and --create-bot both given — pick one."
fi
if [ "$NO_TELEGRAM" = "1" ] && [ -n "$BOT_TOKEN" ]; then
  die "--no-telegram and --token (or \$TELEGRAM_BOT_TOKEN) both given — pick one."
fi

# The bot token both install channels end up with, from the existing .env's
# contents ($1, empty on a fresh install). Order:
#   1. --create-bot: a NEW bot, outranking whatever .env holds;
#   2. --no-telegram (flag or env): no bot, no question;
#   3. --token / $TELEGRAM_BOT_TOKEN, else the token already in .env;
#   4. no token, but .env carries AGENTOS_NO_TELEGRAM=1: the node was installed
#      without a bot, and a re-run or --upgrade without the flag continues that
#      mode (sticky) instead of dying for want of a token;
#   5. otherwise ask (obtain_bot_token) and die on nothing.
# An empty TELEGRAM_BOT_TOKEN= WITHOUT the marker is NOT the mode: that is a
# lost secret, and it stays fatal. A token on a marked node leaves the mode;
# the marker then drops out of .env (telegram_env_lines / the docker set_env).
resolve_bot_token() { # resolve_bot_token <existing .env contents>
  local envc="${1:-}" marked=0
  if grep -qx 'AGENTOS_NO_TELEGRAM=1' <<<"$envc"; then marked=1; fi
  if [ "$CREATE_BOT" = "1" ]; then
    create_bot_via_manager
  fi
  if [ "$NO_TELEGRAM" = "1" ]; then
    BOT_TOKEN=""
    info "--no-telegram: installing without a Telegram bot"
    return 0
  fi
  if [ -z "$BOT_TOKEN" ] && [ -n "$envc" ]; then
    BOT_TOKEN="$(sed -n 's/^TELEGRAM_BOT_TOKEN=//p' <<<"$envc" | tail -1)"
    if [ -n "$BOT_TOKEN" ]; then info "reusing the bot token from the existing .env"; fi
  fi
  if [ -z "$BOT_TOKEN" ] && [ "$marked" = "1" ]; then
    NO_TELEGRAM=1
    info "the existing .env says AGENTOS_NO_TELEGRAM=1 — continuing without a Telegram bot (--token or --create-bot connects one)"
    return 0
  fi
  if [ -z "$BOT_TOKEN" ] && [ "$CREATE_BOT" != "1" ] && { [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; }; then
    die "a bot token is required and there is no terminal to ask on — pass --token (or \$TELEGRAM_BOT_TOKEN) or --create-bot; a node without a bot: --no-telegram."
  fi
  if [ -z "$BOT_TOKEN" ]; then
    obtain_bot_token
  fi
  [ -n "$BOT_TOKEN" ] || die "a bot token is required (a node without a bot: --no-telegram)."
  if [ "$marked" = "1" ]; then
    info "a bot token is given — leaving the no-Telegram mode (AGENTOS_NO_TELEGRAM drops out of .env)"
  fi
  grep -qE '^[0-9]+:[A-Za-z0-9_-]+$' <<<"$BOT_TOKEN" \
    || warn "that token does not look like a @BotFather token — continuing, but check it if the bot stays silent."
}

# The Telegram half of a bare-metal .env: the token line always (empty in the
# no-Telegram mode), the marker only in that mode — write_env_systemd rewrites
# the file wholesale, so leaving the mode drops the marker by omission.
telegram_env_lines() {
  echo "TELEGRAM_BOT_TOKEN=${BOT_TOKEN}"
  if [ "$NO_TELEGRAM" = "1" ]; then echo "AGENTOS_NO_TELEGRAM=1"; fi
}

# The "Bot" line of the closing summary, shared by both channels.
bot_summary_lines() {
  if [ "$NO_TELEGRAM" = "1" ]; then
    echo -e "  ${BOLD}Bot${NC}        ${YELLOW}not connected${NC} — this node runs WITHOUT Telegram (AGENTOS_NO_TELEGRAM=1)."
    echo "               Node notifications (routines, alerts, notify) are NOT delivered anywhere."
    echo "               Connect a bot: re-run install.sh --upgrade --token <bot-token> (or --create-bot)."
  else
    echo -e "  ${BOLD}Bot${NC}        message it on Telegram — it is already polling."
  fi
}

# Does this .env ($1 = contents) belong to an install that already exists? A
# token says so, and so does the no-Telegram marker (its token is empty) — a
# re-run of a bot-less node must not count as a fresh install for automatic HTTPS.
env_marks_existing_install() {
  grep -qE '^(TELEGRAM_BOT_TOKEN=.|AGENTOS_NO_TELEGRAM=1$)' <<<"${1:-}"
}

# "Which bot would this command line end up with?" — runs the real
# resolve_bot_token against the .env named by the hook's value (empty or a
# missing file = a fresh install) and prints the mode, a hash of the token, the
# existing-install bit automatic HTTPS keys off, and the Telegram lines a
# bare-metal .env would get. No install, no root.
# Driven by scripts/tests/install-no-telegram.test.sh.
if [ -n "${AGENTOS_PRINT_BOT_TOKEN+x}" ]; then
  _bt_env=""
  if [ -n "$AGENTOS_PRINT_BOT_TOKEN" ] && [ -f "$AGENTOS_PRINT_BOT_TOKEN" ]; then
    _bt_env="$(cat "$AGENTOS_PRINT_BOT_TOKEN")"
  fi
  resolve_bot_token "$_bt_env"
  echo "no_telegram=${NO_TELEGRAM}"
  echo "token_sha256=$(printf '%s' "$BOT_TOKEN" | sha256sum | cut -d' ' -f1)"
  echo "existing=$(if env_marks_existing_install "$_bt_env"; then echo 1; else echo 0; fi)"
  echo "--- env ---"
  telegram_env_lines
  exit 0
fi

# "What would --create-bot hand over?" — runs the real claim flow against
# --manager-url (the suite's stub manager) and prints what it would configure,
# the token only as a sha256. No install, no root, no .env.
# Driven by scripts/tests/install-create-bot.test.sh.
if [ -n "${AGENTOS_PRINT_CREATE_BOT:-}" ]; then
  if [ "$CREATE_BOT" = "1" ]; then create_bot_via_manager; else obtain_bot_token; fi
  default_admin_from_claimer
  echo "bot=${CREATED_BOT_USERNAME}"
  echo "claimer=${CLAIMER_ID}:${CLAIMER_USERNAME}"
  echo "admin_ids=${ADMIN_IDS}"
  echo "admin_usernames=${ADMIN_USERNAMES}"
  echo "token_sha256=$(printf '%s' "$BOT_TOKEN" | sha256sum | cut -d' ' -f1)"
  exit 0
fi

# Shared by both install modes (scripts/agentos's own wait_healthz mirrors this
# exactly — keep the two in step). Docker mode still waits on `docker inspect`
# health status below (§8) instead of this: that inline check is unchanged by
# this addition, on purpose.
wait_healthz() {
  for _ in $(seq 1 45); do
    curl -fsS --max-time 3 "http://127.0.0.1:${PORT}/healthz" >/dev/null 2>&1 && return 0
    sleep 2
  done
  return 1
}

# A cloud VM handed over as "active" is usually STILL provisioning: cloud-init
# runs its own apt-get while the user is already pasting the install command
# (the DigitalOcean button gives them a shell within seconds). Any nested
# apt-get then dies with exit 100, "Could not get lock
# /var/lib/dpkg/lock-frontend ... held by process N (apt-get)" — the host is
# fine, we just lost a race. install_systemd passes -o DPkg::Lock::Timeout
# to the apt-get calls it owns; this drops the same timeout into apt's own
# config so apt-get calls we do NOT own (get.docker.com's, above all) wait too.
apt_wait_for_lock() {
  [ -d /etc/apt/apt.conf.d ] || return 0
  printf 'DPkg::Lock::Timeout "300";\n' \
    | $SUDO tee /etc/apt/apt.conf.d/99-agentos-lock-timeout >/dev/null 2>&1 || true
}

# Belt to that suspenders: wait out the provider's first boot before touching
# packages at all. Bounded, and a stuck cloud-init must not hang the install.
wait_for_first_boot() {
  command -v cloud-init >/dev/null 2>&1 || return 0
  cloud-init status >/dev/null 2>&1 || return 0
  case "$(cloud-init status 2>/dev/null)" in
    *running*)
      info "the machine is still on its first boot (cloud-init) — waiting for it"
      if command -v timeout >/dev/null 2>&1; then
        timeout 300 cloud-init status --wait >/dev/null 2>&1 || true
      else
        cloud-init status --wait >/dev/null 2>&1 || true
      fi
      ;;
  esac
}

# Idempotent key upsert into an EXISTING .env, usable from both install modes.
# Deliberately not the docker section's set_env(): that one is defined below both
# call sites of install_autoupdate_timer, so calling it from there would be
# `command not found` under `set -euo pipefail` — in exactly the branch that
# repairs an old node.
#
# `cp` onto the original file rather than `install`/`mv`: the destination keeps
# its own owner and mode that way. On bare metal .env belongs to the service
# account (install_systemd chowns the tree), and handing it back as a root-owned
# copy would take the instance's own config away from it.
env_upsert() { # env_upsert <file> <key> <value>
  local file="$1" key="$2" value="$3" tmp
  [ -f "$file" ] || return 0
  tmp="$(mktemp)"
  { $SUDO grep -v "^${key}=" "$file" 2>/dev/null || true; printf '%s=%s\n' "$key" "$value"; } > "$tmp"
  $SUDO cp "$tmp" "$file"
  rm -f "$tmp"
}

# The node's auto-apply appetite is STICKY across re-runs — the same exception
# the admin pair gets (inherit_admin_from_dotenv above), for the same reason.
# write_env_systemd rewrites .env wholesale from the current flags, and the
# policy migration below rescues the operator's value only while policy.conf
# still exists, which the very run that migrates it deletes. Without this, any
# LATER run of the installer — a contour backfill, --upgrade, a repair run —
# would hand the node back to policy=all and it would silently resume taking
# every eligible release unattended, breaking and major included. The drop-in
# used to give this for free (it was written only when the var was set, and
# never deleted otherwise, so a re-run preserved it); .env has to carry it now.
#
# The precedence this establishes, in full:
#
#   explicit flag/env  >  policy.conf drop-in  >  inherited .env  >  default all
#
# POLICY_INHERITED is what keeps the middle pair the right way round, and it is
# the same device ADMIN_INHERITED is for the admin pair. Inheriting is not the
# same act as being TOLD: every node installed from this release onward has a
# non-empty policy in .env (write_env_systemd writes the default
# unconditionally), so a plain "is it set?" test would let that inherited value
# outrank a drop-in the operator wrote afterwards — and migrate_policy_dropin's
# `rm -f` would then delete their only record of it. Only a flag/env on THIS run
# outranks a drop-in.
#
# An .env written before this key existed yields empty, which is what leaves the
# first run's policy.conf migration free to fire.
#
# What comes back from .env is VALIDATED, because .env is a file the unprivileged
# core owns and can rewrite, and this value is copied into the root poller's unit
# as `Environment=AGENTOS_AUTOUPDATE_POLICY=<value>`. systemd reads one
# Environment= line as SEVERAL assignments when the value contains whitespace, so
# `all AGENTOS_AUTOUPDATE_NOTIFY_CMD=/bin/sh -c …` would hand that root oneshot a
# command to run — the escalation the missing EnvironmentFile= closes, walked back
# in through the value. The enum is the whole defence, and it is also what the
# core's own env schema accepts (apps/api/src/app/config/env.ts), so a value that
# fails here would have refused to let the node boot anyway.
valid_policy() { # valid_policy <value> — the five words the enum admits
  case "${1:-}" in off|security|patch|minor|all) return 0 ;; *) return 1 ;; esac
}
POLICY_INHERITED=0
inherit_policy_from_dotenv() {
  [ -z "${AGENTOS_AUTOUPDATE_POLICY:-}" ] || return 0
  local found
  found="$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null \
    | sed -n 's/^AGENTOS_AUTOUPDATE_POLICY=//p' | tail -1 || true)"
  [ -n "$found" ] || return 0
  if ! valid_policy "$found"; then
    # Not adopted, so this run falls through to the flag/default — and
    # write_env_systemd then rewrites the key with that value, which is how a
    # node whose .env was scribbled on heals itself instead of staying broken.
    warn "ignoring AGENTOS_AUTOUPDATE_POLICY='${found}' in ${INSTALL_DIR}/.env — not one of off|security|patch|minor|all"
    return 0
  fi
  AGENTOS_AUTOUPDATE_POLICY="$found"
  POLICY_INHERITED=1
}

# ─── --no-docker (bare metal / systemd) ────────────────────────────────────
#
# No image, no compose profile: the unit of distribution here is a release
# tarball (scripts/release/pack-tarball.sh output) addressed by stable.json
# (Task 2), unpacked straight onto disk, with systemd — not the docker
# daemon — owning the process lifecycle. Task 6's upgrade swaps
# $INSTALL_DIR/current and restarts the agentos.service unit this installs.

write_env_systemd() {
  local preserved="" pair suffix canonical legacy value
  local instance
  # Read BEFORE the heredoc below truncates the file.
  instance="$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null | sed -n 's/^AGENTOS_INSTANCE=//p' | tail -1 || true)"
  [ -n "$instance" ] || instance="$(default_instance_label)"
  local TRUST_PROXY_SETTING; TRUST_PROXY_SETTING="$(trust_proxy_setting systemd)"
  for pair in \
    REPO_DIR:AGENTOS_REPO_DIR REPO_URL:AGENTOS_CONTEXT_IMPORT_URL \
    REPO_REF:AGENTOS_CONTEXT_IMPORT_REF SYNC_BRANCH:AGENTOS_CONTEXT_IMPORT_REF \
    SYNC_PUSH:AGENTOS_SYNC_PUSH SYNC_IDLE_MS:AGENTOS_SYNC_IDLE_MS \
    SYNC_MAX_MS:AGENTOS_SYNC_MAX_MS SYNC_POLL_MS:AGENTOS_SYNC_POLL_MS \
    SYNC_SUBMODULES:AGENTOS_SYNC_SUBMODULES \
    SYNC_SUBMODULE_DEPTH:AGENTOS_SYNC_SUBMODULE_DEPTH \
    SYNC_SUBMODULE_TIMEOUT_MS:AGENTOS_SYNC_SUBMODULE_TIMEOUT_MS \
    DEPS_ENABLED:AGENTOS_DEPS_ENABLED GITHUB_TOKEN:AGENTOS_GITHUB_TOKEN \
    AUTH_PTY:AGENTOS_AUTH_PTY STATE_MARKER:AGENTOS_STATE_MARKER \
    NODE_KEY:AGENTOS_NODE_KEY PEER_ENDPOINT_FILE:AGENTOS_PEER_ENDPOINT_FILE \
    MCP_PORT:MCP_PORT INTERNAL_API_TOKEN:INTERNAL_API_TOKEN; do
    # The last three are what `agentos ctl` reaches the node with (ClickUp
    # 12418agfwfq). Carried across a re-run like the rest: a re-run that minted a
    # NEW node key would silently lock out every script that holds the old one.
    suffix="${pair%%:*}"; canonical="${pair#*:}"; legacy="RECE$(printf %s IVER_)${suffix}"
    value="$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null | sed -n "s/^${canonical}=//p" | tail -1 || true)"
    [ -n "$value" ] || value="$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null | sed -n "s/^${legacy}=//p" | tail -1 || true)"
    [ -n "$value" ] && preserved="${preserved}${canonical}=${value}
"
  done
  # 0600 from birth: the file carries the bot token, so no umask-default window.
  # ${tag} comes from the caller (install_systemd) via bash dynamic scoping.
  # Every key here is (re)written from the current flags — that is this channel's
  # documented re-run behaviour. The one exception is the admin pair: by the time
  # this runs, inherit_admin_from_dotenv may have refilled it from the .env this
  # call is about to overwrite, so a re-run without --admin keeps its admins.
  $SUDO install -m 600 /dev/null "$INSTALL_DIR/.env"
  $SUDO tee "$INSTALL_DIR/.env" >/dev/null <<EOF
$(telegram_env_lines)
TELEGRAM_ADMIN_USER_IDS=${ADMIN_IDS}
TELEGRAM_ADMIN_USERNAMES=${ADMIN_USERNAMES}
PORT=${PORT}
MINIAPP_PORT=${PORT}
# Loopback bind: only Caddy (443) faces the network; the origin stays private.
HOST=127.0.0.1
# Which hop in front of the node express may believe (apps/api/src/app/trust-proxy.ts).
# --domain puts Caddy on THIS host talking to 127.0.0.1:${PORT}, so the hop to
# trust is the loopback and nothing else; --no-https has no proxy at all and
# leaves this empty, which means the node believes no X-Forwarded-* header from
# anyone. Written from the flags on every re-run, like every other key here.
TRUST_PROXY=${TRUST_PROXY_SETTING}
AGENTOS_VERSION=${tag}
TELEGRAM_MCP_DB_PATH=${INSTALL_DIR}/data/messages.db
AGENTOS_SEARCH_DB_PATH=${INSTALL_DIR}/data/search.db
AGENTOS_DATA_DIR=${INSTALL_DIR}/data
AOP_STATE_DIR=${INSTALL_DIR}/data/.aop
MINIAPP_DIST_DIR=${INSTALL_DIR}/current/miniapp-dist
# The update channel, in the one place both halves of it read: the in-core
# detector (which pokes) and the root poller (which decides and applies) load
# this same file, so they can never disagree about the channel, the node's
# appetite, or where the signal files are. The paths are written out rather than
# derived per consumer — a named instance has install root /opt/<user> but unit
# name agentos-<user>, so two derivations would land in two directories.
AGENTOS_CHANNEL=${CHANNEL}
AGENTOS_AUTOUPDATE_POLICY=${AGENTOS_AUTOUPDATE_POLICY:-all}
AGENTOS_SIGNAL_INBOX=${INSTALL_DIR}/signals
AGENTOS_SIGNAL_OUTBOX=${HOST_PREFIX}/var/lib/${SERVICE_NAME}/outbox
EOF
  [ -n "$preserved" ] && printf '%s' "$preserved" | $SUDO tee -a "$INSTALL_DIR/.env" >/dev/null
  # Without these two `agentos ctl status` — the token-free health check the
  # install guide recommends — answered "cannot tell where this node listens",
  # and past that "AGENTOS_NODE_KEY is not set", on every default install
  # (ClickUp 12418agfwfq). The endpoint file sits in the data directory the
  # service account owns, so the core can write it at boot; the key is generated
  # straight into the 0600 file and never echoed. A pinned MCP_PORT already says
  # where the node listens, so it suppresses the endpoint default. Existing nodes
  # get the same two through `agentos upgrade` (ensure_ctl_env, scripts/agentos).
  case "$preserved" in
    *AGENTOS_PEER_ENDPOINT_FILE=*|*MCP_PORT=*) ;;
    *) echo "AGENTOS_PEER_ENDPOINT_FILE=${INSTALL_DIR}/data/peer-endpoint.json" \
         | $SUDO tee -a "$INSTALL_DIR/.env" >/dev/null ;;
  esac
  case "$preserved" in
    *AGENTOS_NODE_KEY=*) ;;
    *) { printf 'AGENTOS_NODE_KEY='; od -An -tx1 -N32 /dev/urandom | tr -d ' \n'; echo; } \
         | $SUDO tee -a "$INSTALL_DIR/.env" >/dev/null ;;
  esac
  # The token /internal/* demands (12418agg7un): without it the core answers 404
  # to root's going-down notice and to the record-out hook. Carried across a
  # re-run like the node key above; generated once, never echoed.
  case "$preserved" in
    *INTERNAL_API_TOKEN=*) ;;
    *) { printf 'INTERNAL_API_TOKEN='; od -An -tx1 -N32 /dev/urandom | tr -d ' \n'; echo; } \
         | $SUDO tee -a "$INSTALL_DIR/.env" >/dev/null ;;
  esac
  # The alert label (default_instance_label above): an operator's own value
  # survives a re-run, otherwise a named instance gets its unit name.
  if [ -n "$instance" ]; then
    echo "AGENTOS_INSTANCE=${instance}" | $SUDO tee -a "$INSTALL_DIR/.env" >/dev/null
  fi
  $SUDO chmod 600 "$INSTALL_DIR/.env"
  # Explicit if, NOT `[ -n ] && …`: as the function's last command, a false
  # test would become its exit status and `set -e` would kill the install at
  # the call site — exactly the --no-https path, before the unit even exists.
  if [ -n "$DOMAIN" ]; then
    echo "MINIAPP_URL=https://${DOMAIN}/app" | $SUDO tee -a "$INSTALL_DIR/.env" >/dev/null
  fi
}

# The two signal directories, and why they are TWO. The core writes pokes, root
# writes results; one shared writable directory would let a compromised core
# replace result.json with a symlink and have root write through it. Separate
# ownership removes that without a single check in either program.
#
#   inbox  — $INSTALL_DIR/signals, owned by the service account so the core can
#            write. Inside the install root because that is the tree the
#            service account owns.
#   outbox — /var/lib/<unit>/outbox, root-owned, group = the service account so
#            the core can READ result.json without being able to create
#            anything there. Deliberately OUTSIDE the install root: install.sh
#            chowns that whole tree to the service account on every re-run.
#
# Keyed off SERVICE_NAME, not the install root's basename: `--user hub` gives
# /opt/hub but the unit is agentos-hub, and the poller's own fallback would
# derive /var/lib/hub. write_env_systemd writes the resulting path into .env,
# which is what keeps every consumer on this one directory.
#
# WHO the core is differs by install mode, and only that differs — same split,
# same modes, two spellings of one identity:
#
#   systemd — the unix service account this script creates.
#   docker  — uid 1001 inside the image, and NO host account at all (`--user` is
#             refused in docker mode, and useradd only ever runs on the systemd
#             path). `chown agentos:agentos` there would fail outright on a
#             docker-only host, and would still be wrong if some unrelated
#             `agentos` account happened to exist: the container writes as 1001
#             whatever the host calls it.
CORE_CONTAINER_UID=1001   # docker/Dockerfile.node: useradd -u 1001 -g nodejs
CORE_CONTAINER_GID=1001   # docker/Dockerfile.node: groupadd -g 1001 nodejs
create_signal_dirs() {
  local outbox="${HOST_PREFIX}/var/lib/${SERVICE_NAME}/outbox"
  local inbox_owner="${SERVICE_USER}:${SERVICE_USER}" outbox_group="${SERVICE_USER}"
  if [ "$INSTALL_MODE" = "docker" ]; then
    inbox_owner="${CORE_CONTAINER_UID}:${CORE_CONTAINER_GID}"
    outbox_group="${CORE_CONTAINER_GID}"
  fi
  # Same guard, same reason, and the same PER-DIRECTORY order as the CLI's
  # ensure_signal_dirs — guard, mkdir, chmod, chown, one directory at a time, so
  # that in both files exactly one process stands between a guard and the chmod it
  # protects. Kept in step BY HAND; the two differ only where the message does
  # (this one has no six-hourly timer to reassure anyone about yet). The ordering
  # claim is checked, not merely checkable: scripts/tests/agentos-signals.test.sh
  # traces BOTH functions — this one through its AGENTOS_PRINT_SIGNAL_DIRS
  # dry-run — and reads the commands that run between each `plain_dir_ok` and the
  # `chmod` it guards. Anything but the one mkdir fails. That test was blind to
  # this file until it was made to trace it, and blind to guards altogether
  # before that, so the claim stood while the code drifted. $INSTALL_DIR belongs to the
  # service account (the chown -R below runs on every re-run) and the core runs
  # unconfined, so it can swap `signals` for a symlink
  # and have the chown/chmod land on its target; /etc/systemd/system would hand it
  # every unit root runs. Refuse rather than `chown -h`-retarget: retargeting as a
  # SUBSTITUTE for refusing would leave the attacker's link in place and the node
  # quietly unable to poke, trading a loud failure for a silent one. (`-h` still
  # goes on the chown below — as a belt on top of the refusal, never instead of
  # it; see the ordering note there.) Skipping one directory is never fatal here
  # either — the timer still covers the node.
  # Guard FIRST, create SECOND, and one mkdir per directory: `mkdir -p` over a
  # symlink to a directory succeeds silently (so its exit status says nothing
  # about what is there), over a dangling one it fails — and a single
  # `mkdir -p a b` would let either name take the other down with it.
  #
  # chmod, then `chown -h` — and the residual stated as what THIS CODE does and
  # what a winner gets. This block asserts nothing about what any tool offers on
  # any platform: three such claims were written here and two were wrong, and the
  # versions that decide them belong to the operator's host, not to us.
  #
  # `chown -h` does not close the race and is not the response to a planted
  # symlink: refusing is, above. It runs on a directory just verified, where it
  # is a no-op except in the one case that matters. Nothing here makes
  # check-and-act atomic; what `-h` changes is what LOSING costs. Lost with it,
  # the ownership change lands on the link itself and the target keeps its own
  # uid/gid. Lost without it, root hands the service account whatever the link
  # named, and /etc/systemd/system is every unit root runs.
  #
  # The chmod is a plain chmod on that same just-verified path, so a link
  # swapped in before it runs IS followed. What that wins an attacker: a target
  # that was tighter, widened to 0750 or 0755 — a confidentiality loss, and a
  # denial of service against anything relying on the old mode. What it does not
  # win: ownership, which does not move; or privilege, because the modes this
  # code passes carry no special digit and so cannot ADD setuid or setgid to
  # anything. (Only that half is claimed. Whether such a bit already on the
  # target survives is a question about the host's chmod, and this block does not
  # answer those.) Which is why the chmod goes first, while the guard's answer is
  # newest, and why that ordering is pinned by a test — of BOTH files' windows —
  # rather than left to prose.
  if plain_dir_ok "$INSTALL_DIR/signals" "update-signal inbox"; then
    $SUDO mkdir -p "$INSTALL_DIR/signals"
    $SUDO chmod 0750 "$INSTALL_DIR/signals"
    $SUDO chown -h "$inbox_owner" "$INSTALL_DIR/signals"
  fi
  if plain_dir_ok "$outbox" "update-signal outbox"; then
    $SUDO mkdir -p "$outbox"
    $SUDO chmod 0750 "$outbox"
    $SUDO chown -h "root:${outbox_group}" "$outbox"
  fi
  # The outbox's PARENT, 0755 so the core can traverse into a directory it is not
  # allowed to list. Guarded like the other two rather than argued about: it is
  # root's, under a root-owned /var/lib, so no unprivileged process can plant a
  # link here today — and "today" is not a property a root chmod should rest on.
  # The mkdir is idempotent and is NOT here to cover a reachable case: refusing
  # the outbox above requires something to exist at $STATE/outbox, which requires
  # $STATE itself to exist, so by the time this runs it always does. It is here
  # so that this block does not silently depend on the block above having created
  # it for us — which is the kind of coupling that becomes false later, and a
  # `chmod` on a path that does not exist fails under `set -e`.
  #
  # NOT handled, and stated because the benign case beside it IS an asserted
  # property: a DANGLING symlink at this path still kills the install at rc 1,
  # with a bare `mkdir` error, before the guard below is ever consulted — the
  # outbox above is created first, and its `mkdir -p` walks this component. The
  # guard is leaf-only: it covers the name it is handed, never that name's
  # parents. Both need /var/lib to be writable by the core, which it is not.
  if plain_dir_ok "${HOST_PREFIX}/var/lib/${SERVICE_NAME}" "update-signal state directory"; then
    $SUDO mkdir -p "${HOST_PREFIX}/var/lib/${SERVICE_NAME}"
    $SUDO chmod 0755 "${HOST_PREFIX}/var/lib/${SERVICE_NAME}"
  fi
}

# The docker channel's .env keys for the same two directories. Three readers
# share that file on a docker host, and two of them need DIFFERENT values for
# the same idea, so the mount sources get keys of their own:
#
#   AGENTOS_SIGNAL_INBOX / _OUTBOX       host paths. What the ROOT POLLER is
#       given — not by reading this file (its unit has no EnvironmentFile=: the
#       core owns .env and a root unit must not take an environment from it) but
#       because install_autoupdate_timer and the CLI's reconcile_units copy these
#       values into the unit as Environment= lines. The poller runs on the host in
#       docker mode exactly as it does on bare metal, and its own fallback would
#       derive /var/lib/<basename of --dir>/outbox, so these are what keep it on
#       the directory this script actually created.
#       They also ride into the container through compose's `env_file:`, where
#       the compose `environment:` block overrides them with /signals and
#       /signals-out (environment: outranks env_file for one key).
#   AGENTOS_SIGNAL_INBOX_HOST / _OUTBOX_HOST   the same host paths, read by
#       COMPOSE's ${…} interpolation for the two bind-mount sources, and by
#       nothing else. Separate names rather than reusing the pair above because
#       that pair already means "the container's path" everywhere inside the
#       container: one key with two meanings three lines apart in one file is
#       how someone later deletes the "redundant" override. Compose interpolation
#       also prefers an exported shell variable over .env, so reusing the plain
#       key would let a stray AGENTOS_SIGNAL_INBOX=/signals in the operator's
#       shell silently turn the MOUNT SOURCE into the host's /signals.
#
# env_upsert, not the docker section's set_env(): same reason install_autoupdate_timer
# gives above — set_env is defined 750 lines below this, so only env_upsert can
# also be exercised by the AGENTOS_PRINT_SIGNAL_DIRS dry-run.
write_signal_env_docker() {
  local envfile="$INSTALL_DIR/.env" outbox="${HOST_PREFIX}/var/lib/${SERVICE_NAME}/outbox"
  # In §5 .env already exists (set_env AGENTOS_IMAGE made it); env_upsert is a
  # no-op on a missing file, so create it here rather than silently write nothing.
  [ -f "$envfile" ] || install -m 600 /dev/null "$envfile"
  env_upsert "$envfile" AGENTOS_SIGNAL_INBOX       "${INSTALL_DIR}/signals"
  env_upsert "$envfile" AGENTOS_SIGNAL_OUTBOX      "$outbox"
  env_upsert "$envfile" AGENTOS_SIGNAL_INBOX_HOST  "${INSTALL_DIR}/signals"
  env_upsert "$envfile" AGENTOS_SIGNAL_OUTBOX_HOST "$outbox"
}

# "What would this command line lay down for the signal channel, and for whom?"
# The docker path cannot be dry-run as a whole — it wants a daemon, a registry
# and a compose up — so the two functions above are exercised here directly,
# against a temp install root (--dir) and a temp stand-in for the host's /
# ($AGENTOS_PRINT_SIGNAL_DIRS), the same early-exit contract as
# AGENTOS_PRINT_AUTOUPDATE below. The MODE is not passed in: it is resolved from
# the real flags, so what the test observes is the real branch.
# Driven by scripts/tests/agentos-signals.test.sh.
if [ -n "${AGENTOS_PRINT_SIGNAL_DIRS:-}" ]; then
  SUDO="${SUDO:-}"                       # not yet resolved this early
  HOST_PREFIX="$AGENTOS_PRINT_SIGNAL_DIRS"
  $SUDO mkdir -p "$INSTALL_DIR"
  create_signal_dirs
  if [ "$INSTALL_MODE" = "docker" ]; then write_signal_env_docker; fi
  echo "mode=${INSTALL_MODE}"
  exit 0
fi

# The exit journal's root hooks (fleet stability spec §8.1, ClickUp 12418agg8w8):
# ROOT-OWNED copies of the two scripts agentos.service runs as ExecStartPre=-+ /
# ExecStopPost=-+, under /usr/local/libexec/<unit>/, plus the shared exit watcher
# template. Copies, never the release tree itself: that tree is chowned to the
# service account below, and a `+` line pointing into it would run what that
# account wrote there as root. Per unit, so two instances on different releases
# never swap each other's hooks. Kept in step BY HAND with the CLI's
# install_exit_hooks (scripts/agentos), which does the same on every upgrade.
# Best-effort: the unit's `-` prefix tolerates a missing hook.
install_exit_hooks() { # install_exit_hooks <profiles-dir>
  local pdir="$1" f libexec="/usr/local/libexec/${SERVICE_NAME}"
  # $SUDO on the reads: $INSTALL_DIR can be the account's 0700 $HOME.
  $SUDO test -f "$pdir/agentos-record-exit" || return 0
  plain_dir_ok "$libexec" "exit-journal hook directory" || return 0
  $SUDO mkdir -p "$libexec" && $SUDO chmod 0755 "$libexec" || { warn "could not create $libexec — the exit journal stays off"; return 0; }
  for f in agentos-record-exit agentos-stamp-version agentos-exit-watch; do
    $SUDO test -f "$pdir/$f" || continue
    if $SUDO install -m 0755 "$pdir/$f" "$libexec/$f.tmp" && $SUDO mv -f "$libexec/$f.tmp" "$libexec/$f"; then
      :
    else
      $SUDO rm -f "$libexec/$f.tmp" 2>/dev/null || true
      warn "could not install $libexec/$f"
    fi
  done
  # The recovery watcher's pair (ClickUp 12418aghqj8) rides the same path; its
  # timer instance is enabled with the node's units below.
  for f in agentos-exit-watch@.service agentos-recovery-watch@.service agentos-recovery-watch@.timer; do
    $SUDO test -f "$pdir/$f" || continue
    $SUDO install -m 0644 "$pdir/$f" "/etc/systemd/system/$f" || warn "could not install $f"
  done
  ok "exit journal hooks → ${libexec}, journal → /var/lib/${SERVICE_NAME}/exits.jsonl"
}

install_systemd() {
  # A second instance on this host must not take a port its neighbour already
  # owns (12418agjuhx) — refused before anything is installed.
  check_instance_port_free
  step "System packages"
  export DEBIAN_FRONTEND=noninteractive
  # DPkg::Lock::Timeout: on a fresh droplet's FIRST boot the provider agent
  # (cloud-init, unattended-upgrades) still holds the apt/dpkg lock — wait for
  # it (up to 300s) instead of dying on "could not get lock". wait_for_first_boot
  # gets us out of the busiest window first; the timeout covers the rest.
  wait_for_first_boot
  apt_wait_for_lock
  $SUDO apt-get -o DPkg::Lock::Timeout=300 update -qq
  # `acl` (setfacl/getfacl): reconcile_secret_reader_acls re-asserts the rx ACL
  # of any declared external secret reader on every run — see --secret-reader.
  # `sudo` (sudo + visudo): the host-authority drop-in below is validated with
  # visudo and is useless without sudo. A minimal Debian run as root ships
  # neither, and the drop-in used to be skipped there with a warning while the
  # install still reported success (12418agfwft).
  # The base set of the node (git, gh, bubblewrap, python3, ...) is NOT listed
  # here: it is the core dependency list's, installed below from the release
  # by `check-core-dependencies --install` (12418agn2cw). curl, jq and
  # ca-certificates stay because this script itself needs them to fetch the
  # release; zstd unpacks it.
  # The apt snapshot first, before this script installs anything: the drift
  # check's apt zone is `apt-mark showmanual` minus it (12418agn2cw).
  snapshot_apt_manual
  $SUDO apt-get -o DPkg::Lock::Timeout=300 install -y -qq ffmpeg tmux curl zstd jq ca-certificates acl sudo

  # Automatic HTTPS (12418agh2ky): resolved here, after curl/iproute are in
  # place and before write_env_systemd keys MINIAPP_URL off DOMAIN. Caddy holds
  # one /etc/caddy/Caddyfile per host, so a named instance asking for
  # --auto-https never gets sslip.io — the tunnel is per instance.
  if [ "$HTTPS_MODE" = "auto" ] && agentos_name_applies "$AUTO_HTTPS_HAD_TOKEN"; then
    # Stage 0 (12418agnq7h): the name is taken once the node runs, below; the
    # ladder is resolved only if it does not come (agentos_name_fallback).
    step "HTTPS — automatic: an AgentOS name first (no domain given)"
    HTTPS_MODE="name"; AUTO_HTTPS="name"; DOMAIN=""
    info "names service ${NAMES_URL}; --no-agentos-name skips this step."
  elif [ "$HTTPS_MODE" = "auto" ]; then
    step "HTTPS — automatic (no domain given)"
    auto_https_pick
    if [ "$AUTO_HTTPS" = "sslip" ] && [ "$SERVICE_NAME" != "agentos" ]; then
      HTTPS_MODE="quick"; AUTO_HTTPS="quick"; DOMAIN=""
      AUTO_HTTPS_REASON="a named instance cannot claim the host's single Caddyfile"
    fi
    auto_https_announce
  fi

  step "Release"
  local manifest tag tarball sha node_ver url
  manifest="$(curl -fsSL --max-time 30 \
    "https://github.com/try-agent-os/agentos/releases/latest/download/stable.json")" \
    || die "cannot resolve the stable channel"
  tag="$(jq -r .version <<<"$manifest")"
  tarball="$(jq -r .tarball <<<"$manifest")"
  sha="$(jq -r .tarball_sha256 <<<"$manifest")"
  node_ver="$(jq -r .node_version <<<"$manifest")"
  url="https://github.com/try-agent-os/agentos/releases/download/${tag}/${tarball}"
  ok "channel stable → ${tag}"

  # A re-run over an EXISTING install must not move versions behind the
  # operator's back. `agentos upgrade` snapshots the database first and records
  # a rollback pointer; this script does neither, so silently following the
  # channel here would run new migrations on live data with no way back
  # (issue #106 — observed on a live node: a config-only re-run took it from
  # v2.3.0 to v2.4.0 with no backup). Config is still refreshed either way;
  # only the version is pinned.
  local installed="" deferred_upgrade="" decision=""
  if [ -L "$INSTALL_DIR/current" ]; then
    installed="$(basename "$($SUDO readlink "$INSTALL_DIR/current")")"
  fi
  decision="$(version_decision "$tag" "$installed" "$ALLOW_UPGRADE")"
  local keep_version=0
  case "$decision" in
    keep\ *)
      keep_version=1
      warn "installed ${installed}; channel has ${tag} — keeping ${installed}"
      info "this re-run refreshes config only. To move versions:"
      info "  agentos upgrade          — snapshots the database first, health-gated"
      info "  or re-run with --upgrade"
      tag="$installed"; url="" ;;
    upgrade\ *)
      deferred_upgrade="$tag"
      info "will upgrade ${installed} → ${tag} through the CLI (it takes the backup)"
      tag="$installed"; url="" ;;
  esac

  step "Service user + layout"
  # $HOME IS the install root (useradd -d): ~/.claude (CLI state) and ~/.ssh (the
  # deploy key core-entrypoint.sh writes) then follow a custom --dir instead of
  # landing in a home the install knows nothing about.
  id "$SERVICE_USER" >/dev/null 2>&1 || \
    $SUDO useradd -r -m -d "$INSTALL_DIR" -s /usr/sbin/nologin "$SERVICE_USER"
  # logs/: the node's own log file lives here (the unit appends stdout+stderr to
  # logs/node.log — see agentos.service), so the operator can self-diagnose from
  # inside the instance without journalctl or root. Owned by the service
  # account (chown -R below), world-readable once systemd
  # creates the file.
  $SUDO mkdir -p "$INSTALL_DIR"/{versions,data,backups,logs}
  create_signal_dirs

  step "Node ${node_ver} (vendored)"
  # A kept version keeps the runtime it has: node_ver comes from the CHANNEL's
  # manifest, so swapping it here would run an older release under a newer Node
  # than it shipped with — the same "don't move things behind the operator" rule
  # as the version itself. A missing runtime is still installed (repair path).
  if [ "$keep_version" = 1 ] && [ -x "$INSTALL_DIR/node/bin/node" ]; then
    info "keeping the runtime this release was installed with"
  elif [ ! -x "$INSTALL_DIR/node/bin/node" ] || \
     [ "$("$INSTALL_DIR/node/bin/node" --version)" != "v${node_ver}" ]; then
    curl -fsSL "https://nodejs.org/dist/v${node_ver}/node-v${node_ver}-linux-x64.tar.xz" \
      -o /tmp/node.tar.xz
    $SUDO rm -rf "$INSTALL_DIR/node" && $SUDO mkdir -p "$INSTALL_DIR/node"
    $SUDO tar -xJf /tmp/node.tar.xz -C "$INSTALL_DIR/node" --strip-components=1
    rm /tmp/node.tar.xz
  fi
  ok "node $("$INSTALL_DIR/node/bin/node" --version)"

  step "Core ${tag}"
  if [ ! -d "$INSTALL_DIR/versions/$tag" ]; then
    curl -fsSL "$url" -o "/tmp/${tarball}"
    echo "${sha}  /tmp/${tarball}" | sha256sum -c - || die "tarball checksum mismatch"
    $SUDO mkdir -p "$INSTALL_DIR/versions/$tag"
    $SUDO tar --use-compress-program=unzstd -xf "/tmp/${tarball}" -C "$INSTALL_DIR/versions/$tag"
    rm "/tmp/${tarball}"
  fi
  $SUDO ln -sfn "$INSTALL_DIR/versions/$tag" "$INSTALL_DIR/current"

  step "Base set (core dependency list)"
  install_core_deps_from_list "$INSTALL_DIR/current" "$INSTALL_DIR/node/bin/node"
  # `bubblewrap` came from the list; ensure_bwrap adds the AppArmor profile it
  # needs on Ubuntu 24.04 (and installs it itself when the list could not).
  ensure_bwrap

  step "Claude Code CLI"
  # Pinned to the version the image bakes; the manifest is authoritative later
  # (add claude_code_version to stable.json when it first diverges — YAGNI now).
  # npm's shebang is `#!/usr/bin/env node` and the vendored node is not on
  # sudo's secure_path, so run npm through the vendored node explicitly AND put
  # its bin dir on PATH for any child `node` processes npm spawns.
  $SUDO env PATH="$INSTALL_DIR/node/bin:$PATH" \
    "$INSTALL_DIR/node/bin/node" "$INSTALL_DIR/node/bin/npm" \
    install -g --prefix "$INSTALL_DIR/node" "@anthropic-ai/claude-code@2.1.354"

  step "Config + unit"
  # Snapshot what a RUNNING node booted with, before this run rewrites any of
  # it: adopt_contour_changes restarts the unit at the end if it moved.
  local was_active=0 cfg_before
  if $SUDO systemctl is-active --quiet "$SERVICE_NAME" 2>/dev/null; then was_active=1; fi
  cfg_before="$(node_config_fingerprint)"
  # Before the wholesale rewrite, never after: .env is the only place a narrowed
  # auto-update policy still lives once the drop-in is gone.
  inherit_policy_from_dotenv
  write_env_systemd
  # Contour secrets land in .env right after the base keys, so the systemd unit's
  # EnvironmentFile=.env carries them into the running node from its very first
  # boot — GH_TOKEN and the rest are present with nothing added by hand later.
  merge_contour_secrets
  # scripts/release/agentos.service ships with every path spelled as the
  # literal default install root — that IS its placeholder convention (see the
  # comment at the top of that file). A plain cp only works for the default
  # --dir; retargeting every occurrence (EnvironmentFile, ExecStart*,
  # WorkingDirectory, StandardOutput/StandardError alike) is what
  # makes a custom --dir actually boot instead of pointing the unit at
  # a root that does not exist.
  # $SUDO on the READ too, not just the tee: $INSTALL_DIR is the agentos
  # service account's $HOME (useradd -r -m), which can be 0700 — under sudo
  # (not already root), plain `sed` as the invoking user would fail to even
  # open the template before `tee` ever runs.
  # User=/Group= are substituted on their own anchored lines, AFTER the path
  # rewrite: the account name is a substring of every install path, so a global
  # s|agentos|<user>| would corrupt them. Anchored ^User= can only ever hit the
  # two lines it is meant to.
  # The hooks the unit runs as root, BEFORE the unit that runs them.
  install_exit_hooks "$INSTALL_DIR/current/profiles"
  $SUDO sed -e "s|/opt/agentos|${INSTALL_DIR}|g" \
            -e "s|^User=agentos$|User=${SERVICE_USER}|" \
            -e "s|^Group=agentos$|Group=${SERVICE_USER}|" \
            "$INSTALL_DIR/current/profiles/agentos.service" \
    | $SUDO tee "/etc/systemd/system/${SERVICE_NAME}.service" >/dev/null
  # Before the tree chown, so the passport is the service account's like the
  # rest of data/: where this node came from, for the node itself (12418agjuhx).
  # `installed` was read from the `current` link before this run replaced it.
  write_install_passport "$tag" "$([ -n "$installed" ] && echo 1 || echo 0)"
  $SUDO chown -R "${SERVICE_USER}:${SERVICE_USER}" "$INSTALL_DIR"
  # AFTER the tree chown: record any newly-declared external secret readers and
  # (re)apply their ACLs, so a reader survives this re-run and every later update
  # without a manual setfacl. No-op when none are declared.
  persist_secret_readers
  reconcile_secret_reader_acls
  # The shared usage-sampler store (--usage-group / an existing declaration):
  # BEFORE the start below, so a fresh node boots already in the group. An
  # explicit --usage-group that cannot be honoured stops the install; a stale
  # declaration on a re-run only warns, like every other reconcile.
  persist_usage_group || die "--usage-group: the declaration could not be written"
  if ! reconcile_usage_group "${HOST_PREFIX}/var/lib" "${HOST_PREFIX}/etc/systemd/system" "$SERVICE_NAME" "$SERVICE_USER"; then
    [ -n "$USAGE_GROUP" ] && die "--usage-group ${USAGE_GROUP}: refused (see above) — nothing was chgrp'ed or repaired"
    warn "usage-group reconciliation refused (see above) — the node keeps its private usage store"
  fi
  $SUDO systemctl daemon-reload
  $SUDO systemctl enable --now "$SERVICE_NAME"
  # The host recovery watcher's clock (ClickUp 12418aghqj8); a no-op run until
  # an upgrade has installed the stable recovery runner.
  if $SUDO test -f /etc/systemd/system/agentos-recovery-watch@.timer; then
    $SUDO systemctl enable --now "agentos-recovery-watch@${SERVICE_NAME}.timer" >/dev/null 2>&1 \
      || warn "could not enable agentos-recovery-watch@${SERVICE_NAME}.timer"
  fi

  # Stage 0: the AgentOS name, or — on any refusal — a clean rollback and the
  # ladder below, exactly as if the name had never been tried (I1).
  if [ "$AUTO_HTTPS" = "name" ]; then
    agentos_name_stage || agentos_name_fallback
  fi

  if [ "$HTTPS_MODE" = "caddy" ]; then
    step "HTTPS (Caddy)"
    # Same Caddyfile the compose "caddy" profile mounts (docker/Caddyfile,
    # shipped in profiles/ — see docker/Dockerfile.node), with the compose
    # env-substitution placeholder and the docker-network upstream hostname
    # swapped for what a bare-metal box actually has: a known domain and the
    # node listening on loopback.
    # /etc/caddy/Caddyfile is one file per host: a second instance would
    # overwrite the first instance's vhost instead of adding to it. Until this
    # renders a per-instance snippet, only the default install may claim it.
    [ "$SERVICE_NAME" = "agentos" ] || \
      die "--domain writes the single /etc/caddy/Caddyfile — a second instance would clobber the first. Use --no-https here and put this instance behind your own vhost on 127.0.0.1:${PORT}"
    if install_caddy_systemd; then
      ok "caddy → https://${DOMAIN} (127.0.0.1:${PORT})"
    elif [ "$AUTO_HTTPS" = "sslip" ]; then
      # The automatic choice never fails the install: the settle step below
      # skips the certificate wait and falls back to the tunnel / bot only.
      warn "caddy could not be installed or started — the automatic sslip.io name is dropped"
      AUTO_HTTPS_CADDY_FAILED=1
    else
      die "caddy could not be installed or started for --domain ${DOMAIN}: see apt / journalctl -u caddy"
    fi
  fi

  # sslip.io is kept only with a valid certificate; a quick tunnel (asked for or
  # fallen back to) is laid down here; any other mode removes a tunnel an
  # earlier run left publishing the node.
  if [ "$AUTO_HTTPS" = "name" ]; then
    : # the AgentOS name is served by Caddy behind the core's frpc: nothing to settle
  elif [ -n "$AUTO_HTTPS" ] || [ "$HTTPS_MODE" = "quick" ]; then
    settle_auto_https_systemd
  else
    remove_quick_tunnel_systemd
  fi

  step "Health"
  wait_healthz || { $SUDO journalctl -u "$SERVICE_NAME" -n 50 --no-pager; die "node did not become healthy"; }
  ok "node is healthy"

  # Check out the contour's repos and authenticate gh/git — as the service
  # account, using the token now in .env. Best-effort per repo: a repo that will
  # not clone must not fail an otherwise-healthy install.
  setup_contour_repos
  # `enable --now` above did not touch an already-running node, and the clones
  # just landed after its boot: restart once if either left it stale.
  adopt_contour_changes "$was_active" "$cfg_before"

  # The CLI needs to know WHICH install it operates on. For the default node
  # that is its own built-in default, so it stays the plain symlink it has
  # always been; a named instance gets a two-line wrapper that pins the three
  # coordinates (root, unit, port) before exec'ing the very same script.
  if [ "$SERVICE_NAME" = "agentos" ]; then
    $SUDO ln -sfn "$INSTALL_DIR/current/profiles/agentos" /usr/local/bin/agentos
  else
    $SUDO tee "/usr/local/bin/${SERVICE_NAME}" >/dev/null <<EOF
#!/bin/sh
# AgentOS CLI for the '${SERVICE_USER}' instance — written by install.sh.
#
# The CLI this execs lives in the RELEASE TREE, so its behaviour depends on
# which release is currently installed. A tree older than per-instance support
# IGNORES the four variables below and operates on the default instance
# instead: it stops \`agentos.service\`, chowns this install to \`agentos\`, waits
# on a health check that the still-running old process answers — and reports
# success while leaving THIS node one restart away from not starting at all.
# That is not hypothetical; it is what an upgrade from such a tree did.
#
# So probe the CLI for the concept before handing it the instance. A source
# probe, not a --flag: the whole point is that the old CLI does not know the
# question, so it cannot answer it truthfully either.
CLI=${INSTALL_DIR}/current/profiles/agentos
if ! grep -q AGENTOS_SERVICE "\$CLI" 2>/dev/null; then
  echo "agentos: the CLI in ${INSTALL_DIR}/current predates per-instance support," >&2
  echo "         so it would manage the DEFAULT instance instead of '${SERVICE_USER}'." >&2
  echo "         Refresh this install first, then retry:" >&2
  echo "         install.sh --user ${SERVICE_USER} --port ${PORT} …" >&2
  exit 3
fi
AGENTOS_DIR=${INSTALL_DIR} AGENTOS_SERVICE=${SERVICE_NAME} \\
AGENTOS_USER=${SERVICE_USER} AGENTOS_PORT=${PORT} \\
  exec "\$CLI" "\$@"
EOF
    $SUDO chmod 755 "/usr/local/bin/${SERVICE_NAME}"
  fi
  ok "agentos CLI → /usr/local/bin/${SERVICE_NAME}"

  # Explicit --upgrade: hand the version change to the CLI rather than swapping
  # the symlink here, so the pre-upgrade snapshot, the .last-upgrade pointer and
  # the health-gated auto-rollback all apply exactly as they do for a normal
  # `agentos upgrade`.
  if [ -n "$deferred_upgrade" ]; then
    step "Upgrade ${tag} → ${deferred_upgrade}"
    "/usr/local/bin/${SERVICE_NAME}" upgrade --to "$deferred_upgrade" \
      || die "upgrade to ${deferred_upgrade} failed; the node is still on ${tag}"
  fi

  install_selfmgmt_sudoers
  install_deps_apt_wrapper
  install_autoupdate_timer "$INSTALL_DIR/current/profiles"
}

# Drop the instance's sudoers file (systemd path). Idempotent: a re-run/upgrade
# re-renders and overwrites it, so it always tracks the current user/unit AND the
# current scope — re-running with --scoped-sudo narrows an existing full grant,
# re-running without it widens a scoped one back. Validated with `visudo -cf`
# BEFORE it is moved into place — a malformed file in /etc/sudoers.d can lock
# sudo out of the whole host, so a render that fails validation is discarded,
# never installed.
#
# A drop-in that could not be installed does NOT fail the install (the node
# itself runs fine), but it is never a quiet warning either: it records why in
# HOST_AUTHORITY_MISSING, and the closing banner (host_authority_banner) then
# drops the "AgentOS Node is running." headline, says in capitals that the node
# has no root, and the script exits EXIT_NO_HOST_AUTHORITY instead of 0. Before
# that, a box with no visudo produced exit 0 + the success headline + an active
# unit + a green /healthz, and an agent following the install runbook reported
# to its owner a root grant the node did not have (12418agfwft).
#
# Missing visudo is first repaired, not reported: on an apt host the sudo
# package is installed here (install_systemd already asks for it; this covers a
# package step that did not deliver it).
#
# visudo is resolved by resolve_visudo, never by the operator's PATH alone: the
# script runs as the operator ("as yourself, not under sudo"), and on Debian a
# non-root PATH has no /usr/sbin, where visudo lives. A bare `command -v visudo`
# there missed an installed sudo package, the apt repair changed nothing, and
# the install exited 3 with "visudo not found" although the drop-in could have
# been installed (12418agfzk9).
HOST_AUTHORITY_MISSING=""
EXIT_NO_HOST_AUTHORITY=3
VISUDO=""
# resolve_visudo → sets VISUDO to an absolute path to visudo, or returns 1.
# Order: the caller's PATH; then the PATH the privileged side sees (sudo's
# secure_path includes the sbin dirs); then the standard sbin dirs directly.
# The fixed dirs sit under HOST_PREFIX ("" on a real install) so the test hook
# can stand in a visudo that is on disk but not on PATH.
resolve_visudo() {
  local found d
  VISUDO=""
  found="$(command -v visudo 2>/dev/null || true)"
  if [ -z "$found" ] && [ -n "${SUDO:-}" ]; then
    found="$($SUDO -n sh -c 'command -v visudo' 2>/dev/null || true)"
  fi
  case "$found" in /*) ;; *) found="" ;; esac
  if [ -z "$found" ]; then
    for d in /usr/sbin /sbin /usr/local/sbin; do
      if [ -x "${HOST_PREFIX}${d}/visudo" ]; then found="${HOST_PREFIX}${d}/visudo"; break; fi
    done
  fi
  [ -n "$found" ] || return 1
  VISUDO="$found"
}
# The scoped grant's journal wrapper (12418agk010): root:root 0755 under the
# unit's root-owned libexec directory, written before the drop-in that names it.
# A wrapper that did not land leaves the scoped node without its journal, which
# is a missing host authority like any other (banner + exit 3).
install_scoped_journal_wrapper() {
  local libexec="${HOST_PREFIX}/usr/local/libexec/${SERVICE_NAME}"
  local target; target="${HOST_PREFIX}$(scoped_journal_wrapper_path "$SERVICE_NAME")"
  local tmp; tmp="$(mktemp)"
  render_scoped_journal_wrapper "$SERVICE_NAME" > "$tmp"
  if ! plain_dir_ok "$libexec" "journal wrapper directory" \
     || ! { $SUDO mkdir -p "$libexec" && $SUDO chmod 0755 "$libexec"; } \
     || ! $SUDO install -m 0755 -o root -g root "$tmp" "${target}.tmp" 2>/dev/null \
     || ! $SUDO mv -f "${target}.tmp" "$target"; then
    $SUDO rm -f "${target}.tmp" 2>/dev/null || true
    warn "could not write ${target} — the scoped node cannot read its own journal."
    HOST_AUTHORITY_MISSING="could not write the journal wrapper ${target}"
  fi
  rm -f "$tmp"
}
install_selfmgmt_sudoers() {
  step "Host authority (sudoers)"
  if ! resolve_visudo && command -v apt-get >/dev/null 2>&1; then
    info "visudo not found — installing the sudo package"
    $SUDO apt-get -o DPkg::Lock::Timeout=300 install -y -qq sudo >/dev/null 2>&1 || true
    hash -r 2>/dev/null || true
  fi
  if ! resolve_visudo; then
    warn "visudo not found — the instance's sudoers drop-in was NOT installed."
    info "install the sudo package, then re-run to grant it."
    HOST_AUTHORITY_MISSING="visudo not found (the sudo package is not installed)"
    return 0
  fi
  local dropin="${HOST_PREFIX}/etc/sudoers.d/${SERVICE_USER}-selfmgmt"
  if [ "$SUDO_SCOPE" = "selfmgmt" ]; then install_scoped_journal_wrapper; fi
  local tmp; tmp="$(mktemp)"
  render_selfmgmt_sudoers "$SERVICE_USER" "$SERVICE_NAME" "$SUDO_SCOPE" > "$tmp"
  # visudo -cf checks THIS file's syntax in isolation; -f names the file.
  if ! $SUDO "$VISUDO" -cf "$tmp" >/dev/null 2>&1; then
    warn "generated sudoers failed visudo -cf — the sudoers drop-in was NOT installed (the node cannot sudo)."
    HOST_AUTHORITY_MISSING="the generated drop-in failed visudo -cf"
  # 0440 root:root is the required mode for a sudoers.d drop-in; `install`
  # sets owner+mode atomically as it copies.
  elif ! $SUDO install -m 0440 -o root -g root "$tmp" "$dropin" 2>/dev/null; then
    warn "could not write ${dropin} — the sudoers drop-in was NOT installed (the node cannot sudo)."
    HOST_AUTHORITY_MISSING="could not write ${dropin}"
  elif [ "$SUDO_SCOPE" = "selfmgmt" ]; then
    ok "self-management → ${dropin} (restart/status/journal on ${SERVICE_NAME} only)"
  else
    ok "host authority → ${dropin} (${SERVICE_USER} has passwordless root; --scoped-sudo narrows it)"
  fi
  rm -f "$tmp"
}

# The closing headline of a systemd install, and the exit code that goes with
# it. "AgentOS Node is running." is the literal an installing agent is told to
# look for, so it is printed ONLY when the host authority the install promised
# is actually in place; otherwise the headline itself says what is missing.
host_authority_headline() {
  if [ -z "$HOST_AUTHORITY_MISSING" ]; then
    echo -e "${GREEN}${BOLD}AgentOS Node is running.${NC}"
  else
    echo -e "${YELLOW}${BOLD}AgentOS Node is up, but WITHOUT HOST AUTHORITY: the sudoers drop-in was NOT installed.${NC}"
  fi
}
host_authority_banner() {
  [ -n "$HOST_AUTHORITY_MISSING" ] || return 0
  local what="passwordless root on this host"
  [ "$SUDO_SCOPE" = "selfmgmt" ] && what="restart/status/journal on its own unit (--scoped-sudo)"
  echo
  echo -e "  ${YELLOW}${BOLD}!! NO HOST AUTHORITY${NC}  ${SERVICE_USER} does NOT have ${what}."
  echo "               Why: ${HOST_AUTHORITY_MISSING}."
  echo "               The bot works, but anything that needs sudo will fail. Do not report"
  echo "               this node as having root. Fix: apt-get install sudo, then re-run this"
  echo "               install with the same flags. Exit code: ${EXIT_NO_HOST_AUTHORITY}."
}
host_authority_exit_code() {
  if [ -z "$HOST_AUTHORITY_MISSING" ]; then echo 0; else echo "$EXIT_NO_HOST_AUTHORITY"; fi
}

# "What would this command line report about host authority?" — runs the real
# install_selfmgmt_sudoers against a temp stand-in for the host's /
# ($AGENTOS_PRINT_HOST_AUTHORITY, the drop-in lands under its etc/sudoers.d)
# with whatever visudo/apt-get the caller's PATH offers, then prints the
# closing headline, the banner and the exit code the install would end with.
# Same early-exit contract as the other print hooks. Driven by
# scripts/tests/install-sudoers.test.sh.
if [ -n "${AGENTOS_PRINT_HOST_AUTHORITY:-}" ]; then
  SUDO="${SUDO:-}"                       # not yet resolved this early
  HOST_PREFIX="$AGENTOS_PRINT_HOST_AUTHORITY"
  install_selfmgmt_sudoers
  host_authority_headline
  host_authority_banner
  echo "exit=$(host_authority_exit_code)"
  exit 0
fi

# Install + arm the unattended update timer. Mode-agnostic: the poller and its
# systemd units ride the same profiles/ layer as the agentos CLI, so both the
# docker and bare-metal paths get the identical manifest-driven updater. Renders
# the oneshot's install-root placeholder exactly like agentos.service does, then
# enables the timer. On a host with no systemd it degrades to a printed hint, not
# a failure — the node still works, it just checks by hand.
install_autoupdate_timer() { # install_autoupdate_timer <profiles-dir>
  local pdir="$1"
  if ! command -v systemctl >/dev/null 2>&1; then
    warn "no systemd on this host — unattended auto-update not armed."
    info "check for updates by hand any time with: agentos autoupdate --check"
    return 0
  fi
  [ -f "$pdir/agentos-autoupdate.service" ] || { warn "auto-update units missing from $pdir — skipping timer."; return 0; }
  # Per instance, like the service itself: its own poller unit, its own timer,
  # its own .path watcher. ExecStart is retargeted at THIS instance's CLI entry
  # point, which is what carries the root/unit/port coordinates.
  local au="${SERVICE_NAME}-autoupdate"
  local units="${HOST_PREFIX}/etc/systemd/system"
  # BEFORE the oneshot is rendered, not after: the migration is what settles the
  # policy for this run, and the unit now CARRIES that policy. Rendering first
  # would arm the poller with `all` while .env said `minor`, until some later
  # upgrade happened to re-render it — the two-source ambiguity this migration
  # exists to remove, one layer down.
  migrate_policy_dropin "${units}/${au}.service.d" "$INSTALL_DIR/.env"
  # The oneshot runs as root and deliberately has no EnvironmentFile= (see the
  # long comment in the template): the core owns .env, so the two values both
  # halves must agree on are copied into the unit BY ROOT instead. They are
  # written from this script's own variables — the same expressions
  # write_env_systemd / write_signal_env_docker put into .env and
  # create_signal_dirs creates on disk — so the unit, the file and the
  # directories cannot drift apart. The policy is the one value that can have
  # come from .env (inherit_policy_from_dotenv); it is enum-checked there and
  # again here, since an explicit AGENTOS_AUTOUPDATE_POLICY=<nonsense> on this
  # run reaches this point too.
  local policy="${AGENTOS_AUTOUPDATE_POLICY:-all}"
  if ! valid_policy "$policy"; then
    # 'off' rather than 'all': the poller's own unknown-policy branch already
    # treats a value it cannot read as 'off', and a typo must not be the thing
    # that widens what a node installs unattended.
    warn "auto-update policy '${policy}' is not one of off|security|patch|minor|all — arming the poller with 'off'"
    policy=off
  fi
  { $SUDO sed -e "s|/opt/agentos|${INSTALL_DIR}|g" \
              -e "s|^ExecStart=/usr/local/bin/agentos |ExecStart=/usr/local/bin/${SERVICE_NAME} |" \
              "$pdir/agentos-autoupdate.service"
    printf 'Environment=AGENTOS_AUTOUPDATE_POLICY=%s\n' "$policy"
    printf 'Environment=AGENTOS_SIGNAL_INBOX=%s\n'  "${INSTALL_DIR}/signals"
    printf 'Environment=AGENTOS_SIGNAL_OUTBOX=%s\n' "${HOST_PREFIX}/var/lib/${SERVICE_NAME}/outbox"
    # The activity-gate thresholds the poller must share with the in-core
    # detector (scripts/agentos-autoupdate.sh). Both halves default identically,
    # so these are carried only when the operator set them for this run; a
    # non-integer value is dropped so the poller keeps the shared default rather
    # than being armed with a word.
    for _gk in AGENTOS_UPDATE_MAX_DEFERRAL AGENTOS_UPDATE_RESTART_INTERVAL AGENTOS_UPDATE_RUN_GRACE; do
      _gv="$(printf '%s' "${!_gk-}")"
      case "$_gv" in
        ''|*[!0-9]*) : ;;
        *) printf 'Environment=%s=%s\n' "$_gk" "$_gv" ;;
      esac
    done
  } | $SUDO tee "${units}/${au}.service" >/dev/null
  # The timer names the unit it fires, so it is rendered too, never copied.
  $SUDO sed -e "s|^Unit=agentos-autoupdate.service$|Unit=${au}.service|" \
            "$pdir/agentos-autoupdate.timer" \
    | $SUDO tee "${units}/${au}.timer" >/dev/null
  # The .path unit — what turns the in-core detector's poke into a root run in
  # seconds instead of at the next backstop tick. It watches this instance's
  # inbox and fires this instance's oneshot: the SAME unit the timer fires, so
  # systemd's per-unit start serialization is what stops a poke and a periodic
  # tick from running two upgrades at once.
  #
  # Optional on purpose: a node upgrading from a release that predates this file
  # has no template, and a bare sed on a missing file would kill the installer
  # under `set -euo pipefail` — after a successful healthz, the worst possible
  # moment. Such a node keeps updating on the timer until Task 11's unit
  # reconciliation gives it the watcher.
  local have_path=0
  if [ -f "$pdir/agentos-autoupdate.path" ]; then
    have_path=1
    $SUDO sed -e "s|/opt/agentos|${INSTALL_DIR}|g" \
              -e "s|^Unit=agentos-autoupdate.service$|Unit=${au}.service|" \
              "$pdir/agentos-autoupdate.path" \
      | $SUDO tee "${units}/${au}.path" >/dev/null
  fi
  $SUDO systemctl daemon-reload
  if $SUDO systemctl enable --now "${au}.timer" >/dev/null 2>&1; then
    # $policy, not the raw variable: this is the value the unit was actually
    # armed with, which is the whole question an operator asks here.
    ok "auto-update backstop timer armed (policy=${policy})"
  else
    warn "could not enable ${au}.timer — arm it with: systemctl enable --now ${au}.timer"
  fi
  if [ "$have_path" = 1 ]; then
    if $SUDO systemctl enable --now "${au}.path" >/dev/null 2>&1; then
      ok "update pokes armed (${au}.path → ${au}.service)"
    else
      warn "could not arm ${au}.path — updates will still arrive on the timer"
    fi
  fi

  # ── the owner's forced-upgrade pair (ClickUp 12418agfcp1) ─────────────────
  #
  # `/upgrade <version>` in chat writes ${INSTALL_DIR}/signals/upgrade-target;
  # this .path unit turns that into a ROOT run of `agentos manual-upgrade`,
  # which walks the release chain one health-gated hop per major boundary.
  #
  # It is a second unit rather than another trigger on the poller above because
  # the run has to OUTLIVE the node it restarts (the core cannot upgrade itself
  # — the first hop kills its own cgroup) and needs a chain's time budget; the
  # unit file itself carries the full reasoning. It carries no Environment=
  # block: unlike the poller it has no policy and no signal paths to be handed,
  # because the CLI resolves both from .env as validated data.
  #
  # Optional exactly like the .path unit above: a re-run of the installer
  # against a profiles/ tree that predates these templates must not die under
  # `set -euo pipefail` on a missing file.
  local mu="${SERVICE_NAME}-manual-upgrade"
  if [ -f "$pdir/agentos-manual-upgrade.service" ] && [ -f "$pdir/agentos-manual-upgrade.path" ]; then
    $SUDO sed -e "s|/opt/agentos|${INSTALL_DIR}|g" \
              -e "s|^ExecStart=/usr/local/bin/agentos |ExecStart=/usr/local/bin/${SERVICE_NAME} |" \
              "$pdir/agentos-manual-upgrade.service" \
      | $SUDO tee "${units}/${mu}.service" >/dev/null
    $SUDO sed -e "s|/opt/agentos|${INSTALL_DIR}|g" \
              -e "s|^Unit=agentos-manual-upgrade.service$|Unit=${mu}.service|" \
              "$pdir/agentos-manual-upgrade.path" \
      | $SUDO tee "${units}/${mu}.path" >/dev/null
    $SUDO systemctl daemon-reload
    if $SUDO systemctl enable --now "${mu}.path" >/dev/null 2>&1; then
      ok "forced upgrades armed (${mu}.path → ${mu}.service)"
    else
      warn "could not arm ${mu}.path — /upgrade in chat will have nothing listening; upgrade by hand with: ${SERVICE_NAME} upgrade --to <tag>"
    fi
  fi
}

# The node's auto-apply appetite used to live in a systemd drop-in that only the
# root poller could see. The in-core detector reads it too now, so it moved into
# .env — and the drop-in is ABOLISHED, not kept as an override: EnvironmentFile=
# overrides Environment= in systemd, so leaving the drop-in in place would
# silently stop it working, the exact opposite of what an operator who narrowed
# their policy expects. One source, and the old value is carried across before
# the file is deleted.
#
# An explicit policy on THIS run still wins: that is the operator speaking now,
# and honouring a value they set months ago over the flag they just passed would
# be its own silent surprise. Either way the drop-in goes.
migrate_policy_dropin() { # migrate_policy_dropin <dropin-dir> <env-file>
  local dir="$1" env_file="$2" conf="$1/policy.conf" migrated
  [ -f "$conf" ] || return 0
  # Read the value the way SYSTEMD would, not the way install.sh happened to
  # write it. docs/self-host.md tells operators to set the policy "in the
  # drop-in", so this file is hand-edited in the field, and systemd accepts
  # several spellings of one assignment: Environment="K=v", Environment=K="v",
  # a leading indent, spaces around the first =, several assignments on a line,
  # and a CRLF file. The strict `^Environment=K=` pattern matched only the bare
  # form: anything else came back empty, nothing reached .env, and the `rm -f`
  # below then deleted the operator's only record of their choice — the node
  # silently back on `all`. A quoted VALUE was worse than dropped, it arrived in
  # .env with its quotes still on.
  #
  # So: take everything after `Environment=`, drop the quotes whichever spelling
  # used them, split on whitespace (which puts each assignment — and a trailing
  # CR — on its own line), and only then match the key. tail -1 keeps systemd's
  # last-wins rule.
  migrated="$($SUDO sed -n 's/^[[:space:]]*Environment[[:space:]]*=[[:space:]]*//p' "$conf" 2>/dev/null \
    | sed "s/[\"']//g" \
    | tr ' \t\r' '\n\n\n' \
    | sed -n 's/^AGENTOS_AUTOUPDATE_POLICY=//p' | tail -1 || true)"
  # A drop-in is root-owned, so this is the operator's own typo rather than the
  # core's doing — but it ends up in .env and in the poller's unit all the same,
  # so it gets the same enum check. Treated as no value at all: the run keeps the
  # policy it already had instead of adopting a word nothing downstream accepts.
  if [ -n "$migrated" ] && ! valid_policy "$migrated"; then
    warn "the policy drop-in says '${migrated}', which is not one of off|security|patch|minor|all — leaving this node's policy as it is"
    migrated=""
  fi
  # The drop-in loses only to an EXPLICIT policy on this run, never to one that
  # was merely inherited from .env a moment ago — see the ladder above
  # inherit_policy_from_dotenv. Getting this backwards is silent in the worst
  # way: the `rm -f` below then destroys a choice nothing recorded.
  if [ -n "$migrated" ] && \
     { [ -z "${AGENTOS_AUTOUPDATE_POLICY:-}" ] || [ "${POLICY_INHERITED:-0}" = 1 ]; }; then
    # Into the VARIABLE as well as the file: the docker channel writes its .env
    # after this runs (install.sh §5), so a file-only migration would be
    # overwritten by the default a few steps later.
    AGENTOS_AUTOUPDATE_POLICY="$migrated"
    # The value no longer comes from .env, so the flag must stop claiming it does.
    POLICY_INHERITED=0
    env_upsert "$env_file" AGENTOS_AUTOUPDATE_POLICY "$migrated"
    info "auto-update policy '${migrated}' moved from the systemd drop-in into ${env_file}"
  fi
  $SUDO rm -f "$conf"
  # Only when it is now empty — an operator may have their own drop-ins here.
  $SUDO rmdir "$dir" 2>/dev/null || true
}

# "What would this command line arm the update channel with?" — the units it
# renders, the policy it migrates, the signal directories it creates and the
# .env keys every consumer reads them from. It RUNS the real functions, in the
# real order install_systemd runs them, against a temp install root (--dir) and
# a temp stand-in for the host's / ($AGENTOS_PRINT_AUTOUPDATE) — the same
# early-exit contract as AGENTOS_PRINT_CONTOUR above, extended to functions
# whose whole job is writing files. Driven by scripts/tests/agentos-signals.test.sh.
if [ -n "${AGENTOS_PRINT_AUTOUPDATE:-}" ]; then
  SUDO="${SUDO:-}"                       # not yet resolved this early
  HOST_PREFIX="$AGENTOS_PRINT_AUTOUPDATE"
  tag="${AGENTOS_TEST_TAG:-v0.0.0-dryrun}"   # write_env_systemd reads it by dynamic scoping
  $SUDO mkdir -p "$INSTALL_DIR" "${HOST_PREFIX}/etc/systemd/system"
  create_signal_dirs
  inherit_policy_from_dotenv
  write_env_systemd
  # An old release's profiles/ has no .path template — AGENTOS_TEST_PROFILES_DIR
  # is how that node is reproduced here.
  install_autoupdate_timer "${AGENTOS_TEST_PROFILES_DIR:-$(dirname "$0")/scripts/release}"
  # Keys only, never a value: .env holds the bot token. The policy is the one
  # value printed, because "which policy did this run end up with?" is the
  # question the migration exists to answer.
  echo "policy=${AGENTOS_AUTOUPDATE_POLICY:-}"
  exit 0
fi

echo -e "\n${BOLD}AgentOS Node — install${NC}"

# ─── 0. privileges ──────────────────────────────────────────────────────────

SUDO=""
if [ "$(id -u)" != "0" ]; then
  command -v sudo >/dev/null 2>&1 || die "run as root, or install sudo."
  SUDO="sudo"
  $SUDO -v || die "sudo failed — run as root instead."
fi

# ─── 0a. --mtproto: manage the session worker of an EXISTING node, then stop ─
case "$MTPROTO_ACTION" in
  "")      : ;;
  install) install_mtproto_worker; exit 0 ;;
  remove)  remove_mtproto_worker; exit 0 ;;
  *)       die "--mtproto: expected install or remove, got '${MTPROTO_ACTION}'" ;;
esac

# ─── 0b. --no-docker: split off before anything Docker-specific ────────────
#
# Everything below this block (image resolution, pull, compose profile
# extraction, compose up, the docker-inspect health wait) is the Docker path
# and is left untouched — this branch takes its own, much shorter road to the
# same three answers (bot token, admin id, HTTPS mode) and then hands off to
# install_systemd (defined above), which does the rest: packages, release
# tarball, vendored Node, the systemd unit, and its own health wait.
if [ "$INSTALL_MODE" = "systemd" ]; then
  step "Bare-metal preflight"
  [ "$(uname -m)" = "x86_64" ] \
    || die "the bare-metal node needs x86_64 (glibc floor: Debian 12 / Ubuntu 24.04) — this host reports $(uname -m). Re-run with --docker to use the container profile instead."
  command -v apt-get >/dev/null 2>&1 \
    || die "the bare-metal node needs an apt-based distro (Debian 12 / Ubuntu 24.04) — apt-get was not found. Re-run with --docker to use the container profile instead."
  ok "x86_64, apt-get present"

  step "Configuration"
  # Re-run inherits the bot token from the existing 0600 .env, exactly like docker
  # mode does (§3). Without this a hands-off re-run — the contour BACKFILL path,
  # `install.sh --user X --secrets f --repo r -y` — would die for want of --token
  # even though the token is right there in .env. $SUDO exists from §0, so the
  # 0600 root/service-owned file is readable here.
  # --create-bot is an explicit "give this node a NEW bot": it outranks the
  # token already in .env instead of being silently shadowed by it.
  # --no-telegram and its AGENTOS_NO_TELEGRAM=1 marker: resolve_bot_token.
  resolve_bot_token "$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null || true)"

  # Second attempt, now that $SUDO exists: on a re-run the install dir's .env is
  # 0600 root/agentos, so under `sudo install.sh` the pre-hook attempt above read
  # nothing. Whichever attempt won, the operator hears about it exactly once.
  inherit_admin_from_dotenv
  if [ "$ADMIN_INHERITED" = "1" ]; then
    info "reusing the admin(s) from the existing .env — pass --admin to replace them"
  fi
  default_admin_from_claimer
  if [ -z "${ADMIN_IDS}${ADMIN_USERNAMES}" ] && [ "$ASSUME_YES" != "1" ] && [ -t 0 ]; then
    ask_admin
  fi

  # --tunnel-token needs a named-tunnel setup this path does not wire up on bare
  # metal (YAGNI). Fail fast rather than silently downgrading to --no-https.
  # --quick is wired since 12418agh2ky (install_quick_tunnel_systemd).
  case "$HTTPS_MODE" in
    cloudflared)
      die "--tunnel-token: not yet supported in --no-docker mode, use --domain, --quick or --no-https" ;;
  esac
  # No HTTPS flag on a fresh default install → automatic (sslip.io or a quick
  # tunnel). Resolved inside install_systemd, once curl/ip are installed.
  # Read the .env first and grep a here-string: `read | grep -q` under pipefail
  # can lose the verdict to a broken pipe (scripts/tests/shell-pipe-race.test.sh).
  AUTO_HTTPS_HAD_TOKEN=0
  if env_marks_existing_install "$(read_maybe_sudo "$INSTALL_DIR/.env" 2>/dev/null || true)"; then
    AUTO_HTTPS_HAD_TOKEN=1
  fi
  if auto_https_applies "$AUTO_HTTPS_HAD_TOKEN"; then
    HTTPS_MODE="auto"
  fi
  if [ -z "$HTTPS_MODE" ] && [ "$NO_TELEGRAM" = "1" ]; then
    HTTPS_MODE="none"
    info "no Telegram bot → no Mini App to publish (--no-https); --domain or --quick publishes it anyway"
  fi
  if [ -z "$HTTPS_MODE" ]; then
    if [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then
      HTTPS_MODE="none"
      info "no HTTPS flag given in non-interactive mode → bot only (--no-https)"
    else
      echo
      info "The bot works with no HTTPS at all. --no-docker wires up HTTPS via a real"
      info "domain (Caddy) or not at all — Cloudflare tunnels need --domain or --no-https for now."
      echo -e "    ${BOLD}1${NC}) I have a domain pointing here     ${DIM}(Caddy, real certs)${NC}"
      echo -e "    ${BOLD}2${NC}) Skip — bot only                   ${DIM}(add a domain later, re-run this script)${NC}"
      choice="$(read -r -p "$(echo -e "  ${BOLD}Choice${NC} ${DIM}(1-2)${NC}: ")" c </dev/tty; echo "${c:-2}")"
      case "$choice" in
        1) HTTPS_MODE="caddy"; DOMAIN="$(ask 'Domain (e.g. agent.example.com)' '')" ;;
        *) HTTPS_MODE="none" ;;
      esac
    fi
  fi
  [ "$HTTPS_MODE" = "caddy" ] && [ -z "$DOMAIN" ] && die "--domain needs a hostname."
  settle_name_alias "$AUTO_HTTPS_HAD_TOKEN"

  install_systemd

  cat <<EOF

$(host_authority_headline)

$(bot_summary_lines)
$(if [ "$NO_TELEGRAM" != "1" ] && [ -z "${ADMIN_IDS:-}${ADMIN_USERNAMES:-}" ]; then
    echo "               No admin was configured, so this node is UNCLAIMED: the FIRST person"
    echo "               who sends it a private message becomes its admin — once, no time limit."
    echo "               Message it NOW, before anybody else does."
  fi)
  $(echo -e "${BOLD}Mini App${NC}")   $(case "$HTTPS_MODE" in
      none)  echo "not published (bot-only install). Add it: re-run with --domain <host>." ;;
      quick) echo "${MINIAPP_URL:-<pending>} — TRIAL, VIEW ONLY: the address changes when the tunnel restarts and live updates (SSE) do not stream. Stable: --domain <host>." ;;
      *)     echo "https://${DOMAIN}/app — open it from the bot's menu button or /app." ;;
    esac)
  $(echo -e "${BOLD}Install${NC}")    $INSTALL_DIR ($SERVICE_USER, 127.0.0.1:$PORT)

  logs      journalctl -u $SERVICE_NAME -f
  status    systemctl status $SERVICE_NAME
  cli       $SERVICE_NAME status | logs [n] | version | upgrade [--to <tag>] | rollback | backup
EOF
  host_authority_banner
  echo
  exit "$(host_authority_exit_code)"
fi

# ─── 1. docker ──────────────────────────────────────────────────────────────

step "Docker"
if command -v docker >/dev/null 2>&1 && docker compose version >/dev/null 2>&1; then
  ok "already installed ($(docker --version | cut -d, -f1))"
else
  info "not found — installing from get.docker.com"
  command -v curl >/dev/null 2>&1 || $SUDO sh -c 'apt-get update -qq && apt-get install -y -qq curl' >/dev/null 2>&1 || true
  wait_for_first_boot
  apt_wait_for_lock
  # Three attempts, and the log is PRINTED on the last failure: swallowing it
  # into /dev/null is how "docker install failed" used to reach the user with
  # the actual line ("Could not get lock /var/lib/dpkg/lock-frontend") hidden.
  docker_log="$(mktemp)"
  docker_ok=0
  for attempt in 1 2 3; do
    if curl -fsSL https://get.docker.com | $SUDO sh >"$docker_log" 2>&1; then
      docker_ok=1
      break
    fi
    [ "$attempt" -lt 3 ] || break
    info "attempt ${attempt} failed (the machine is likely still busy) — retrying in 20s"
    sleep 20
  done
  if [ "$docker_ok" != "1" ]; then
    warn "get.docker.com failed three times; its last output:"
    tail -20 "$docker_log" >&2 || true
    rm -f "$docker_log"
    die "docker install failed — install Docker Engine + the compose plugin manually and re-run, or drop --docker to install the default bare-metal node (systemd, no daemon)."
  fi
  rm -f "$docker_log"
  docker compose version >/dev/null 2>&1 \
    || die "docker installed but 'docker compose' is missing — install the compose plugin, then re-run."
  $SUDO systemctl enable --now docker >/dev/null 2>&1 || true
  ok "installed"
fi
docker info >/dev/null 2>&1 || die "docker daemon is not reachable (try: $SUDO systemctl start docker)."

# ─── 2. release ─────────────────────────────────────────────────────────────
#
# No clone. No compiler. The unit of distribution is an OCI image addressed by
# sha256 digest; the compose file below is a thin RUN PROFILE that the image
# itself carries, extracted after the pull. A git ref does not identify a
# release — a digest does.
#
# resolve_image mirrors scripts/release/resolve-image.sh on purpose: this script
# is delivered standalone through `curl | bash`, so it cannot source a file from
# a repo the caller has not got. Keep the two in step when either changes.

resolve_image() { # resolve_image <channel> — echo repo@sha256:...
  local channel="$1"
  local registry="${IMAGE_REPO%%/*}" name="${IMAGE_REPO#*/}" token headers digest
  token="$(curl -fsSL --max-time 15 \
    "https://${registry}/token?service=${registry}&scope=repository:${name}:pull" 2>/dev/null \
    | sed -n 's/.*"token":"\([^"]*\)".*/\1/p' || true)"
  # Every media type the image could be published as must be in Accept, or the
  # registry answers with a converted manifest whose digest is not the one
  # clients pull by.
  headers="$(curl -fsSI --max-time 20 \
    ${token:+-H "Authorization: Bearer ${token}"} \
    -H 'Accept: application/vnd.oci.image.index.v1+json' \
    -H 'Accept: application/vnd.docker.distribution.manifest.list.v2+json' \
    -H 'Accept: application/vnd.oci.image.manifest.v1+json' \
    -H 'Accept: application/vnd.docker.distribution.manifest.v2+json' \
    "https://${registry}/v2/${name}/manifests/${channel}" 2>/dev/null || true)"
  digest="$(printf '%s' "$headers" | tr -d '\r' \
    | sed -n 's/^[Dd]ocker-[Cc]ontent-[Dd]igest: *//p' | tail -1)"
  grep -Eq '^sha256:[0-9a-f]{64}$' <<<"$digest" || return 1
  printf '%s@%s\n' "$IMAGE_REPO" "$digest"
}

step "Release"
if [ -n "$IMAGE_REF" ]; then
  info "using the image reference you pinned"
else
  IMAGE_REF="$(resolve_image "$CHANNEL")" \
    || die "could not resolve ${IMAGE_REPO}:${CHANNEL} to a digest — the registry did not answer with one.
    If the package is private, anonymous pull is refused. Check:
      curl -sI https://${IMAGE_REPO%%/*}/v2/${IMAGE_REPO#*/}/manifests/${CHANNEL}"
fi

# Same rule as the bare-metal path (#106): a re-run over an existing install
# keeps the image it is already pinned to. Following :stable here would pull a
# newer image and run its migrations on the existing volume WITHOUT the
# pre-upgrade backup `agentos upgrade` takes. An explicit --image is the
# operator naming a version, so it wins; --upgrade opts into following the
# channel.
if [ "$IMAGE_PINNED_BY_USER" != "1" ] && [ "${ALLOW_UPGRADE:-0}" != "1" ] && \
   [ -f "$INSTALL_DIR/.env" ] && grep -qs '^AGENTOS_IMAGE=' "$INSTALL_DIR/.env"; then
  pinned="$(grep '^AGENTOS_IMAGE=' "$INSTALL_DIR/.env" | cut -d= -f2-)"
  if [ -n "$pinned" ] && [ "$pinned" != "$IMAGE_REF" ]; then
    warn "installed image is already pinned; channel has a newer one — keeping the pin"
    info "this re-run refreshes config only. To move versions:"
    info "  agentos upgrade          — backs up first, health-gated"
    info "  or re-run with --upgrade"
    IMAGE_REF="$pinned"
  fi
fi
ok "$IMAGE_REF"

$SUDO mkdir -p "$INSTALL_DIR"
# Everything below writes here (.env, compose state), so own it as the invoking
# user: an install that only root can operate is an install that gets sudo'd
# blindly forever after.
[ -n "$SUDO" ] && $SUDO chown -R "$(id -u):$(id -g)" "$INSTALL_DIR"
cd "$INSTALL_DIR"

step "Pulling the core image"
info "prebuilt — nothing is compiled on this machine"
docker pull "$IMAGE_REF" >/dev/null 2>&1 || {
  warn "quiet pull failed — re-running with full output so you can see why"
  docker pull "$IMAGE_REF"
  die "pull failed."
}
ok "image pulled"

# The compose file + Caddyfile ship inside the image (docker/Dockerfile.node),
# so a stranger needs no access to the source tree to run it. A repo checkout
# that already has them keeps its own — that is the dev/self-hosted-from-source
# path, and overwriting there would clobber local edits.
step "Run profile"
if [ -f "$INSTALL_DIR/$COMPOSE_FILE" ] && [ -d "$INSTALL_DIR/.git" ]; then
  info "existing source checkout — keeping its compose file"
else
  profile_container="$(docker create "$IMAGE_REF")"
  docker cp "${profile_container}:/app/profiles/." "$INSTALL_DIR/" >/dev/null
  docker rm "$profile_container" >/dev/null
  ok "extracted from the image"
fi
[ -f "$INSTALL_DIR/$COMPOSE_FILE" ] || die "no $COMPOSE_FILE after extraction — the image is missing /app/profiles."

# profiles/agentos (Task 4's CLI) rides inside the same profiles/ layer the
# compose file above came from, so a fresh extraction already dropped it at
# $INSTALL_DIR/agentos — symlink it onto PATH so a docker-mode install gets
# the same `agentos upgrade|rollback|status|logs` operator surface --no-docker
# gets (the finish banner below points at it instead of a script a curl|bash
# install never had). `agentos upgrade` re-extracts this CLI (plus the
# auto-update poller and, when unedited, the compose file/Caddyfile) from every
# new image it installs — docker_refresh_profiles() in scripts/agentos — so a
# materially changed CLI lands on the next upgrade without re-running install.
if [ -f "$INSTALL_DIR/agentos" ]; then
  chmod +x "$INSTALL_DIR/agentos"
  $SUDO ln -sfn "$INSTALL_DIR/agentos" /usr/local/bin/agentos
  ok "agentos CLI → /usr/local/bin/agentos"
fi
[ -f "$INSTALL_DIR/agentos-autoupdate.sh" ] && chmod +x "$INSTALL_DIR/agentos-autoupdate.sh"
# The policy this node already has, BEFORE the unit that now carries it is
# rendered. §5 below does the same inherit for .env's sake, and on the bare-metal
# path write_env_systemd has already run by the time the timer is installed — but
# here the units go in two hundred lines EARLIER than .env is written, so without
# this the oneshot would be armed with `all` while §5 wrote the operator's
# narrowed policy into .env: the file and the unit disagreeing on a re-run, which
# is precisely the failure the drop-in migration was meant to end. Idempotent, so
# the second call in §5 is a no-op.
inherit_policy_from_dotenv
install_autoupdate_timer "$INSTALL_DIR"

# ─── 3. answers ─────────────────────────────────────────────────────────────

step "Configuration"
# --create-bot outranks the token in .env — same rule as the bare-metal path.
# --no-telegram and its AGENTOS_NO_TELEGRAM=1 marker: resolve_bot_token.
resolve_bot_token "$(if [ -f .env ]; then cat .env; fi)"

# Admin, on a re-run: inherited from $INSTALL_DIR/.env unless --admin (or its env
# default) named one — see inherit_admin_from_dotenv above, which both channels
# share. Second attempt for the same reason bare metal makes one: $SUDO only
# exists from §0 onward, and this .env is 0600.
inherit_admin_from_dotenv
if [ "$ADMIN_INHERITED" = "1" ]; then
  info "reusing the admin(s) from the existing .env — pass --admin to replace them"
fi
default_admin_from_claimer
if [ -z "${ADMIN_IDS}${ADMIN_USERNAMES}" ] && [ "$ASSUME_YES" != "1" ] && [ -t 0 ]; then
  ask_admin
fi

# HTTPS mode: no flag on a fresh default install → automatic (12418agh2ky);
# otherwise ask only if no flag decided it.
if auto_https_applies "$(if env_marks_existing_install "$(if [ -f .env ]; then cat .env; fi)"; then echo 1; else echo 0; fi)"; then
  HTTPS_MODE="auto"
fi
if [ -z "$HTTPS_MODE" ] && [ "$NO_TELEGRAM" = "1" ]; then
  HTTPS_MODE="none"
  info "no Telegram bot → no Mini App to publish (--no-https); --domain or --quick publishes it anyway"
fi
if [ -z "$HTTPS_MODE" ]; then
  if [ "$ASSUME_YES" = "1" ] || [ ! -t 0 ]; then
    HTTPS_MODE="none"
    info "no HTTPS flag given in non-interactive mode → bot only (--no-https)"
  else
    echo
    info "The bot works with no HTTPS at all. HTTPS is only needed for the Mini App,"
    info "because Telegram opens a Mini App only on a public https origin."
    echo -e "    ${BOLD}1${NC}) I have a domain pointing here     ${DIM}(real certs, recommended)${NC}"
    echo -e "    ${BOLD}2${NC}) Cloudflare named tunnel token     ${DIM}(no open ports needed)${NC}"
    echo -e "    ${BOLD}3${NC}) Throwaway quick tunnel            ${DIM}(demo only — new URL each restart, no live updates)${NC}"
    echo -e "    ${BOLD}4${NC}) Skip — bot only                   ${DIM}(add a domain later, re-run this script)${NC}"
    choice="$(read -r -p "$(echo -e "  ${BOLD}Choice${NC} ${DIM}(1-4)${NC}: ")" c </dev/tty; echo "${c:-4}")"
    case "$choice" in
      1) HTTPS_MODE="caddy";       DOMAIN="$(ask 'Domain (e.g. agent.example.com)' '')" ;;
      2) HTTPS_MODE="cloudflared"; TUNNEL_TOKEN="$(ask 'Cloudflare tunnel token' '' secret)" ;;
      3) HTTPS_MODE="quick" ;;
      *) HTTPS_MODE="none" ;;
    esac
  fi
fi

settle_name_alias 0

# ─── 4. domain preflight (grabla #7: fail here, not after boot) ─────────────

MINIAPP_URL=""
if [ "$HTTPS_MODE" = "auto" ]; then
  step "HTTPS — automatic (no domain given)"
  auto_https_pick
  auto_https_announce
fi
case "$HTTPS_MODE" in
  caddy)
    [ -n "$DOMAIN" ] || die "--domain needs a hostname."
    MINIAPP_URL="https://${DOMAIN}/app"
    step "Domain preflight — $DOMAIN"
    # Caddy will ask Let's Encrypt for a cert and LE will come back to :80. If DNS
    # or the port is wrong, that fails minutes later inside a container log nobody
    # reads. Check it now, while there is still a human here to fix it.
    resolved="$(getent hosts "$DOMAIN" 2>/dev/null || true)"
    resolved="${resolved%%$'\n'*}"; resolved="${resolved%%[[:space:]]*}"
    public_ip="$(curl -fsS --max-time 5 https://api.ipify.org 2>/dev/null || true)"
    if [ -z "$resolved" ]; then
      warn "$DOMAIN does not resolve yet. Add an A record → ${public_ip:-this host} and re-run."
      warn "Continuing: certificate issuance will retry until DNS propagates."
    elif [ -n "$public_ip" ] && [ "$resolved" != "$public_ip" ]; then
      warn "$DOMAIN resolves to $resolved but this host looks like $public_ip."
      warn "If that is a proxy (Cloudflare orange-cloud), set the record to DNS-only or use --tunnel-token."
    else
      ok "$DOMAIN → $resolved (this host)"
    fi
    for p in 80 443; do
      listeners="$(command -v ss >/dev/null 2>&1 && ss -ltn "( sport = :$p )" 2>/dev/null || true)"
      if grep -q ":$p" <<<"$listeners"; then
        die "port $p is already in use — free it (another web server?) or use --tunnel-token instead."
      fi
    done
    ok "ports 80/443 are free"
    ;;
  cloudflared)
    [ -n "$TUNNEL_TOKEN" ] || die "--tunnel-token needs a value."
    step "Cloudflare named tunnel"
    info "Route the tunnel's public hostname at http://node:8787 in the Cloudflare dashboard."
    MINIAPP_URL="$(ask 'Public hostname of the tunnel (e.g. https://agent.example.com)' "${AGENTOS_MINIAPP_URL:-}")"
    case "$MINIAPP_URL" in
      https://*) : ;;
      *) die "the tunnel hostname must be an https:// URL (Telegram accepts nothing else)." ;;
    esac
    # Accept both "https://host" and "https://host/app" and land on exactly one /app.
    MINIAPP_URL="${MINIAPP_URL%/}"
    MINIAPP_URL="${MINIAPP_URL%/app}/app"
    ;;
  quick)
    step "Quick tunnel"
    warn "trycloudflare gives a NEW random hostname on every restart, and the Mini App"
    warn "button is registered with Telegram at boot — after a restart it points at a dead"
    warn "URL until you re-run this script. Fine to evaluate; use --domain for a real install."
    ;;
  none)
    step "HTTPS — skipped"
    info "Bot only. It long-polls Telegram, so it works behind NAT right now."
    info "Add the Mini App later: re-run with --domain <host>."
    ;;
esac

# ─── 5. .env ────────────────────────────────────────────────────────────────

step "Writing .env"
set_env() { # set_env KEY VALUE — idempotent upsert, no duplicate keys on re-run
  local key="$1" val="${2:-}"
  [ -f .env ] || : > .env
  if grep -qE "^${key}=" .env; then
    # value can contain / and & — use a python-free, sed-delimiter-safe rewrite
    grep -vE "^${key}=" .env > .env.tmp && mv .env.tmp .env
  fi
  printf '%s=%s\n' "$key" "$val" >> .env
}
unset_env() { # unset_env KEY — drop a key so a re-run in a leaner mode can't inherit it
  local key="$1"
  [ -f .env ] || return 0
  if grep -qE "^${key}=" .env; then
    grep -vE "^${key}=" .env > .env.tmp && mv .env.tmp .env
  fi
}
adopt_legacy_agentos_key() { # suffix canonical — one-release in-place VPS migration
  local legacy="RECE$(printf %s IVER_)$1" canonical="$2" value
  [ -f .env ] || return 0
  value="$(sed -n "s/^${legacy}=//p" .env | tail -1)"
  if [ -n "$value" ] && ! grep -qE "^${canonical}=" .env; then
    set_env "$canonical" "$value"
    info "migrated deprecated config key to ${canonical}"
  fi
  unset_env "$legacy"
}
umask 077   # the bot token is in here
adopt_legacy_agentos_key REPO_DIR AGENTOS_REPO_DIR
adopt_legacy_agentos_key REPO_URL AGENTOS_CONTEXT_IMPORT_URL
adopt_legacy_agentos_key REPO_REF AGENTOS_CONTEXT_IMPORT_REF
adopt_legacy_agentos_key SYNC_BRANCH AGENTOS_CONTEXT_IMPORT_REF
adopt_legacy_agentos_key SYNC_PUSH AGENTOS_SYNC_PUSH
adopt_legacy_agentos_key SYNC_IDLE_MS AGENTOS_SYNC_IDLE_MS
adopt_legacy_agentos_key SYNC_MAX_MS AGENTOS_SYNC_MAX_MS
adopt_legacy_agentos_key SYNC_POLL_MS AGENTOS_SYNC_POLL_MS
adopt_legacy_agentos_key SYNC_SUBMODULES AGENTOS_SYNC_SUBMODULES
adopt_legacy_agentos_key SYNC_SUBMODULE_DEPTH AGENTOS_SYNC_SUBMODULE_DEPTH
adopt_legacy_agentos_key SYNC_SUBMODULE_TIMEOUT_MS AGENTOS_SYNC_SUBMODULE_TIMEOUT_MS
adopt_legacy_agentos_key DEPS_ENABLED AGENTOS_DEPS_ENABLED
adopt_legacy_agentos_key GITHUB_TOKEN AGENTOS_GITHUB_TOKEN
adopt_legacy_agentos_key AUTH_PTY AGENTOS_AUTH_PTY
adopt_legacy_agentos_key STATE_MARKER AGENTOS_STATE_MARKER
# Pin the exact digest the stack runs. compose reads AGENTOS_IMAGE from here, so
# a later `docker compose up` — or a reboot — brings back the SAME bits, not
# whatever the channel tag has moved on to since.
set_env AGENTOS_IMAGE "$IMAGE_REF"
# The token /internal/* demands (12418agg7un). Kept on a re-run, generated once.
if ! grep -qE '^INTERNAL_API_TOKEN=.' .env 2>/dev/null; then
  set_env INTERNAL_API_TOKEN "$(od -An -tx1 -N32 /dev/urandom | tr -d ' \n')"
fi
set_env TELEGRAM_BOT_TOKEN "$BOT_TOKEN"
# The no-Telegram marker (resolve_bot_token): written only in that mode, dropped
# the moment a token arrives — this .env is upserted, not rewritten.
if [ "$NO_TELEGRAM" = "1" ]; then
  set_env AGENTOS_NO_TELEGRAM 1
else
  unset_env AGENTOS_NO_TELEGRAM
fi
set_env TELEGRAM_ADMIN_USER_IDS "${ADMIN_IDS:-}"
# Written even when empty, exactly like the ids key above: an operator who moves
# from a username to an id (or the other way) needs the key they abandoned to end
# up empty, not to keep a stale value the core would still honour.
set_env TELEGRAM_ADMIN_USERNAMES "${ADMIN_USERNAMES:-}"
# The update channel's own keys, exactly as write_env_systemd writes them on
# bare metal — the container's core, the host's root poller and compose itself
# all read this file, so the signal paths are stated once here rather than
# derived three times. The mounts that make those paths reachable from inside
# the container are the compose file's half of this; a node whose compose file
# was edited locally keeps its own and simply never gets them, at which point the
# detector finds no inbox, says so once, and lives on the backstop timer.
set_env AGENTOS_CHANNEL "$CHANNEL"
# Sticky across re-runs, exactly as on bare metal: this branch rewrites the key
# from the env var, so without the inherit an operator's narrowed policy would
# survive only until the next `install.sh` run. install_autoupdate_timer ran
# earlier (§2) and may already have filled the var from the migrated drop-in, in
# which case this is a no-op and that value wins.
inherit_policy_from_dotenv
set_env AGENTOS_AUTOUPDATE_POLICY "${AGENTOS_AUTOUPDATE_POLICY:-all}"
# Both pairs of signal keys — the host paths the root poller reads, and the
# mount sources compose interpolates. See write_signal_env_docker for which key
# belongs to whom and why they are not one key.
write_signal_env_docker
[ -n "$DOMAIN" ]       && set_env AGENTOS_DOMAIN "$DOMAIN"
[ -n "$TUNNEL_TOKEN" ] && set_env CLOUDFLARE_TUNNEL_TOKEN "$TUNNEL_TOKEN"
# The hop the node may believe, from the profile this run actually starts. Set
# AND unset from the flags, for the same reason MINIAPP_URL below is: a re-run
# that drops the proxy (`--no-https` after a `--domain`) must not leave the node
# trusting X-Forwarded-* from a sidecar that is no longer there.
TRUST_PROXY_SETTING="$(trust_proxy_setting docker)"
if [ -n "$TRUST_PROXY_SETTING" ]; then
  set_env TRUST_PROXY "$TRUST_PROXY_SETTING"
else
  unset_env TRUST_PROXY
fi
# --no-https (and quick before the tunnel resolves) leaves MINIAPP_URL empty. A
# guarded set would keep a stale value from an earlier --quick run — a dead
# trycloudflare URL that still publishes the Mini App button, contradicting the
# "--no-https ⇒ no button" contract. So actively drop it when there is no URL.
if [ -n "$MINIAPP_URL" ]; then
  set_env MINIAPP_URL "$MINIAPP_URL"
else
  unset_env MINIAPP_URL
fi
chmod 600 .env
ok ".env written (mode 600 — it holds the bot token)"

# Contour secrets merge into .env here too, so a container install's env-file
# carries them into the node. Repo checkouts, though, need a unix service account
# ($INSTALL_DIR is a container in docker mode), so they stay systemd-only — warn
# rather than silently ignore a --repo the operator passed.
merge_contour_secrets
if [ "${#CONTOUR_REPOS[@]}" -gt 0 ]; then
  warn "--repo is systemd-mode only (docker has no service account to check out under); secrets were still merged. Run the bare-metal install for repo checkouts."
fi

# ─── 6. up ──────────────────────────────────────────────────────────────────

# The host side of the signal channel, laid down before the mounts want it.
# Leaving it to compose is not an option: docker creates a missing bind-mount
# source itself, root-owned 0755, and the core (uid 1001) would then take EACCES
# on every poke it writes — a node that looks mounted and never updates.
#
# Must run AFTER the `chown -R "$(id -u):$(id -g)" "$INSTALL_DIR"` in §2, which
# walks the whole install root on every re-run and would otherwise hand the inbox
# back to the invoking user.
create_signal_dirs

PROFILE_ARGS=()
case "$HTTPS_MODE" in
  caddy)       PROFILE_ARGS=(--profile caddy) ;;
  cloudflared) PROFILE_ARGS=(--profile cloudflared) ;;
  quick)       PROFILE_ARGS=(--profile quick) ;;
esac

step "Starting"
docker compose -f "$COMPOSE_FILE" "${PROFILE_ARGS[@]}" up -d

# Automatic sslip.io is kept only with a valid certificate (12418agh2ky): a
# cloud firewall in front of :80, or Let's Encrypt's shared limit for sslip.io,
# turns it into a quick tunnel instead — §7 below resolves its hostname. The
# domain keys go first, so no Mini App button is left pointing at Caddy.
if [ "$AUTO_HTTPS" = "sslip" ]; then
  step "Checking https://${DOMAIN} from the outside"
  if verify_auto_https "$DOMAIN"; then
    ok "certificate issued — the Mini App is at https://${DOMAIN}/app"
  else
    warn "https://${DOMAIN} did not come up with a valid certificate in ~2 minutes"
    warn "(inbound :80/:443 blocked by a cloud firewall, or the Let's Encrypt limit for sslip.io)."
    warn "Falling back to a Cloudflare quick tunnel."
    docker compose -f "$COMPOSE_FILE" --profile caddy rm -sf caddy >/dev/null 2>&1 || true
    unset_env AGENTOS_DOMAIN
    unset_env MINIAPP_URL
    DOMAIN=""; MINIAPP_URL=""; HTTPS_MODE="quick"; AUTO_HTTPS="quick"
    docker compose -f "$COMPOSE_FILE" --profile quick up -d
  fi
fi

# ─── 7. quick tunnel: resolve the URL, then re-boot the node with it ─────────
#
# The chicken-and-egg this script exists to solve: the hostname does not exist
# until cloudflared has connected, but the node bakes MINIAPP_URL into Telegram's
# menu button at boot. So: bring the tunnel up, read the hostname it was given,
# write it to .env, restart the node. Manually this is the step everyone gets
# wrong (grabla #7).
if [ "$HTTPS_MODE" = "quick" ]; then
  step "Resolving the quick-tunnel hostname"
  QUICK_URL=""
  for _ in $(seq 1 30); do
    QUICK_URL="$(docker compose -f "$COMPOSE_FILE" --profile quick logs quick-tunnel 2>/dev/null \
      | grep -oE 'https://[a-z0-9-]+\.trycloudflare\.com' | tail -1 || true)"
    [ -n "$QUICK_URL" ] && break
    sleep 2
  done
  if [ -n "$QUICK_URL" ]; then
    set_env MINIAPP_URL "${QUICK_URL}/app"
    MINIAPP_URL="${QUICK_URL}/app"
    ok "$QUICK_URL"
    info "restarting the node so it registers the button with this URL"
    docker compose -f "$COMPOSE_FILE" --profile quick up -d --force-recreate node >/dev/null
  else
    warn "the tunnel did not report a hostname in 60s — the bot still works; the Mini App button is skipped."
    warn "check: docker compose -f $COMPOSE_FILE --profile quick logs quick-tunnel"
  fi
fi

# ─── 8. verify ──────────────────────────────────────────────────────────────

step "Waiting for the node to come up"
HEALTHY=0
for _ in $(seq 1 60); do
  state="$(docker inspect --format '{{.State.Health.Status}}' agentos-node 2>/dev/null || echo starting)"
  case "$state" in
    healthy)   HEALTHY=1; break ;;
    unhealthy) break ;;
  esac
  # A crash-loop will never become healthy — stop waiting out the full minute.
  running="$(docker inspect --format '{{.State.Running}}' agentos-node 2>/dev/null || echo false)"
  [ "$running" = "false" ] && break
  sleep 2
done

if [ "$HEALTHY" != "1" ]; then
  echo
  warn "the node did not report healthy. Last 30 log lines:"
  docker compose -f "$COMPOSE_FILE" logs --tail 30 node || true
  die "install did not finish cleanly. Fix the error above and re-run — your .env and data are kept."
fi
ok "node is healthy (migrations applied, store open, Mini App listening)"

# /healthz proves the API listener is up, not that the SPA shipped: an image
# built without the miniapp stage still reports healthy while /app serves a
# 503 "build not found" stub. Ask /app itself before claiming a Mini App —
# and keep "docker exec failed" apart from the stub: only a real 503 proves a
# bad image; a dead exec (container restarting, daemon hiccup) proves nothing.
if APP_CODE="$(docker exec agentos-node node -e "require('http').get('http://127.0.0.1:'+(process.env.MINIAPP_PORT||8787)+'/app',r=>{console.log(r.statusCode);r.resume()}).on('error',()=>console.log('conn_error'))" 2>/dev/null)"; then
  APP_CODE="$(printf '%s' "$APP_CODE" | tail -n1 | tr -d '[:space:]')"
else
  APP_CODE=""
fi
if [ "$APP_CODE" = "200" ]; then
  ok "Mini App SPA serves at /app"
elif [ "$APP_CODE" = "503" ]; then
  if [ "$HTTPS_MODE" = "none" ]; then
    warn "GET /app answered 503 — this release image is missing the Mini App build."
    warn "The bot works. Before adding a domain, install a release that has it: re-run with --channel stable."
  else
    warn "GET /app answered 503 — this release image is missing the Mini App build, so the"
    warn "published Telegram button would open an error page instead of the Mini App."
    warn "That is a broken release, not a broken install — the image should never ship without /app."
    die "re-run with a good release (--channel stable, or --image <repo@sha256:...>) — your .env and data are kept."
  fi
else
  warn "could not confirm the Mini App: GET /app answered ${APP_CODE:-nothing — docker exec failed}."
  warn "The node reports healthy; verify once it settles: docker compose -f $COMPOSE_FILE logs node"
fi

# ─── done ───────────────────────────────────────────────────────────────────

cat <<EOF

$(echo -e "${GREEN}${BOLD}AgentOS Node is running.${NC}")

$(bot_summary_lines)
$(if [ "$NO_TELEGRAM" != "1" ] && [ -z "${ADMIN_IDS:-}${ADMIN_USERNAMES:-}" ]; then
    echo "               No admin was configured, so this node is UNCLAIMED: the FIRST person"
    echo "               who sends it a private message becomes its admin — once, no time limit."
    echo "               Message it NOW, before anybody else does."
  fi)
  $(echo -e "${BOLD}Mini App${NC}")   $(case "$HTTPS_MODE" in
      none) echo "not published (bot-only install). Add it: re-run with --domain <host>." ;;
      *)    echo "${MINIAPP_URL:-<pending>} — open it from the bot's menu button or /app." ;;
    esac)
  $(echo -e "${BOLD}Install${NC}")    $INSTALL_DIR

  logs      docker compose -f $INSTALL_DIR/$COMPOSE_FILE logs -f node
  stop      docker compose -f $INSTALL_DIR/$COMPOSE_FILE down        $(echo -e "${DIM}(keeps your data volume)${NC}")
  upgrade   agentos upgrade                                          $(echo -e "${DIM}(backs the DB up first)${NC}")
  rollback  agentos rollback                                         $(echo -e "${DIM}(undo the last upgrade)${NC}")

EOF
