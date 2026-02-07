# Tinybird Data Engineer Assessment: NYC Yellow Taxi (p90 by month)

## Problem
Given NYC Yellow Taxi Trips parquet files, return all trips with `trip_distance` above the `0.9` percentile.

Dataset source:
- https://www1.nyc.gov/site/tlc/about/tlc-trip-record-data.page
- https://d37ci6vzurychx.cloudfront.net/trip-data/yellow_tripdata_YYYY-MM.parquet

## Assumptions
- Percentile is computed **per month** (`YYYY-MM`).
- Final answer for a month is: rows where `trip_distance > p90(month)`.
- No additional data cleansing filters are applied (outliers are kept as-is).

## Solution Overview
- Raw data is ingested into Tinybird datasource `yellow_trips_raw`.
- Pipe `trips_over_p90` computes:
  - `base_rows`: normalized base projection with month.
  - `monthly_p90`: `quantileExact(0.9)` by month.
  - `top_trips`: rows above each month percentile.
- Ingestion is idempotent per month: existing rows for the target month are deleted before appending.

## Repo Structure
- `scripts/download.sh`: download one parquet file (`MONTH=YYYY-MM`).
- `datasources/yellow_trips_raw.datasource`: Tinybird datasource schema.
- `pipes/trips_over_p90.pipe`: Tinybird query pipeline.
- `docker-compose.yml`: Tinybird Local runtime.
- `makefile`: reproducible commands.

## Prerequisites
- Docker + Docker Compose plugin
- Make

## Fast Repro (Reviewer Path)

Recommended minimal sequence:

```bash
make up
make tb-deploy
make run MONTH=2025-11 LIMIT=20
```

`make run` executes:
1. `download`
2. `ingest`
3. `api-answer` (JSON response from Tinybird API)

If you want a fully clean local state first:

```bash
docker compose down -v
make up
make tb-deploy
make run MONTH=2025-11 LIMIT=20
```

See all commands:

```bash
make help
```

## Example Final API Output (truncated)

```json
{
  "meta": [
    { "name": "month", "type": "Nullable(Date)" },
    { "name": "trip_distance", "type": "Nullable(Float32)" },
    { "name": "p90_trip_distance", "type": "Nullable(Float32)" }
  ],
  "data": [
    {
      "month": "2025-11-01",
      "trip_distance": 256067.66,
      "p90_trip_distance": 8.83
    }
  ]
}
```

## Notes / Tradeoffs
- Storage layer does not enforce row-level uniqueness constraints.
- Deduplication strategy is ingestion-time month replacement.
- Nullable schema is used to reduce quarantine risk when source fields are null.
- No third-party services are used beyond Tinybird Local + Docker.
- `.tinyb` contains local tokens and is ignored by `.gitignore` (do not commit it).
