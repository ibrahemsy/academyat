from fastapi.testclient import TestClient

from app.main import app


client = TestClient(app)
SERVICE_TOKEN = "test-only-service-token-with-at-least-thirty-two-characters"


def _headers() -> dict[str, str]:
    return {"X-Academiyat-Service-Token": SERVICE_TOKEN}


def test_recommendations_rank_matching_course_first(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers=_headers(),
        json={
            "goal": "learn Python programming",
            "interests": ["automation"],
            "learner_level": "beginner",
            "candidates": [
                {
                    "academy_id": "programming",
                    "course_id": "design",
                    "title": "Graphic design foundations",
                    "summary": "Visual communication and layout",
                    "topics": ["typography"],
                    "level": "beginner",
                },
                {
                    "academy_id": "programming",
                    "course_id": "python",
                    "title": "Python programming for beginners",
                    "summary": "Learn coding and automation",
                    "topics": ["Python", "programming"],
                    "level": "beginner",
                },
            ],
        },
    )

    assert response.status_code == 200
    payload = response.json()
    assert payload["rankingMethod"] == "transparent-rules-v1"
    assert payload["recommendations"][0]["courseId"] == "python"
    assert payload["recommendations"][0]["score"] > payload["recommendations"][1]["score"]


def test_recommendations_require_internal_service_token(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    response = client.post(
        "/internal/v1/recommendations/courses",
        json={
            "goal": "learn Python",
            "candidates": [{"academy_id": "programming", "course_id": "python", "title": "Python", "level": "beginner"}],
        },
    )

    assert response.status_code == 401


def test_recommendation_contract_rejects_unexpected_personal_data(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers=_headers(),
        json={
            "goal": "learn Python",
            "student_email": "student@example.org",
            "candidates": [{"academy_id": "programming", "course_id": "python", "title": "Python"}],
        },
    )

    assert response.status_code == 422

def test_weak_service_token_configuration_disables_recommendations(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", "too-short")
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers={"X-Academiyat-Service-Token": "too-short"},
        json={
            "goal": "learn Python",
            "candidates": [
                {
                    "academy_id": "programming",
                    "course_id": "python",
                    "title": "Python",
                }
            ],
        },
    )

    assert response.status_code == 503

def test_arabic_learning_goals_match_arabic_course_metadata(monkeypatch) -> None:
    token = "arabic-test-service-token-with-at-least-thirty-two-characters"
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", token)
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers={"X-Academiyat-Service-Token": token},
        json={
            "goal": "تعلم البرمجة",
            "learnerLevel": "beginner",
            "candidates": [
                {
                    "academyId": "programming",
                    "courseId": "programming-basics",
                    "title": "أساسيات البرمجة",
                    "summary": "تعلم مبادئ البرمجة",
                    "level": "beginner",
                }
            ],
        },
    )

    assert response.status_code == 200
    recommendation = response.json()["recommendations"][0]
    assert recommendation["courseId"] == "programming-basics"
    assert "البرمجة" in recommendation["matchedTerms"]

def test_recommendation_rejects_unsafe_course_identifiers(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers=_headers(),
        json={
            "goal": "learn Python",
            "candidates": [
                {"academy_id": "../private", "course_id": "python", "title": "Python"}
            ],
        },
    )
    assert response.status_code == 422


def test_recommendation_rejects_duplicate_academy_course_pairs(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    candidate = {
        "academy_id": "programming",
        "course_id": "python",
        "title": "Python",
    }
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers=_headers(),
        json={"goal": "learn Python", "candidates": [candidate, candidate]},
    )
    assert response.status_code == 422


def test_recommendation_allows_same_course_id_in_different_academies(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers=_headers(),
        json={
            "goal": "learn Python",
            "candidates": [
                {"academy_id": "programming", "course_id": "intro", "title": "Python"},
                {"academy_id": "languages", "course_id": "intro", "title": "Python"},
            ],
        },
    )
    assert response.status_code == 200
    recommendations = response.json()["recommendations"]
    assert [item["academyId"] for item in recommendations] == ["languages", "programming"]


def test_arabic_recommendations_ignore_diacritics_and_normalize_alef_variants(monkeypatch) -> None:
    token = "arabic-normalization-service-token-with-at-least-thirty-two"
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", token)
    response = client.post(
        "/internal/v1/recommendations/courses",
        headers={"X-Academiyat-Service-Token": token},
        json={
            "goal": "تعلم الذكاء الاصطناعي",
            "candidates": [
                {
                    "academyId": "technology",
                    "courseId": "ai-basics",
                    "title": "الذَّكاء الإصطناعي",
                    "summary": "مقدمة في تعلم الآلة",
                }
            ],
        },
    )

    assert response.status_code == 200
    recommendation = response.json()["recommendations"][0]
    assert recommendation["courseId"] == "ai-basics"
    assert "الذكاء" in recommendation["matchedTerms"]
    assert "الاصطناعي" in recommendation["matchedTerms"]


def test_recommendations_reject_blank_goal_title_and_topic(monkeypatch) -> None:
    monkeypatch.setenv("ACADEMIYAT_AI_SERVICE_TOKEN", SERVICE_TOKEN)
    base_candidate = {
        "academyId": "programming",
        "courseId": "python",
        "title": "Python",
    }
    invalid_payloads = [
        {"goal": "   ", "candidates": [base_candidate]},
        {
            "goal": "learn Python",
            "candidates": [{**base_candidate, "title": "   "}],
        },
        {
            "goal": "learn Python",
            "candidates": [{**base_candidate, "topics": ["   "]}],
        },
        {
            "goal": "learn Python",
            "interests": ["   "],
            "candidates": [base_candidate],
        },
    ]

    for payload in invalid_payloads:
        response = client.post(
            "/internal/v1/recommendations/courses",
            headers=_headers(),
            json=payload,
        )
        assert response.status_code == 422
