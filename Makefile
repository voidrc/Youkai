SHELL := /bin/sh
DC := docker compose

.PHONY: init setup lockdown up down ps logs test update backup restore check

init:
	@if [ ! -f .env ]; then cp .env.example .env && chmod 600 .env && echo "created .env"; fi
	@for key in HERMES_DASHBOARD_BASIC_AUTH_PASSWORD HERMES_DASHBOARD_BASIC_AUTH_SECRET API_SERVER_KEY SEARXNG_SECRET; do \
		if grep -q "^$$key=\s*$$" .env; then \
			sed -i "s|^$$key=.*|$$key=$$(openssl rand -hex 32)|" .env; \
			echo "generated $$key"; \
		fi; \
	done
	@mkdir -p data/hermes

setup:
	@if $(DC) ps --status running -q hermes 2>/dev/null | grep -q .; then \
		echo "hermes is running; use: docker compose exec hermes hermes setup" >&2; exit 1; \
	fi
	$(DC) run --rm --no-deps hermes setup

lockdown:
	@if $(DC) ps --status running -q hermes 2>/dev/null | grep -q .; then \
		$(DC) exec hermes hermes config set unauthorized_dm_behavior ignore && $(DC) restart hermes; \
	else \
		$(DC) run --rm --no-deps hermes config set unauthorized_dm_behavior ignore; \
	fi

up:
	$(DC) up -d

down:
	$(DC) down

ps:
	$(DC) ps

logs:
	$(DC) logs -f $(S)

test:
	cd control-panel && python3 test_app.py

update:
	$(DC) pull
	$(DC) build --pull
	$(DC) up -d

backup:
	@mkdir -p backups
	@f=backups/youkai-$$(date -u +%Y%m%dT%H%M%SZ).tar.gz; \
	$(DC) stop hermes; \
	docker run --rm \
		-v youkai_tailscale-state:/ts:ro \
		-v "$$PWD/data:/data:ro" \
		-v "$$PWD/backups:/backups" \
		--entrypoint tar tailscale/tailscale:v1.104.7 \
		-czf "/$$f" -C / ts data; \
	rc=$$?; \
	$(DC) start hermes; \
	if [ $$rc -ne 0 ]; then echo "backup failed" >&2; exit $$rc; fi; \
	chmod 600 "$$f" && echo "$$f"

restore:
	@if $(DC) ps -q 2>/dev/null | grep -q .; then \
		echo "stack must be down: make down first" >&2; exit 1; \
	fi
	@test -n "$(F)" || { echo "usage: make restore F=backups/youkai-<ts>.tar.gz" >&2; exit 1; }
	docker run --rm \
		-v youkai_tailscale-state:/ts \
		-v "$$PWD/data:/data" \
		-v "$$PWD/backups:/backups:ro" \
		--entrypoint sh tailscale/tailscale:v1.104.7 \
		-c 'mkdir -p /r && tar xzf "/backups/$(notdir $(F))" -C /r && cp -a /r/ts/. /ts/ && cp -a /r/data/. /data/'

check:
	@bad=$$(docker ps --filter label=com.docker.compose.project=youkai \
		--format '{{.Names}} {{.Ports}}' | awk '/->/ { print $$1 }'); \
	if [ -n "$$bad" ]; then echo "PUBLISHED PORTS: $$bad" >&2; exit 1; fi; \
	echo "no published ports"
	@echo "--- host listeners:"; ss -tlnH
	@echo "--- health:"; docker ps --filter label=com.docker.compose.project=youkai \
		--format '{{.Names}}\t{{.Status}}'
