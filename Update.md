ROLE
You are a senior DevOps/backend engineer working in my repo. Build, test and document a Docker-based "Hermes stack". Work in phases. After each phase: run the acceptance checks, show me the commands and output, update HANDOFF.md, then wait for my OK. Before each phase, print your plan and ask at most 5 questions.

GOAL
A private, always-on stack that finds paid work for me (jobs + freelance), drafts tailored outreach, and publishes my blog posts. I need income soon, so reach a working daily lead digest (Phase 2) before polishing anything.

HOST (verify, don't assume)

- Machine "Medusa": CachyOS (Arch), fish shell, Docker and VirtualBox installed. Check whether Docker Engine is installed. If not, ask me whether to install it or use rootless Podman. Keep compose files compatible with both where possible.
- Internet may be phone USB tethering: metered and flaky. Poll sources every few hours at most, use ETag/If-Modified-Since caching, retry with backoff.
- A remote Fedora server may be a later target: hardcode nothing host-specific.

STACK
Tier 1 (mandatory, top of the hierarchy, starts first):

1.  tailscale: sidecar, state in a named volume, auth key from a secret, /dev/net/tun + NET_ADMIN or userspace mode.
2.  searxng: self-hosted search with JSON output enabled for machine use.
3.  control-panel: small web app (see Phase 3). It reports "not ready" until Tailscale is up and authenticated.
    Tier 2 (starts only after Tier 1 is healthy):
4.  hermes: official image nousresearch/hermes-agent, command "gateway run".
5.  lead-fetcher: my own service (Phase 2).
    Design compose so adding a future service is a ~10-line change (healthchecks, depends_on conditions, profiles).

SECURITY (non-negotiable)

- Publish no port on 0.0.0.0. SearXNG, control panel, Hermes API (8642) and dashboard (9119) must be reachable only over Tailscale (e.g. tailscale serve) and unreachable from the LAN.
- Control panel needs start/stop/restart. Do NOT mount the raw Docker socket into the app: put a docker-socket-proxy in between that allows only list/inspect/start/stop/restart. Hermes gets no socket and no host mounts except its data dir.
- Pin image tags (no :latest). Look up the current stable Hermes release tag and pin it. Non-root, cap_drop ALL plus only what is needed, memory/CPU limits, read-only rootfs where possible.
- Secrets: .env (chmod 600, gitignored) plus a documented .env.example. Never log secrets.
- Never run two Hermes gateways on the same data volume.
- Hermes Discord gateway: it only replies to me in channel its added.
- Nothing is ever sent on my behalf (applications, emails, messages). Hermes drafts, I send.

HERMES RULES

- Follow the official Docs page "Hermes Docker Setup". The interactive `setup` wizard is my step: give me the exact command and don't try to automate keys.
- Do not invent flags or env vars. Read the docs and `hermes --help`, and tell me what you couldn't verify.
- Ask me which model provider to use. Design for minimal LLM spend: deterministic filtering first, LLM only on the top N leads per day, and a hard daily spend/token cap. Use Hermes' built-in scheduling if the pinned version has it, otherwise cron in lead-fetcher.

PHASES
P1 Skeleton: tailscale + searxng + control-panel (read-only status page: health, log tail, Tailscale gate) + hermes with Telegram working.
Checks: clean checkout -> `compose up -d` -> all healthy; no 0.0.0.0 listeners from this stack; reachable from my phone over Tailscale, not from LAN; a Telegram message from my ID gets a reply, from any other ID gets none.
P2 Lead pipeline: lead-fetcher (Python 3.12, httpx, SQLite).
Sources v1 (public APIs/feeds only): Greenhouse, Lever and Ashby board endpoints for companies listed in config/companies.yaml; RemoteOK, Remotive, We Work Remotely RSS; HN "Who is hiring" via Algolia. Local sources: research Uzbekistan options (e.g. hh.uz) and verify official API/ToS before adding. No scraping where ToS forbids it (no LinkedIn, no Upwork); respect robots.txt.
Flow: fetch -> normalize -> dedupe -> score -> SQLite (status: new/shortlisted/contacted/replied/interview/rejected) -> top N daily.
Scoring config in config/profile.yaml with three tracks (backend, devops/sysadmin, security): keywords, seniority (junior/entry), remote/location rules, reject citizenship/US-only postings.
LLM step on top N only: choose the resume track, mirror the posting's keywords, draft an outreach note of at most 120 words addressed to the hiring contact or team lead.
Delivery: Telegram digest through the Hermes gateway with shortlist/skip buttons. Follow-up reminder after 5-7 days.
Checks: unit tests for scoring and dedupe; a dry run prints a digest from live sources; DB survives restart.
P3 Control panel actions: start/stop/restart via the socket proxy, with confirmation and an audit log.
P4 Blog: my GitHub is voidrc. Ask me for the blog repo and generator. Flow: I send notes in Discord -> Hermes drafts Markdown with frontmatter -> opens a PR using a fine-grained token scoped to that single repo (contents + pull requests only) -> Netlify deploy preview -> I merge.
P5 Freelance leads: Reddit r/forhire and r/hiring via RSS, HN freelancer threads, other sources verified against ToS. Alerts fast, pre-drafts a proposal.

DELIVERABLES
compose.yaml, per-service directories, healthchecks on everything, Makefile/justfile (up, down, logs, backup, update), README runbook (zero-to-running, backup/restore, upgrade, add-a-service, troubleshooting), HANDOFF.md updated after every phase.
