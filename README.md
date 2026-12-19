# Youkai

Private self-hosted "Hermes stack". Everything lives on private Docker
networks; the only way in is Tailscale (userspace mode, pure ingress proxy).
No service publishes a host port — `make check` audits that.

## Zero to running

```sh
sudo systemctl start docker          # docker is not enabled at boot (owner's choice)
```

1. Create a Tailscale auth key: https://login.tailscale.com/admin/settings/keys
   (reusable, ephemeral is fine). In the tailnet admin console also enable
   **MagicDNS** and **HTTPS certificates** (DNS tab) — `tailscale serve` needs
   both to issue `*.ts.net` certs.
2. `make init` — creates `.env` (mode 600) from `.env.example`, generates the
   four secrets (dashboard password/secret, API key, searxng secret) without
   printing them, and creates `data/hermes`.
3. `edit .env` — fill in `TS_AUTHKEY` and your numeric
   `TELEGRAM_ALLOWED_USERS` / `DISCORD_ALLOWED_USERS` /
   `DISCORD_ALLOWED_CHANNELS` IDs. The stack refuses to start without them
   (fail closed).
4. `make setup` — runs `hermes setup` interactively in a throwaway container.
   Choose the Anthropic provider, paste your API key, configure Telegram and
   Discord (Discord bot needs the **Message Content Intent** enabled in the
   Discord developer portal). The wizard writes `data/hermes/.env`; bot tokens
   never enter compose.
5. `make lockdown` — sets `unauthorized_dm_behavior: ignore` so strangers get
   no reply at all (default replies with a pairing code).
6. `make up` — Tier 2 (hermes) only starts once Tailscale is authenticated and
   all healthchecks pass.
7. `make check` — audits published ports, host listeners, health.

## URLs (tailnet only)

- `https://<TS_HOSTNAME>.<tailnet>.ts.net/` — control panel (container status, logs)
- `...:8080` — SearXNG
- `...:8642` — Hermes OpenAI-compatible API (Bearer `API_SERVER_KEY`)
- `...:9119` — Hermes web dashboard (basic-auth sign-in)

Set `HERMES_DASHBOARD_PUBLIC_URL=https://<TS_HOSTNAME>.<tailnet>.ts.net:9119`
in `.env` so the dashboard's Host-header guard accepts the tailnet name.

## Security model

- Tailscale userspace mode: no `/dev/net/tun`, no host ports, TLS terminated
  inside the tailscale container; `serve.json` proxies to service names.
- `socket` network is `internal: true` and contains only control-panel and
  the Tecnativa socket proxy (`POST=0`: read-only Docker API in Phase 1).
  Hermes cannot reach either — it is only on `apps`.
- Hermes runs with `cap_drop ALL` plus the minimum caps its `/init` (s6)
  needs to drop to UID 10000. Bot tokens and the Anthropic key live only in
  `data/hermes/.env` (written by the setup wizard), not in compose.
- No auth on the control panel in Phase 1: it is tailnet-only and read-only.

## Backup / restore

- `make backup` — stops hermes (SQLite WAL safety), tars `data/` + the
  `tailscale-state` volume into `backups/youkai-<UTC>.tar.gz` (mode 600),
  restarts hermes even if tar fails.
- `make down` then `make restore F=backups/youkai-<ts>.tar.gz`.

## Upgrade

Bump the pinned tags (and the hermes `sha256:` digest) in `compose.yaml`,
then `make update` (pull + build --pull + up -d).

## Add a service

Copy the commented template at the bottom of `compose.yaml`: apply the
`x-hardened` anchor, pin tag+digest, attach only `apps` (never `socket` or
`panel` unless it must), gate it on `control-panel: service_healthy` if it is
Tier 2, and add a `tailscale serve` block in `tailscale/serve.json` if it
needs a tailnet URL.

## Troubleshooting

- `control-panel` shows NOT READY: tailscale is not authenticated — check
  `docker compose logs tailscale` for the login URL or a bad auth key.
- Hermes refuses to boot: `docker compose logs hermes`; the data dir must be
  writable (UID 10000 inside the container).
- Dashboard rejects the tailnet URL: set `HERMES_DASHBOARD_PUBLIC_URL`.
- Wizard rerun while hermes is up: `docker compose exec hermes hermes setup`
  (never two processes on one data dir).

## Not verified

See `HANDOFF.md` for the current list — notably `tailscale serve` proxying to
non-localhost service names and end-to-end HTTPS can only be tested with a
real Tailscale auth key.
