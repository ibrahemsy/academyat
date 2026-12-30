#!/usr/bin/env python3
"""Validate split Academiyat course/level JSON documents and their references."""
from __future__ import annotations

import argparse
import json
import re
from datetime import datetime
from pathlib import Path
from urllib.parse import urlparse
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
SAFE_ID = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
CONTENT_DOMAIN = re.compile(r"^[a-z][a-z0-9_-]{0,63}$")
LOCALE_TAG = re.compile(r"^[A-Za-z]{2,8}(?:-[A-Za-z0-9]{1,8})*$")
LEARNING_PROFILE_KINDS = {
    "language", "office_skill", "software_training", "academic_subject",
    "vocational_training", "certification", "other",
}


def read_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"{path}: {exc}") from exc
    if not isinstance(value, dict):
        raise ValueError(f"{path}: document root must be an object")
    return value


def safe_path(root: Path, relative: str) -> Path:
    resolved_root = root.resolve()
    candidate = (resolved_root / relative).resolve()
    if candidate != resolved_root and resolved_root not in candidate.parents:
        raise ValueError(f"Path escapes content root: {relative}")
    return candidate


def validate_academy_ids(academies: Any) -> set[str]:
    if not isinstance(academies, list):
        raise ValueError("Catalogue academies must be an array")

    academy_ids: set[str] = set()
    for academy in academies:
        if not isinstance(academy, dict):
            raise ValueError("Academy entries must be objects")
        academy_id = academy.get("id")
        if not isinstance(academy_id, str) or not SAFE_ID.fullmatch(academy_id):
            raise ValueError(f"Invalid academy ID: {academy_id}")
        if academy_id in academy_ids:
            raise ValueError(f"Duplicate academy ID: {academy_id}")
        academy_ids.add(academy_id)
    return academy_ids


def validate_assessments(assessments: Any, scope: str) -> None:
    if not isinstance(assessments, list):
        raise ValueError(f"{scope} assessments must be an array")
    assessment_ids: set[str] = set()
    for assessment in assessments:
        if not isinstance(assessment, dict):
            raise ValueError(f"{scope} contains a malformed assessment")
        assessment_id = str(assessment.get("id", ""))
        if not SAFE_ID.fullmatch(assessment_id) or assessment_id in assessment_ids:
            raise ValueError(f"{scope} has an invalid or duplicate assessment ID: {assessment_id}")
        assessment_ids.add(assessment_id)
        questions = assessment.get("questions")
        if not isinstance(questions, list):
            raise ValueError(f"Assessment {assessment_id} questions must be an array")
        question_ids: set[str] = set()
        for question in questions:
            if not isinstance(question, dict):
                raise ValueError(f"Assessment {assessment_id} contains a malformed question")
            question_id = str(question.get("id", ""))
            if not SAFE_ID.fullmatch(question_id) or question_id in question_ids:
                raise ValueError(f"Assessment {assessment_id} has an invalid or duplicate question ID")
            question_ids.add(question_id)
            if "required" in question and not isinstance(question["required"], bool):
                raise ValueError(f"Question {question_id} required flag must be a boolean")
            options = question.get("options", [])
            if not isinstance(options, list):
                raise ValueError(f"Question {question_id} options must be an array")
            option_ids: set[str] = set()
            for option in options:
                if not isinstance(option, dict):
                    raise ValueError(f"Question {question_id} contains a malformed option")
                option_id = str(option.get("id", ""))
                if not SAFE_ID.fullmatch(option_id) or option_id in option_ids:
                    raise ValueError(f"Question {question_id} has an invalid or duplicate option ID")
                option_ids.add(option_id)
            correct_ids = question.get("correctOptionIds")
            if correct_ids is None and question.get("correctOptionId") is not None:
                correct_ids = [question["correctOptionId"]]
            if correct_ids is not None:
                if not isinstance(correct_ids, list) or any(
                    not isinstance(option_id, str) or option_id not in option_ids
                    for option_id in correct_ids
                ):
                    raise ValueError(f"Question {question_id} references an unknown correct option")
            if question.get("type") == "short_answer":
                answers = question.get("correctTextAnswers")
                if not isinstance(answers, list) or not answers:
                    raise ValueError(f"Short-answer question {question_id} has no answer key")


