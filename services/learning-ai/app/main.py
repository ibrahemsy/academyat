from fastapi import FastAPI

app = FastAPI(
    title="Academiyat Learning Intelligence",
    version="0.1.0",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)


@app.get("/health/live", include_in_schema=False)
async def liveness() -> dict[str, str]:
    """Container liveness probe; intentionally exposes no platform data."""
    return {"status": "ok", "service": "learning-intelligence"}
