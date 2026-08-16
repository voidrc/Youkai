#!/usr/bin/env bash
# youkai.sh - control script for the Youkai Hermes Agent stack
# (Hermes gateway + dashboard, running behind a Tailscale sidecar)
set -euo pipefail

DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
cd "$DIR"

COMPOSE=(docker compose)
ENV_FILE="$DIR/.env"
ENV_EXAMPLE="$DIR/.env.example"
HERMES_SERVICE="hermes"
TS_SERVICE="tailscale"
HERMES_CONTAINER="youkai-hermes"
TS_CONTAINER="youkai-tailscale"

c_red="\033[31m"; c_green="\033[32m"; c_yellow="\033[33m"; c_blue="\033[34m"; c_reset="\033[0m"
info()  { echo -e "${c_blue}[youkai]${c_reset} $*"; }
ok()    { echo -e "${c_green}[youkai]${c_reset} $*"; }
warn()  { echo -e "${c_yellow}[youkai]${c_reset} $*"; }
err()   { echo -e "${c_red}[youkai]${c_reset} $*" >&2; }

require_env() {
  if [[ ! -f "$ENV_FILE" ]]; then
    err ".env not found. Run '$0 init' first."
    exit 1
  fi
}

cmd_init() {
  if [[ -f "$ENV_FILE" ]]; then
    warn ".env already exists, leaving it untouched."
  else
    cp "$ENV_EXAMPLE" "$ENV_FILE"
    ok "Created .env from .env.example."
  fi

  # Auto-generate secrets if left blank.
  local secret key
  if grep -q '^HERMES_DASHBOARD_BASIC_AUTH_SECRET=$' "$ENV_FILE"; then
    secret="$(openssl rand -hex 32)"
    sed -i "s/^HERMES_DASHBOARD_BASIC_AUTH_SECRET=$/HERMES_DASHBOARD_BASIC_AUTH_SECRET=${secret}/" "$ENV_FILE"
    ok "Generated HERMES_DASHBOARD_BASIC_AUTH_SECRET."
  fi
  if grep -q '^API_SERVER_KEY=$' "$ENV_FILE"; then
    key="$(openssl rand -hex 32)"
    sed -i "s/^API_SERVER_KEY=$/API_SERVER_KEY=${key}/" "$ENV_FILE"
    ok "Generated API_SERVER_KEY."
  fi
  if grep -q '^SEARXNG_SECRET=$' "$ENV_FILE"; then
    secret="$(openssl rand -hex 32)"
    sed -i "s/^SEARXNG_SECRET=$/SEARXNG_SECRET=${secret}/" "$ENV_FILE"
    ok "Generated SEARXNG_SECRET."
  fi

  mkdir -p "$DIR/data/hermes" "$DIR/data/tailscale" "$DIR/data/searxng" "$DIR/data/searxng-valkey"

  if grep -q '^TS_AUTHKEY=$' "$ENV_FILE"; then
    warn "TS_AUTHKEY is empty. Get one at https://login.tailscale.com/admin/settings/keys and set it in .env before running '$0 up'."
  fi
  if grep -q '^HERMES_DASHBOARD_BASIC_AUTH_PASSWORD=changeme$' "$ENV_FILE"; then
    warn "HERMES_DASHBOARD_BASIC_AUTH_PASSWORD is still the default 'changeme'. Edit .env before exposing the dashboard."
  fi
}

cmd_up() {
  require_env
  info "Starting stack (tailscale must authenticate, then searxng must be healthy, before hermes starts)..."
  "${COMPOSE[@]}" up -d
  ok "Stack started. Run '$0 status' or '$0 url' to check on it."
}

cmd_down() {
  "${COMPOSE[@]}" down
}

cmd_restart() {
  require_env
  "${COMPOSE[@]}" restart
}

cmd_logs() {
  "${COMPOSE[@]}" logs -f --tail=200 "${1:-}"
}

cmd_status() {
  "${COMPOSE[@]}" ps
  echo
  if docker exec "$TS_CONTAINER" tailscale status >/dev/null 2>&1; then
    docker exec "$TS_CONTAINER" tailscale status
  else
    warn "Tailscale sidecar not reachable yet."
  fi
}

