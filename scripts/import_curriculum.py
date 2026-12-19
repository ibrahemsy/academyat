#!/usr/bin/env python3
"""Normalize imported course JSON into Academiyat's canonical curriculum format.

This script is intentionally offline and uses only the Python standard library.
It preserves source IDs and original bilingual text. It does not generate or
rewrite educational content, and every imported course remains a draft.
"""
from __future__ import annotations

import argparse
import hashlib
import json
from pathlib import Path
from typing import Any


DEFAULT_INPUT = Path("content/imports/flutter-programming-academy/assets/courses")
DEFAULT_OUTPUT = Path("content/catalog/imported")
DEFAULT_MANIFEST_ROOT = Path("content/imports/flutter-programming-academy")


def read_json(path: Path) -> Any:
    with path.open("r", encoding="utf-8") as handle:
        return json.load(handle)


def text_pair(en: Any, ar: Any) -> dict[str, str]:
    return {"en": str(en or ""), "ar": str(ar or "")}


def collect_source_blob_shas(manifest_root: Path) -> dict[str, str]:
    result: dict[str, str] = {}
    if not manifest_root.exists():
        return result
    for path in manifest_root.rglob("*.json"):
        if "manifest" not in path.name.lower():
            continue
        try:
            manifest = read_json(path)
        except (OSError, json.JSONDecodeError):
            continue
        for item in manifest.get("files", []):
            source_path = item.get("sourcePath") or item.get("path")
            if not source_path and item.get("name"):
                source_path = f"assets/courses/{item['name']}"
            if source_path:
                result[Path(source_path).name] = str(item.get("sourceBlobSha") or "")
    return result


def normalize_question(question: dict[str, Any], course_id: str, lesson_id: str) -> dict[str, Any]:
    options = question.get("options") or []
    options_ar = question.get("optionsAr") or []
    correct = question.get("correctIndex")
    issues: list[str] = []
    if not isinstance(correct, int) or correct < 0 or correct >= len(options):
        issues.append("invalid_correct_index")
    if not options:
        issues.append("missing_options")
    return {
        "id": str(question.get("id") or f"{course_id}_{lesson_id}_question"),
        "prompt": text_pair(question.get("question"), question.get("questionAr")),
        "options": {
            "en": [str(value) for value in options],
            "ar": [str(value) for value in options_ar],
        },
        "correctIndex": correct,
        "explanation": text_pair(question.get("explanation"), question.get("explanationAr")),
        "reviewIssues": issues,
    }


def normalize_assessment(assessment: dict[str, Any], course_id: str, lesson_id: str = "") -> dict[str, Any]:
    questions = assessment.get("questions") or []
    return {
        "id": str(assessment.get("id") or f"{course_id}_{lesson_id}_assessment"),
        "title": text_pair(assessment.get("title"), assessment.get("titleAr")),
        "type": str(assessment.get("type") or ("lesson_quiz" if lesson_id else "course_exam")),
        "passPercent": assessment.get("passPercent"),
        "requiredLevelIds": assessment.get("requiredLevelIds") or [],
        "questions": [
            normalize_question(q, course_id, lesson_id or "course")
            for q in questions
            if isinstance(q, dict)
        ],
    }


def normalize_course(source_path: Path, blob_shas: dict[str, str], source_commit: str) -> dict[str, Any]:
    raw = read_json(source_path)
    course_id = str(raw.get("id") or source_path.stem)
    review_issues: list[str] = []
    normalized_levels = []
    lesson_count = 0

    for level in raw.get("levels") or []:
        normalized_lessons = []
        for lesson in level.get("lessons") or []:
            lesson_count += 1
            lesson_id = str(lesson.get("id") or f"{course_id}_lesson_{lesson_count}")
            content_en = str(lesson.get("content") or "")
            content_ar = str(lesson.get("contentAr") or "")
            lesson_issues = []
            if len(content_en.strip()) < 15 and len(content_ar.strip()) < 15:
                lesson_issues.append("missing_or_very_short_content")
            quiz = lesson.get("quiz")
            normalized_lessons.append({
                "id": lesson_id,
                "title": text_pair(lesson.get("title"), lesson.get("titleAr")),
                "content": text_pair(content_en, content_ar),
                "codeExamples": [str(value) for value in lesson.get("codeExamples") or []],
                "durationMinutes": lesson.get("durationMinutes"),
                "assessment": normalize_assessment(quiz, course_id, lesson_id) if isinstance(quiz, dict) else None,
                "review": {"status": "draft", "issues": lesson_issues},
            })
        normalized_levels.append({
            "id": str(level.get("id") or f"{course_id}_level_{level.get('order', 0)}"),
            "title": text_pair(level.get("name"), level.get("nameAr")),
            "description": text_pair(level.get("description"), level.get("descriptionAr")),
            "order": level.get("order", 0),
            "requiredExamId": level.get("requiredExamId"),
            "lessons": normalized_lessons,
        })

    exams = [
        normalize_assessment(exam, course_id)
        for exam in raw.get("exams") or []
        if isinstance(exam, dict)
    ]
    if not normalized_levels:
        review_issues.append("missing_levels")
    if lesson_count == 0:
        review_issues.append("missing_lessons")

    raw_bytes = source_path.read_bytes()
    return {
        "schemaVersion": 1,
        "id": course_id,
        "title": text_pair(raw.get("name"), raw.get("nameAr")),
        "description": text_pair(raw.get("description"), raw.get("descriptionAr")),
        "presentation": {
            "icon": raw.get("icon"),
            "colorValue": raw.get("colorValue"),
        },
        "levels": normalized_levels,
        "assessments": exams,
        "source": {
            "repository": "ibrahemsy/flutter-programming-academy",
            "branch": "main",
            "commit": source_commit,
            "path": f"assets/courses/{source_path.name}",
            "blobSha": blob_shas.get(source_path.name) or None,
            "sha256": hashlib.sha256(raw_bytes).hexdigest(),
            "licenseStatus": "not_declared_in_source_repository",
        },
        "review": {
            "status": "draft",
            "issues": review_issues,
            "requiresHumanReview": True,
        },
    }


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--input", type=Path, default=DEFAULT_INPUT)
    parser.add_argument("--output", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--manifest-root", type=Path, default=DEFAULT_MANIFEST_ROOT)
    parser.add_argument("--source-commit", default="bbcbf66c8871420d384e7faa986c585e6edeaaa9")
    args = parser.parse_args()

    if not args.input.is_dir():
        parser.error(f"input directory not found: {args.input}")

    blob_shas = collect_source_blob_shas(args.manifest_root)
    files = sorted(path for path in args.input.glob("*.json") if path.name != "index.json")
    args.output.mkdir(parents=True, exist_ok=True)

    seen_ids: set[str] = set()
    for source_path in files:
        course = normalize_course(source_path, blob_shas, args.source_commit)
        if course["id"] in seen_ids:
            raise SystemExit(f"duplicate course id: {course['id']}")
        seen_ids.add(course["id"])
        target = args.output / f"{course['id']}.json"
        target.write_text(json.dumps(course, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")

    print(f"Normalized {len(files)} courses into {args.output}; all remain draft.")
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
