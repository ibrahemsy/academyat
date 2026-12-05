import hmac
import os

from fastapi import FastAPI, Header, HTTPException

from app.contracts import (
    CourseRecommendationRequest,
    CourseRecommendationResponse,
)
from app.recommendations import rank_courses


app = FastAPI(
    title="Academiyat Learning Intelligence",
    version="0.2.0",
    docs_url=None,
    redoc_url=None,
    openapi_url=None,
)


@app.get("/health/live", include_in_schema=False)
async def liveness() -> dict[str, str]:
    """Container liveness probe; intentionally exposes no platform data."""
    return {"status": "ok", "service": "learning-intelligence"}


@app.post(
    "/internal/v1/recommendations/courses",
    response_model=CourseRecommendationResponse,
    include_in_schema=False,
)
async def recommend_courses(
    request: CourseRecommendationRequest,
    service_token: str | None = Header(
        default=None,
        alias="X-Academiyat-Service-Token",
    ),
) -> CourseRecommendationResponse:
    """Rank only the candidate courses authorized and supplied by the .NET API."""
    expected_token = os.environ.get("ACADEMIYAT_AI_SERVICE_TOKEN", "")
    if len(expected_token) < 32:
        raise HTTPException(
            status_code=503,
            detail="service_auth_not_configured",
        )
    if not service_token or not hmac.compare_digest(service_token, expected_token):
        raise HTTPException(status_code=401, detail="unauthorized_service")

    return CourseRecommendationResponse(recommendations=rank_courses(request))
