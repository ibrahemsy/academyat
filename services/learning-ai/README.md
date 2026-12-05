# Learning Intelligence Service

A private, independently deployable Python service for future educational-intelligence capabilities.

## Current scope

The service currently exposes only:

- `GET /health/live` — process liveness probe.

It does not connect to PostgreSQL, access curriculum files, accept student requests, call an AI provider, or generate recommendations. Those capabilities require separately reviewed contracts and implementation.

## Local run

From this directory:

```sh
python -m venv .venv
# Windows: .venv\\Scripts\\activate
# macOS/Linux: source .venv/bin/activate
python -m pip install -r requirements.txt
uvicorn app.main:app --host 127.0.0.1 --port 8090
```

Then request `http://127.0.0.1:8090/health/live`.

## Security boundary

Production traffic must come only from the private application network and an authenticated .NET service caller. Do not expose this service directly to Flutter clients or the public internet. Do not add direct database credentials here.
