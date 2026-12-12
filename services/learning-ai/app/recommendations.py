import re
import unicodedata

from app.contracts import (
    CourseRecommendation,
    CourseRecommendationRequest,
)


TOKEN_PATTERN = re.compile(r"[^\\W_]+", re.UNICODE)
ARABIC_TRANSLATION = str.maketrans({
    "أ": "ا",
    "إ": "ا",
    "آ": "ا",
    "ٱ": "ا",
    "ؤ": "و",
    "ئ": "ي",
    "ى": "ي",
})


def _normalize_text(value: str) -> str:
    # Normalize common Arabic spelling variants and remove optional marks.
    without_marks = "".join(
        character
        for character in unicodedata.normalize("NFKC", value)
        if unicodedata.category(character) != "Mn" and character != "ـ"
    )
    return without_marks.translate(ARABIC_TRANSLATION).casefold()


def _tokens(value: str) -> set[str]:
    return {
        token
        for token in TOKEN_PATTERN.findall(_normalize_text(value))
        if len(token) > 1
    }


def rank_courses(
    request: CourseRecommendationRequest,
) -> list[CourseRecommendation]:
    query_terms = _tokens(" ".join([request.goal, *request.interests]))
    results: list[CourseRecommendation] = []

    for course in request.candidates:
        course_terms = _tokens(
            " ".join([course.title, course.summary, *course.topics])
        )
        matched = sorted(query_terms.intersection(course_terms))

        if query_terms:
            coverage = len(matched) / len(query_terms)
            precision = len(matched) / max(len(course_terms), 1)
            score = round((coverage * 70) + (precision * 30))
        else:
            score = 0

        level_bonus = 0
        if course.level == "all_levels":
            level_bonus = 10
        elif request.learner_level != "unknown":
            if course.level == request.learner_level:
                level_bonus = 15
            elif (
                (request.learner_level, course.level)
                in {
                    ("beginner", "intermediate"),
                    ("intermediate", "beginner"),
                    ("intermediate", "advanced"),
                    ("advanced", "intermediate"),
                }
            ):
                level_bonus = 7

        score = min(100, score + level_bonus)
        if matched:
            rationale = "Matches learning topics: " + ", ".join(matched[:6])
        elif level_bonus:
            rationale = "Suggested because its course level fits the learner level."
        else:
            rationale = "No direct topic match; shown after stronger matches."

        results.append(
            CourseRecommendation(
                academy_id=course.academy_id,
                course_id=course.course_id,
                score=score,
                matched_terms=matched[:10],
                rationale=rationale,
            )
        )

    return sorted(
        results,
        key=lambda item: (
            -item.score,
            item.academy_id.casefold(),
            item.course_id.casefold(),
        ),
    )
