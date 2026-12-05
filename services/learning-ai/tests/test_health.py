from fastapi.testclient import TestClient

from app.main import app


client = TestClient(app)


def test_liveness_returns_service_status() -> None:
    response = client.get("/health/live")

    assert response.status_code == 200
    assert response.json() == {
        "status": "ok",
        "service": "learning-intelligence",
    }


def test_interactive_api_documentation_is_not_exposed() -> None:
    assert client.get("/docs").status_code == 404
    assert client.get("/openapi.json").status_code == 404