def validate_live_sessions(sessions: Any, scope: str) -> None:
    if not isinstance(sessions, list):
        raise ValueError(f"{scope} liveSessions must be an array")
    seen_ids: set[str] = set()
    for session in sessions:
        if not isinstance(session, dict):
            raise ValueError(f"{scope} contains a malformed live session")
        session_id = str(session.get("id", ""))
        if not SAFE_ID.fullmatch(session_id) or session_id in seen_ids:
            raise ValueError(f"{scope} has an invalid or duplicate live session ID")
        seen_ids.add(session_id)
        if session.get("provider") != "google_meet":
            raise ValueError(f"Live session {session_id} has an unsupported provider")
        if session.get("status") not in {"draft", "scheduled", "cancelled"}:
            raise ValueError(f"Live session {session_id} has an invalid status")
        title = session.get("title")
        if not isinstance(title, dict) or not any(
            isinstance(value, str) and value.strip() for value in title.values()
        ):
            raise ValueError(f"Live session {session_id} requires a localized title")
        meeting_url = urlparse(str(session.get("meetingUrl", "")))
        if meeting_url.scheme != "https" or meeting_url.hostname != "meet.google.com":
            raise ValueError(f"Live session {session_id} has an invalid Google Meet URL")
        try:
            starts_at = datetime.fromisoformat(str(session["startsAt"]).replace("Z", "+00:00"))
            ends_at = datetime.fromisoformat(str(session["endsAt"]).replace("Z", "+00:00"))
        except (KeyError, ValueError) as exc:
            raise ValueError(f"Live session {session_id} has invalid ISO date/time values") from exc
        if starts_at.tzinfo is None or ends_at.tzinfo is None or ends_at <= starts_at:
            raise ValueError(f"Live session {session_id} has an invalid time range")


def validate_course_learning_profile(course: dict[str, Any], course_id: str) -> None:
    """Validate optional, backwards-compatible subject and language-learning metadata."""
    domain = course.get("contentDomain")
    if domain is not None and (
        not isinstance(domain, str) or not CONTENT_DOMAIN.fullmatch(domain)
    ):
        raise ValueError(f"Course {course_id} has an invalid contentDomain")

    profile = course.get("learningProfile")
    if profile is None:
        return
    if not isinstance(profile, dict):
        raise ValueError(f"Course {course_id} learningProfile must be an object")

    kind = profile.get("kind")
    if not isinstance(kind, str) or kind not in LEARNING_PROFILE_KINDS:
        raise ValueError(f"Course {course_id} has an unsupported learningProfile.kind")

    for field in (
        "instructionLocales",
        "targetLocales",
        "bridgeLocales",
        "terminologyLocales",
        "visibleLanguages",
    ):
        locales = profile.get(field, [])
        if not isinstance(locales, list):
            raise ValueError(f"Course {course_id} learningProfile.{field} must be an array")
        if any(not isinstance(locale, str) or not LOCALE_TAG.fullmatch(locale) for locale in locales):
            raise ValueError(f"Course {course_id} learningProfile.{field} contains an invalid locale")
        normalized_locales = [locale.casefold() for locale in locales]
        if len(normalized_locales) != len(set(normalized_locales)):
            raise ValueError(f"Course {course_id} learningProfile.{field} contains duplicates")

    show_bridge_language = profile.get("showBridgeLanguage", True)
    if not isinstance(show_bridge_language, bool):
        raise ValueError(
            f"Course {course_id} learningProfile.showBridgeLanguage must be a boolean"
        )

    if not profile.get("instructionLocales"):
        raise ValueError(f"Course {course_id} learningProfile requires instructionLocales")
    if kind == "language" and not profile.get("targetLocales"):
        raise ValueError(f"Language course {course_id} requires at least one targetLocale")


