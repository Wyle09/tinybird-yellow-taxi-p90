.PHONY: help download up down logs ps wait tb-deploy reset ingest query api-answer run ingest-months ch-shell

DEFAULT_MONTH := 2025-11
MONTH ?= $(DEFAULT_MONTH)
MONTHS ?=
LIMIT ?= 20
SERVICE := tinybird-local
TB_HOST := http://localhost:8001

help:
	@echo "Usage:"
	@echo "  make run MONTH=YYYY-MM [LIMIT=20]          Full flow for one month (download -> ingest -> API answer)"
	@echo "  make download [MONTH=YYYY-MM]              Download one NYC Yellow Taxi parquet file"
	@echo "  make tb-deploy                              Deploy Tinybird project files from this repo"
	@echo "  make ingest MONTH=YYYY-MM                   Append one parquet file into yellow_trips_raw"
	@echo "  make query MONTH=YYYY-MM [LIMIT=20]         Query trips above monthly p90 distance"
	@echo "  make api-answer MONTH=YYYY-MM [LIMIT=20]    Return final answer as Tinybird API JSON response"
	@echo "  make ch-shell                               Open ClickHouse interactive shell"
	@echo "  make reset                                  Truncate yellow_trips_raw"
	@echo "  make up|down|logs|ps                        Manage Tinybird Local"
	@echo ""
	@echo "Examples:"
	@echo "  make run MONTH=2025-11"
	@echo "  make download MONTH=2025-10"
	@echo "  make tb-deploy"
	@echo "  make ingest MONTH=2025-10"
	@echo "  make query MONTH=2025-11 LIMIT=50"
	@echo "  make api-answer MONTH=2025-11 LIMIT=50"
	@echo "  make ch-shell"

download:
	@MONTH=$(MONTH) bash scripts/download.sh

up:
	@docker compose up -d $(SERVICE)

down:
	@docker compose down

logs:
	@docker compose logs -f $(SERVICE)

ps:
	@docker compose ps

wait: up
	@for i in $$(seq 1 60); do \
		status=$$(docker inspect -f '{{.State.Health.Status}}' $(SERVICE) 2>/dev/null || true); \
		if [ "$$status" = "healthy" ]; then exit 0; fi; \
		sleep 2; \
	done; \
	echo "Service $(SERVICE) did not become healthy in time." >&2; \
	exit 1

ch-shell: wait
	@docker exec -it $(SERVICE) clickhouse-client

tb-deploy: wait
	@TOKEN=$$(docker exec $(SERVICE) python3 -c "import json;print(json.load(open('/app/.tinyb'))['token'])"); \
	test -n "$$TOKEN" || { echo "Could not get Tinybird Local token" >&2; exit 1; }; \
	docker exec -w /workspace $(SERVICE) tb --host $(TB_HOST) --token "$$TOKEN" deploy --wait --auto

reset: tb-deploy
	@TOKEN=$$(docker exec $(SERVICE) python3 -c "import json;print(json.load(open('/app/.tinyb'))['token'])"); \
	test -n "$$TOKEN" || { echo "Could not get Tinybird Local token" >&2; exit 1; }; \
	docker exec $(SERVICE) tb --host $(TB_HOST) --token "$$TOKEN" datasource truncate yellow_trips_raw --yes >/dev/null

ingest: tb-deploy
	@FILE="/data/yellow_tripdata_$(MONTH).parquet"; \
	MONTH_INT=$$(echo "$(MONTH)" | tr -d '-'); \
	docker exec $(SERVICE) test -f "$$FILE" || { echo "Missing $$FILE. Run 'make download MONTH=$(MONTH)' first." >&2; exit 1; }; \
	TOKEN=$$(docker exec $(SERVICE) python3 -c "import json;print(json.load(open('/app/.tinyb'))['token'])"); \
	test -n "$$TOKEN" || { echo "Could not get Tinybird Local token" >&2; exit 1; }; \
	EXISTING=$$(docker exec $(SERVICE) tb --host $(TB_HOST) --token "$$TOKEN" --output csv sql "SELECT count() FROM yellow_trips_raw WHERE toYYYYMM(tpep_pickup_datetime) = toUInt32($$MONTH_INT)" | sed -n '2p'); \
	if [ "$$EXISTING" != "0" ]; then \
		docker exec $(SERVICE) tb --host $(TB_HOST) --token "$$TOKEN" datasource delete yellow_trips_raw --sql-condition "toYYYYMM(tpep_pickup_datetime) = toUInt32($$MONTH_INT)" --yes --wait >/dev/null; \
	fi; \
	docker exec $(SERVICE) tb --host $(TB_HOST) --token "$$TOKEN" datasource append yellow_trips_raw --file "$$FILE"

query: tb-deploy
	@MONTH_INT=$$(echo "$(MONTH)" | tr -d '-'); \
	TOKEN=$$(docker exec $(SERVICE) python3 -c "import json;print(json.load(open('/app/.tinyb'))['token'])"); \
	test -n "$$TOKEN" || { echo "Could not get Tinybird Local token" >&2; exit 1; }; \
	docker exec $(SERVICE) tb --host $(TB_HOST) --token "$$TOKEN" sql "SELECT month, tpep_pickup_datetime, tpep_dropoff_datetime, trip_distance, p90_trip_distance FROM trips_over_p90 WHERE toYYYYMM(month) = toUInt32($$MONTH_INT) ORDER BY trip_distance DESC LIMIT $(LIMIT)"

api-answer: tb-deploy
	@MONTH_INT=$$(echo "$(MONTH)" | tr -d '-'); \
	TOKEN=$$(docker exec $(SERVICE) python3 -c "import json;print(json.load(open('/app/.tinyb'))['token'])"); \
	test -n "$$TOKEN" || { echo "Could not get Tinybird Local token" >&2; exit 1; }; \
	SQL="SELECT month, tpep_pickup_datetime, tpep_dropoff_datetime, trip_distance, p90_trip_distance FROM trips_over_p90 WHERE toYYYYMM(month) = toUInt32($$MONTH_INT) ORDER BY trip_distance DESC LIMIT $(LIMIT) FORMAT JSON"; \
	curl -sS -G "http://localhost:7181/v0/sql" --data-urlencode "q=$$SQL" -H "Authorization: Bearer $$TOKEN"

run:
	@$(MAKE) download MONTH=$(MONTH)
	@$(MAKE) ingest MONTH=$(MONTH)
	@$(MAKE) api-answer MONTH=$(MONTH) LIMIT=$(LIMIT)
