#!/usr/bin/env python3
"""Validate split Academiyat course/level JSON documents and their references."""
from __future__ import annotations

import argparse
import json
import re
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
SAFE_ID = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")


def read_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"{path}: {exc}") from exc
    if not isinstance(value, dict):
        raise ValueError(f"{path}: document root must be an object")
    return value


def safe_path(root: Path, relative: str) -> Path:
    candidate = (root / relative).resolve()
    if root.resolve() not in candidate.parents:
        raise ValueError(f"Path escapes content root: {relative}")
    return candidate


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

    academy_ids = {item.get("id") for item in academies if isinstance(item, dict)}
    if len(academy_ids) != len(academies):
        raise ValueError("Academy IDs must be unique and all academy entries must be objects")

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
        if not isinstance(course.get("levelRefs"), list):
            raise ValueError(f"Course {course_id} levelRefs must be an array")
        if academy_id == "programming":
            programming_course_count += 1
        seen_level_ids: set[str] = set()
        for level_ref in course["levelRefs"]:
            if not isinstance(level_ref, dict):
                raise ValueError(f"Course {course_id} has a malformed level reference")
            level_id = str(level_ref.get("id", ""))
            if not SAFE_ID.fullmatch(level_id) or level_id in seen_level_ids:
                raise ValueError(f"Invalid or duplicate level ID in course {course_id}: {level_id}")
            seen_level_ids.add(level_id)
            level_path = safe_path(course_path.parent, str(level_ref.get("path", "")))
            level = read_json(level_path)
            if level.get("documentType") != "level" or level.get("id") != level_id:
                raise ValueError(f"Level identity mismatch: {level_path}")
            if level.get("courseId") != course_id:
                raise ValueError(f"Level {level_id} points to the wrong parent course")
            units = level.get("units")
            assessments = level.get("assessments")
            if not isinstance(units, list) or not isinstance(assessments, list):
                raise ValueError(f"Level {level_id} units and assessments must be arrays")

            assessment_ids = [item.get("id") for item in assessments if isinstance(item, dict)]
            if len(assessment_ids) != len(assessments) or len(set(assessment_ids)) != len(assessment_ids):
                raise ValueError(f"Level {level_id} has malformed or duplicate assessments")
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
            for assessment in assessments:
                questions = assessment.get("questions")
                if not isinstance(questions, list):
                    raise ValueError(f"Assessment {assessment.get('id')} questions must be an array")
                question_ids = [question.get("id") for question in questions if isinstance(question, dict)]
                if len(question_ids) != len(questions) or len(set(question_ids)) != len(question_ids):
                    raise ValueError(f"Assessment {assessment.get('id')} has malformed or duplicate questions")

            lesson_count += len(lesson_ids)
            level_count += 1
            if academy_id == "programming":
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
