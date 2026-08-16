# Youkai — Hermes Agent + SearXNG stack (Tailscale-exposed)

Runs [Hermes Agent](https://github.com/NousResearch/hermes-agent) and
[SearXNG](https://github.com/searxng/searxng) as a Docker Compose stack with a
**Tailscale sidecar**: the Hermes gateway (`:8642`), Hermes dashboard (`:9119`), and
SearXNG (`:8080`) are only reachable over your tailnet, never on the public internet
or the host's LAN.

## Architecture

- `tailscale` — official `tailscale/tailscale` sidecar. Joins your tailnet and owns the
  network namespace.
- `hermes` — official `nousresearch/hermes-agent` image, running `gateway run`
  supervised by s6. Uses `network_mode: service:tailscale`, so anything it binds
  (dashboard, API server) is reachable only at the sidecar's tailnet IP — no ports are
  published on the host.
- `searxng` — official `searxng/searxng` image, a private meta-search engine. Also uses
  `network_mode: service:tailscale`, so it's reachable at the sidecar's tailnet IP on
  `:8080` and nowhere else.
- `searxng-valkey` — `valkey/valkey` (Redis-compatible) cache backing SearXNG's rate
  limiter/bot detection. Stays on the regular Compose network — it's only reachable
  from `searxng`, never published anywhere.
- All persistent state (`.env`, `config.yaml`, sessions, skills, memories) lives under
  `./data/hermes`, bind-mounted to `/opt/data` inside the container.
- SearXNG's config (`settings.yml`, `uwsgi.ini`) lives under `./data/searxng`, and its
  Valkey cache data lives under `./data/searxng-valkey`.
- Tailscale's own state (node key, etc.) lives under `./data/tailscale`.

### Startup order

`hermes` uses SearXNG (via `SEARXNG_URL`) as one of its `web_search` tool backends, and
both `hermes` and `searxng` need the `tailscale` sidecar's network namespace to exist
before they can bind anything. So `docker-compose.yml` enforces this order with
healthchecks + `depends_on: condition: service_healthy`:

```
tailscale (authenticated) → searxng-valkey → searxng (healthy) → hermes
```

This means `./youkai.sh up` and `./youkai.sh setup` will **block until Tailscale has
authenticated and SearXNG is responding** before Hermes starts — you don't need to
bring services up one at a time yourself. `TS_AUTHKEY` must be valid and the host must
have internet access, or the `tailscale` healthcheck will never pass and startup will
hang; check with `./youkai.sh logs tailscale` if that happens.

## First-time setup

1. Get a Tailscale auth key: https://login.tailscale.com/admin/settings/keys
   (reusable + ephemeral keys both work; tag it if you use ACL tags).
2. `./youkai.sh init` — creates `.env` from `.env.example` and generates random
   secrets for the dashboard session secret, the API server key, and the SearXNG
   secret key.
3. Edit `.env`:
   - `TS_AUTHKEY` — the key from step 1.
   - `HERMES_DASHBOARD_BASIC_AUTH_USERNAME` / `_PASSWORD` — dashboard login (defaults
     to `admin` / `changeme`, **change the password**).
4. `./youkai.sh up` — starts the stack. Tailscale authenticates first, then SearXNG
   comes up (+ its Valkey cache), then Hermes starts once SearXNG is healthy — see
   [Startup order](#startup-order). This can take a little while on the first run.
5. `./youkai.sh setup` — runs the interactive Hermes setup wizard (model provider API
   keys, chat platform tokens) and writes them into `data/hermes/.env`. SearXNG is
   already pre-wired as a free `web_search` backend (`SEARXNG_URL=http://localhost:8080`,
   reachable because Hermes and SearXNG share the Tailscale sidecar's network
   namespace) — no need to configure it manually unless you want a different provider.
   This step is otherwise the same as the "Quick start" wizard in the official docs,
   just pointed at the compose-managed data directory.
6. `./youkai.sh url` — prints the dashboard, gateway, and SearXNG URLs on your tailnet
   once the sidecar has authenticated.

## Everyday use

```
./youkai.sh up              # start the stack
./youkai.sh down             # stop it
./youkai.sh restart          # restart all containers
./youkai.sh status           # container + tailscale status
./youkai.sh url               # dashboard/gateway/SearXNG URLs on the tailnet
./youkai.sh logs [hermes|tailscale|searxng|searxng-valkey]   # follow logs
./youkai.sh shell            # bash inside the hermes container
./youkai.sh exec <args>       # run `hermes <args>` inside the container
./youkai.sh update            # pull latest images, recreate containers
```

Multi-profile (see Hermes docs → Multi-profile support):

```
./youkai.sh profile create work
./youkai.sh gateway start work
./youkai.sh gateway status work
```

## Notes

- Dashboard auth is mandatory here since it binds `0.0.0.0` inside the container
  (required for `network_mode: service:tailscale` to expose it). Basic auth
  (`HERMES_DASHBOARD_BASIC_AUTH_*`) satisfies Hermes's auth-gate requirement — do not
  set `HERMES_DASHBOARD_INSECURE`, it's a deprecated no-op.
- Nothing is published via `ports:` — by design, the only way to reach 8642/9119/8080
  is through the tailnet IP printed by `./youkai.sh url`, or a Tailscale MagicDNS name
  if you've enabled it for `TS_HOSTNAME`.
- If you want HTTPS + a stable hostname instead of a bare IP, look at `tailscale serve`
  from inside the sidecar (`docker exec youkai-tailscale tailscale serve ...`) — not
  set up here, added as a possible follow-up.
- SearXNG's rate limiter/bot detection is enabled by default (`SEARXNG_LIMITER=true`
  in `docker-compose.yml`) and backed by the `searxng-valkey` cache, which is not
  reachable outside the Compose network.
- `SEARXNG_BASE_URL` can be left blank; only set it if you configure a stable hostname
  via `tailscale serve`/MagicDNS and want SearXNG to generate correct absolute links.
- Never commit `.env` or `data/` (already in `.gitignore`) — they contain API keys and
  Tailscale node state.