cmd_ip() {
  docker exec "$TS_CONTAINER" tailscale ip -4
}

cmd_url() {
  local ip
  ip="$(docker exec "$TS_CONTAINER" tailscale ip -4 2>/dev/null || true)"
  if [[ -z "$ip" ]]; then
    err "Could not resolve Tailscale IP. Is the stack up and authenticated? See '$0 status'."
    exit 1
  fi
  echo "Dashboard: http://${ip}:9119"
  echo "Gateway API: http://${ip}:8642"
  echo "SearXNG: http://${ip}:8080"
}

cmd_setup() {
  require_env
  info "Ensuring tailscale is authenticated and searxng is healthy before starting Hermes setup (this can take a bit on first run)..."
  info "Running interactive Hermes setup wizard (writes into data/hermes/.env)..."
  "${COMPOSE[@]}" run --rm "$HERMES_SERVICE" setup
}

cmd_setup_portal() {
  require_env
  docker exec -it "$HERMES_CONTAINER" hermes setup --portal
}

cmd_shell() {
  docker exec -it "$HERMES_CONTAINER" bash
}

cmd_exec() {
  docker exec -it "$HERMES_CONTAINER" hermes "$@"
}

cmd_update() {
  "${COMPOSE[@]}" pull
  "${COMPOSE[@]}" up -d --force-recreate
  ok "Updated and recreated containers."
}

cmd_profile() {
  # youkai.sh profile create|start|stop|restart|status <name>
  local action="$1"; shift
  docker exec "$HERMES_CONTAINER" hermes profile "$action" "$@"
}

cmd_gateway() {
  # youkai.sh gateway start|stop|restart|status [profile]
  local action="$1"; shift || true
  local profile="${1:-}"
  if [[ -n "$profile" ]]; then
    docker exec "$HERMES_CONTAINER" hermes -p "$profile" gateway "$action"
  else
    docker exec "$HERMES_CONTAINER" hermes gateway "$action"
  fi
}

usage() {
  cat <<EOF
Usage: $0 <command> [args]

Setup:
  init                     Create .env from .env.example and generate random secrets
  setup                    Run the interactive Hermes setup wizard (first-time config/API keys)
  setup-portal             Run 'hermes setup --portal' (Nous Portal login) inside the container

Lifecycle:
  up                       Start the stack (tailscale sidecar + hermes + searxng) in the background
  down                     Stop and remove the stack containers
  restart                  Restart the running stack
  update                   Pull latest images and recreate containers

Operations:
  status                   Show container status + tailscale status
  ip                       Print the stack's Tailscale IPv4 address
  url                      Print dashboard/gateway/SearXNG URLs on the tailnet
  logs [service]           Follow logs (service: hermes | tailscale | searxng | searxng-valkey, default: all)
  shell                    Open a bash shell inside the hermes container
  exec <hermes-cli args>   Run 'hermes <args>' inside the container (e.g. exec logs --follow)

Multi-profile:
  profile <create|delete|list> [name]   Manage Hermes profiles
  gateway <start|stop|restart|status> [profile]   Control a profile's gateway

EOF
}

main() {
  local cmd="${1:-}"
  [[ $# -gt 0 ]] && shift || true
  case "$cmd" in
    init) cmd_init "$@" ;;
    up) cmd_up "$@" ;;
    down) cmd_down "$@" ;;
    restart) cmd_restart "$@" ;;
    logs) cmd_logs "$@" ;;
    status) cmd_status "$@" ;;
    ip) cmd_ip "$@" ;;
    url) cmd_url "$@" ;;
    setup) cmd_setup "$@" ;;
    setup-portal) cmd_setup_portal "$@" ;;
    shell) cmd_shell "$@" ;;
    exec) cmd_exec "$@" ;;
    update) cmd_update "$@" ;;
    profile) cmd_profile "$@" ;;
    gateway) cmd_gateway "$@" ;;
    -h|--help|help|"") usage ;;
    *) err "Unknown command: $cmd"; usage; exit 1 ;;
  esac
}

main "$@"
