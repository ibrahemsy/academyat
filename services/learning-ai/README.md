# Learning Intelligence Service

A private, independently deployable Python service for bounded educational-intelligence capabilities.

## Current capabilities

- `GET /health/live` — process liveness probe.
- `POST /internal/v1/recommendations/courses` — deterministic catalogue ranking using a transparent ruleset.

The recommendation endpoint accepts only a learning goal, optional topic interests, learner level and a bounded list of candidate course metadata. The caller must supply only published courses the learner is already allowed to discover. The strict request schema rejects unexpected fields, including personal identifiers.

The ranking is a transparent baseline (`transparent-rules-v1`), not a machine-learning model and not a generated AI judgment. It returns scores, matched terms and short rationales so the platform can evaluate it before any student-facing release.

## Local run

From this directory:

```sh
python -m venv .venv
# Windows: .venv\\Scripts\\activate
# macOS/Linux: source .venv/bin/activate
python -m pip install -r requirements-dev.txt
```

Set a long random token in `ACADEMIYAT_AI_SERVICE_TOKEN`, then:

```sh
uvicorn app.main:app --host 127.0.0.1 --port 8090
python -m pytest -q
```

The internal endpoint requires the `X-Academiyat-Service-Token` header. Interactive API documentation is disabled.

## Security boundary

Production traffic must come only from the private application network and an authenticated .NET service caller. Do not expose this service directly to Flutter clients or the public internet. Do not add direct database credentials here. The .NET adapter is not implemented yet, so the recommendation capability is not connected to the application UI.
