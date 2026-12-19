# HANDOFF

## Phase 1 status

Files written and verified; Tier 1 left running (tailscale restart-loops until
a real auth key is supplied).

## Decisions

- Userspace Tailscale is the only ingress; no published host ports anywhere.
- No valkey service: SearXNG limiter is off (`server.limiter: false`).
- Tecnativa docker-socket-proxy with `POST=0` in Phase 1 (Phase 3 adds
  ALLOW_START/ALLOW_STOP/ALLOW_RESTARTS).
- Hermes pinned `nousresearch/hermes-agent:v0.23.4` (released 2026-11-24, same
  day — fallback tag `v0.23.2`) pinned additionally by digest.
- Hermes cannot run non-root/read-only: s6 `/init` must start as root to chown
  the volume, then drops to `hermes` (UID 10000).
- Docker daemon is started manually and not enabled at boot (owner's choice):
  the stack is not reboot-persistent.
- Provider: Anthropic direct, spend cap set in the Anthropic console. Hermes
  has no documented hard daily spend cap — Phase 2 enforces it in
  lead-fetcher.

## Verified

- `make init`: `.env` mode 600, secrets generated without being printed.
- `docker compose config -q` passes (ID vars supplied via env).
- `make test`: 5/5 stdlib unittests (log demux + readiness decision).
- Tier 1 up: searxng healthy (read_only rootfs + tmpfs /tmp works; one
  harmless `update-ca-certificates` RO warning in its logs), socket-proxy
  healthy as root with `cap_drop ALL` + `no-new-privileges`, control-panel
  `/healthz` = 503 and banner NOT READY while tailscale is unauthenticated.
- `TS_AUTHKEY=file:/run/secrets/ts_authkey` works: containerboot read the
  secret and attempted login (rejected only because the key was fake).
- SearXNG `SEARXNG_SECRET` env overrides `server.secret_key`
  (settings_defaults.py `environ_name='SEARXNG_SECRET'`); JSON search returns
  `{"query":...}` over HTTP 200.
- Isolation: no published ports (`docker ps` shows EXPOSE only), no new host
  listener in `ss -tlnH`, socket-proxy/control-panel do not resolve from
  searxng, POST to the proxy = 403.
- Hermes: `nousresearch/hermes-agent:v0.23.4` boots and runs `--version`
  (v0.23.4, upstream 8fc03744) with `cap_drop ALL` + `no-new-privileges` and
  `cap_add [CHOWN, SETUID, SETGID, DAC_OVERRIDE, FOWNER, KILL]`. Dropping FOWNER
  breaks `chmod /run/hermes-service`; dropping DAC_OVERRIDE breaks writing
  `/opt/data/.env` on a foreign-owned dir. Dropping KILL hangs shutdown. All six are required.
- `hermes cron` and `hermes config` subcommands exist;
  `hermes config set unauthorized_dm_behavior ignore` works (writes
  `/opt/data/config.yaml`) — `make lockdown` syntax confirmed.
- Hermes image contains `curl` (healthcheck uses it on :8642/health).
- `tailscale` runs with `cap_drop ALL`, no added caps, no /dev/net/tun.
- `make check` reports no published ports correctly (EXPOSE lines like
  `8000/tcp` are not flagged).

## Caveats found during verification

- Without `CAP_KILL`, s6 (root) cannot signal the uid-10000 services, so one-shot
  `compose run` containers and `docker stop` hang on shutdown. `KILL` was added;
  `compose run --rm --no-deps hermes config set ...` now exits in ~7s with no
  leftover container.
- First-ever boot of a Hermes container is slow (~1-2 min: seeds config.yaml,
  .env, syncs 44 bundled skills).

## Pending owner

- Real `TS_AUTHKEY` in `.env`, then `make setup`, `make lockdown`, `make up`.
- `tailscale serve` JSON proxying to non-localhost service names is written
  per the documented TS_SERVE_CONFIG format but untested without a key.
- MagicDNS + HTTPS certificates must be enabled in the tailnet admin first.

## Next phase

- Phase 2: `lead-fetcher` service (template at bottom of compose.yaml),
  Hermes spend cap enforcement.
- Phase 3: control-panel POST routes via socket-proxy ALLOW_* flags.

## Phase 1 live acceptance (2026-11-25)

- All five services healthy after `make up`; `make check`: no published ports.
- `tailscale serve` JSON config proxies to service names (hypothesis confirmed);
  cert issued for the node.
- Over the tailnet (from medusa): control panel `/healthz` 200 "ready", SearXNG
  JSON 200 with 28 results, Hermes `/health` 200, dashboard redirects to `/login`.
- LAN IP of the host: ports 443/8000/8080/8642/9119/2375 all refuse connections.
- API: no key 401, key from root `.env` 200. Hermes' own `/opt/data/.env` overrides
  compose env, and it held a different `API_SERVER_KEY`; that line is commented out
  (backup: `data/hermes/.env.bak-apikey`).
- Telegram and Discord: owner's messages got replies (gateway.log).
  `unauthorized_dm_behavior` = ignore.
- Provider in use is OpenRouter with a free model, not Anthropic direct as planned.

Still open: phone test, stranger test on Telegram/Discord, dashboard login in a
browser, `make backup`/`restore`, API-server warning (terminal backend `local`).