def validate(root: Path, expected_courses: int | None = None,
             expected_levels: int | None = None,
             expected_programming_courses: int | None = None,
             expected_programming_levels: int | None = None) -> tuple[int, int, int]:
    catalog_path = root / "catalog" / "courses-index.json"
    catalog = read_json(catalog_path)
    if catalog.get("documentType") != "course_catalog":
        raise ValueError("Catalogue documentType must be course_catalog")
    academies = catalog.get("academies")
    courses = catalog.get("courses")
    if not isinstance(academies, list) or not isinstance(courses, list):
        raise ValueError("Catalogue academies and courses must be arrays")

    academy_ids = validate_academy_ids(academies)

    # The imported curriculum is a subset of the programming academy. Count
    # only source-backed course IDs for the import-specific expected totals.
    imported_source_dir = root / "catalog" / "imported" / "develop-unified-curriculum"
    imported_programming_ids = {
        str(source.get("id") or path.stem)
        for path in imported_source_dir.glob("*.json")
        for source in [read_json(path)]
    }

    seen_courses: set[tuple[str, str]] = set()
    course_count = level_count = lesson_count = 0
    programming_course_count = programming_level_count = 0
    for entry in courses:
        if not isinstance(entry, dict):
            raise ValueError("Catalogue course entries must be objects")
        academy_id = str(entry.get("academyId", ""))
        course_id = str(entry.get("id", ""))
        if not SAFE_ID.fullmatch(academy_id) or not SAFE_ID.fullmatch(course_id):
            raise ValueError(f"Unsafe academy/course identifier: {academy_id}/{course_id}")
        if academy_id not in academy_ids:
            raise ValueError(f"Course {course_id} references missing academy {academy_id}")
        key = (academy_id, course_id)
        if key in seen_courses:
            raise ValueError(f"Duplicate catalogue course: {academy_id}/{course_id}")
        seen_courses.add(key)

        course_path = safe_path(root, str(entry.get("path", "")))
        course = read_json(course_path)
        if course.get("documentType") != "course" or course.get("id") != course_id:
            raise ValueError(f"Course identity mismatch: {course_path}")
        validate_course_learning_profile(course, course_id)
        if entry.get("stage") != course.get("academic", {}).get("stage"):
            raise ValueError(f"Catalogue academic stage mismatch for course {course_id}")
        if not isinstance(course.get("levelRefs"), list):
            raise ValueError(f"Course {course_id} levelRefs must be an array")
        if academy_id == "programming" and course_id in imported_programming_ids:
            programming_course_count += 1
        validate_assessments(course.get("assessments", []), f"Course {course_id}")
        seen_level_ids: set[str] = set()
        for level_ref in course["levelRefs"]:
            if not isinstance(level_ref, dict):
                raise ValueError(f"Course {course_id} has a malformed level reference")
            level_id = str(level_ref.get("id", ""))
            if not SAFE_ID.fullmatch(level_id) or level_id in seen_level_ids:
                raise ValueError(f"Invalid or duplicate level ID in course {course_id}: {level_id}")
            seen_level_ids.add(level_id)
            expected_level_path = f"levels/{level_id}.json"
            if level_ref.get("path") != expected_level_path:
                raise ValueError(f"Non-canonical level path for {course_id}/{level_id}")
            level_path = safe_path(course_path.parent, expected_level_path)
            level = read_json(level_path)
            if level.get("documentType") != "level" or level.get("id") != level_id:
                raise ValueError(f"Level identity mismatch: {level_path}")
            if level.get("courseId") != course_id:
                raise ValueError(f"Level {level_id} points to the wrong parent course")
            units = level.get("units")
            assessments = level.get("assessments")
            if not isinstance(units, list) or not isinstance(assessments, list):
                raise ValueError(f"Level {level_id} units and assessments must be arrays")

            validate_assessments(assessments, f"Level {level_id}")
            validate_live_sessions(level.get("liveSessions", []), f"Level {level_id}")
            assessment_ids = {item["id"] for item in assessments}
            lesson_ids: set[str] = set()
            for unit in units:
                if not isinstance(unit, dict) or not isinstance(unit.get("lessons"), list):
                    raise ValueError(f"Level {level_id} contains a malformed unit")
                for lesson in unit["lessons"]:
                    if not isinstance(lesson, dict):
                        raise ValueError(f"Level {level_id} contains a malformed lesson")
                    lesson_id = str(lesson.get("id", ""))
                    if not SAFE_ID.fullmatch(lesson_id) or lesson_id in lesson_ids:
                        raise ValueError(f"Invalid or duplicate lesson ID: {lesson_id}")
                    lesson_ids.add(lesson_id)
                    if not isinstance(lesson.get("contentVersion"), int) or lesson["contentVersion"] < 1:
                        raise ValueError(f"Lesson {lesson_id} has invalid contentVersion")
                    refs = lesson.get("assessmentRefs", [])
                    if not isinstance(refs, list) or any(ref not in assessment_ids for ref in refs):
                        raise ValueError(f"Lesson {lesson_id} references a missing assessment")
            lesson_count += len(lesson_ids)
            level_count += 1
            if academy_id == "programming" and course_id in imported_programming_ids:
                programming_level_count += 1
        course_count += 1

    if expected_courses is not None and course_count != expected_courses:
        raise ValueError(f"Expected {expected_courses} courses, found {course_count}")
    if expected_levels is not None and level_count != expected_levels:
        raise ValueError(f"Expected {expected_levels} levels, found {level_count}")
    if expected_programming_courses is not None and programming_course_count != expected_programming_courses:
        raise ValueError(f"Expected {expected_programming_courses} programming courses, found {programming_course_count}")
    if expected_programming_levels is not None and programming_level_count != expected_programming_levels:
        raise ValueError(f"Expected {expected_programming_levels} programming levels, found {programming_level_count}")
    return course_count, level_count, lesson_count


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--content-root", type=Path, default=ROOT / "content")
    parser.add_argument("--expected-courses", type=int)
    parser.add_argument("--expected-levels", type=int)
    parser.add_argument("--expected-programming-courses", type=int)
    parser.add_argument("--expected-programming-levels", type=int)
    args = parser.parse_args()
    courses, levels, lessons = validate(
        args.content_root, args.expected_courses, args.expected_levels,
        args.expected_programming_courses, args.expected_programming_levels)
    print(f"Validated {courses} courses, {levels} levels and {lessons} lessons.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
