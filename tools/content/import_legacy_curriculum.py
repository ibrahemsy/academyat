#!/usr/bin/env python3
"""Convert the imported legacy curriculum into one course JSON and one JSON per level.

The conversion is deterministic and preserves source identifiers, bilingual content,
quiz questions, provenance and draft/review status. It never publishes content.
"""
from __future__ import annotations

import argparse
import json
import re
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

ROOT = Path(__file__).resolve().parents[2]
DEFAULT_SOURCE = ROOT / "content/catalog/imported/develop-unified-curriculum"
DEFAULT_OUTPUT = ROOT / "content/academies/programming/courses"
DEFAULT_CATALOG = ROOT / "content/catalog/courses-index.json"
SOURCE_REPOSITORY = "ibrahemsy/flutter-programming-academy"
SOURCE_BRANCH = "develop/unified-curriculum"
SOURCE_COMMIT = "536c349e0a68ddee367a8d9296ba5957c8e345cf"
IMPORT_TIMESTAMP = "2026-12-05T00:00:00Z"


def localized(value: Any) -> dict[str, str]:
    if isinstance(value, dict):
        return {str(key): str(item) for key, item in value.items() if item is not None}
    if value is None:
        return {"ar": "", "en": ""}
    text = str(value)
    return {"ar": text, "en": text}


def question_options(value: Any) -> list[dict[str, Any]]:
    if isinstance(value, dict):
        languages = {str(k): v for k, v in value.items() if isinstance(v, list)}
    elif isinstance(value, list):
        languages = {"ar": value, "en": value}
    else:
        languages = {}
    count = max((len(items) for items in languages.values()), default=0)
    return [
        {
            "id": f"option-{index + 1}",
            "text": {
                language: str(items[index])
                for language, items in languages.items()
                if index < len(items)
            },
        }
        for index in range(count)
    ]


def convert_assessment(
    raw: Any,
    lesson_id: str | None = None,
    scope: str = "lesson",
    level_id: str | None = None,
) -> dict[str, Any] | None:
    if not isinstance(raw, dict) or not raw.get("id"):
        return None
    questions = []
    for index, item in enumerate(raw.get("questions", []) or []):
        if not isinstance(item, dict):
            continue
        options = question_options(item.get("options"))
        correct_index = item.get("correctIndex")
        correct_ids = (
            [options[correct_index]["id"]]
            if isinstance(correct_index, int) and 0 <= correct_index < len(options)
            else []
        )
        questions.append({
            "id": str(item.get("id") or f"{raw['id']}-q{index + 1}"),
            "type": "single_choice" if options else "short_answer",
            "prompt": localized(item.get("prompt")),
            "options": options,
            "correctOptionIds": correct_ids,
            "correctTextAnswers": (
                [str(item.get("correctAnswer") or item.get("answer"))]
                if not options and (item.get("correctAnswer") or item.get("answer")) else []
            ),
            "explanation": localized(item.get("explanation")),
            "points": float(item.get("points")) if isinstance(item.get("points"), (int, float)) else 1.0,
        })
    result = {
        "id": str(raw["id"]),
        "title": localized(raw.get("title")),
        "scope": scope,
        "status": "draft",
        "version": 1,
        "passThresholdPercent": raw.get("passPercent") if isinstance(raw.get("passPercent"), (int, float)) else 70,
        "questions": questions,
    }
    if lesson_id is not None:
        result["lessonId"] = lesson_id
    if level_id is not None:
        result["levelId"] = level_id
    return result


def convert_lesson(raw: dict[str, Any], index: int) -> tuple[dict[str, Any], dict[str, Any] | None]:
    lesson_id = str(raw.get("id") or f"lesson-{index + 1}")
    content = raw.get("content")
    blocks: list[dict[str, Any]] = []
    if content:
        blocks.append({"type": "text", "text": localized(content)})
    for code in raw.get("codeExamples", []) or []:
        blocks.append({"type": "code", "language": "text", "code": str(code)})
    assessment = convert_assessment(raw.get("assessment"), lesson_id)
    lesson = {
        "id": lesson_id,
        "title": localized(raw.get("title")),
        "order": (index + 1) * 1000,
        "status": "draft",
        "reviewStatus": "needs_review",
        "estimatedMinutes": raw.get("durationMinutes") if isinstance(raw.get("durationMinutes"), int) and raw.get("durationMinutes") >= 0 else 0,
        "content": {"blocks": blocks},
        "media": {"videos": [], "pdfs": []},
        "assessmentRefs": [assessment["id"]] if assessment else [],
        "prerequisites": [],
        "contentVersion": 1,
        "review": raw.get("review", {"status": "needs_review"}),
    }
    return lesson, assessment


def convert_course(source: dict[str, Any], source_path: Path) -> tuple[dict[str, Any], list[dict[str, Any]]]:
    course_id = str(source.get("id") or source_path.stem)
    levels = []
    level_documents = []
    source_assessments = source.get("assessments", []) or []
    source_levels = source.get("levels", []) or []
    referenced_level_exam_ids = {
        level.get("requiredExamId")
        for level in source_levels
        if isinstance(level, dict) and level.get("requiredExamId")
    }
    valid_level_ids = {
        str(level.get("id"))
        for level in source_levels
        if isinstance(level, dict) and level.get("id")
    }
    for raw_assessment in source_assessments:
        unknown_level_ids = set(raw_assessment.get("requiredLevelIds", []) or []) - valid_level_ids
        if unknown_level_ids:
            raise ValueError(
                f"Assessment {raw_assessment.get('id')} references unknown levels: "
                f"{sorted(unknown_level_ids)}"
            )
    course_assessments = [
        assessment
        for raw_assessment in source_assessments
        if not raw_assessment.get("requiredLevelIds")
        and raw_assessment.get("id") not in referenced_level_exam_ids
        for assessment in [convert_assessment(raw_assessment, scope="course")]
        if assessment is not None
    ]
    for level_index, raw_level in enumerate(source_levels):
        level_id = str(raw_level.get("id") or f"{course_id}-level-{level_index + 1}")
        lessons = []
        assessments = []
        for lesson_index, raw_lesson in enumerate(raw_level.get("lessons", []) or []):
            lesson, assessment = convert_lesson(raw_lesson, lesson_index)
            lessons.append(lesson)
            if assessment:
                assessments.append(assessment)
        for raw_assessment in source_assessments:
            required_level_ids = raw_assessment.get("requiredLevelIds", []) or []
            if not required_level_ids and raw_level.get("requiredExamId") == raw_assessment.get("id"):
                required_level_ids = [level_id]
            if level_id in required_level_ids:
                assessment = convert_assessment(raw_assessment, scope="level", level_id=level_id)
                if assessment:
                    assessments.append(assessment)
        unit_id = f"{level_id}-unit-01"
        units = [{
            "id": unit_id,
            "title": localized({"ar": "الوحدة الأولى", "en": "Unit 1"}),
            "order": 1000,
            "lessons": lessons,
        }] if lessons else []
        level_doc = {
            "schemaVersion": "1.0.0",
            "documentType": "level",
            "id": level_id,
            "courseId": course_id,
            "title": localized(raw_level.get("title")),
            "description": localized(raw_level.get("description")),
            "status": "draft",
            "version": 1,
            "units": units,
            "assessments": assessments,
            "liveSessions": [],
            "provenance": {
                "sourceRepository": SOURCE_REPOSITORY,
                "sourceBranch": SOURCE_BRANCH,
                "sourceCommit": SOURCE_COMMIT,
                "sourceFile": str(source_path.relative_to(ROOT / "content")),
                "license": "unknown",
                "reviewStatus": "needs_review",
            },
            "updatedAt": IMPORT_TIMESTAMP,
        }
        level_documents.append(level_doc)
        levels.append({
            "id": level_id,
            "path": f"levels/{level_id}.json",
            "title": localized(raw_level.get("title")),
            "order": (level_index + 1) * 1000,
            "status": "draft",
            "reviewStatus": "needs_review",
            "version": 1,
        })

    course_doc = {
        "schemaVersion": "1.0.0",
        "documentType": "course",
        "id": course_id,
        "slug": re.sub(r"[^a-z0-9-]+", "-", course_id.lower()).strip("-"),
        "title": localized(source.get("title")),
        "description": localized(source.get("description")),
        "academic": {
            "stage": "professional",
            "gradeOrYear": None,
            "subjectId": course_id,
            "specialtyId": None,
            "qualificationLevel": None,
            "jurisdiction": None,
        },
        "delivery": {"mode": "self_paced", "liveProvider": None},
        "status": "draft",
        "visibility": "private",
        "language": "ar",
        "supportedLanguages": ["ar", "en"],
        "levelRefs": levels,
        "assessments": course_assessments,
        "instructorIds": [],
        "mediaPolicy": {"streamingOnly": True, "allowDownload": False, "watermark": True},
        "contentVersion": 1,
        "createdAt": "2026-12-05T00:00:00Z",
        "updatedAt": "2026-12-05T00:00:00Z",
        "provenance": {
            "sourceRepository": SOURCE_REPOSITORY,
            "sourceBranch": SOURCE_BRANCH,
            "sourceCommit": SOURCE_COMMIT,
            "sourceFile": str(source_path.relative_to(ROOT / "content")),
            "license": "unknown",
            "reviewStatus": "needs_review",
        },
    }
    return course_doc, level_documents


def main() -> int:
    parser = argparse.ArgumentParser()
    parser.add_argument("--source-dir", type=Path, default=DEFAULT_SOURCE)
    parser.add_argument("--output-root", type=Path, default=DEFAULT_OUTPUT)
    parser.add_argument("--catalog-output", type=Path, default=DEFAULT_CATALOG)
    parser.add_argument("--check-only", action="store_true")
    parser.add_argument(
        "--overwrite",
        action="store_true",
        help="Replace existing split documents. Without this flag, existing authored files are preserved.",
    )
    args = parser.parse_args()

    metadata_path = ROOT / "content/catalog/courses.json"
    metadata = json.loads(metadata_path.read_text(encoding="utf-8"))
    files = sorted(args.source_dir.glob("*.json"))
    if not files:
        raise SystemExit(f"No imported course JSON files found in {args.source_dir}")

    course_entries = []
    total_levels = total_lessons = total_assessments = 0
    seen_ids: set[str] = set()
    converted: list[tuple[Path, dict[str, Any]]] = []
    for source_path in files:
        source = json.loads(source_path.read_text(encoding="utf-8"))
        course_doc, levels = convert_course(source, source_path)
        course_id = course_doc["id"]
        if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}", course_id):
            raise SystemExit(f"Unsafe course id: {course_id}")
        if course_id in seen_ids:
            raise SystemExit(f"Duplicate course id: {course_id}")
        seen_ids.add(course_id)
        total_levels += len(levels)
        total_lessons += sum(len(unit["lessons"]) for level in levels for unit in level["units"])
        total_assessments += len(course_doc.get("assessments", []))
        total_assessments += sum(len(level["assessments"]) for level in levels)
        course_dir = args.output_root / course_id
        converted.append((course_dir / "course.json", course_doc))
        seen_level_ids: set[str] = set()
        for level_doc in levels:
            level_id = level_doc["id"]
            if not re.fullmatch(r"[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}", level_id):
                raise SystemExit(f"Unsafe level id in {course_id}: {level_id}")
            if level_id in seen_level_ids:
                raise SystemExit(f"Duplicate level id in {course_id}: {level_id}")
            seen_level_ids.add(level_id)
            converted.append((course_dir / "levels" / f"{level_id}.json", level_doc))
        course_entries.append({
            "id": course_id,
            "academyId": "programming",
            "title": course_doc["title"],
            "description": course_doc["description"],
            "path": f"academies/programming/courses/{course_id}/course.json",
            "status": "draft",
            "visibility": "private",
            "stage": course_doc["academic"]["stage"],
            "reviewStatus": "needs_review",
        })

    existing = json.loads(args.catalog_output.read_text(encoding="utf-8")) if args.catalog_output.exists() else {
        "schemaVersion": "1.0.0",
        "documentType": "course_catalog",
        "academies": [],
        "courses": [],
    }
    academies = {item["id"]: item for item in existing.get("academies", [])}
    academies["programming"] = {
        "id": "programming",
        "title": {"ar": "أكاديمية البرمجة والتقنية", "en": "Programming & Technology"},
        "stage": "professional",
        "registrationMode": "approval",
    }
    existing["academies"] = list(academies.values())
    previous_programming = {
        item.get("id"): item
        for item in existing.get("courses", [])
        if item.get("academyId") == "programming"
    }
    merged_programming = []
    for item in course_entries:
        previous = previous_programming.get(item["id"], {})
        # The catalog is a curated presentation contract. Preserve editorial
        # titles/descriptions and publication state when regenerating file paths.
        for preserved_field in ("title", "description", "status", "visibility", "stage", "reviewStatus"):
            if preserved_field in previous:
                item[preserved_field] = previous[preserved_field]
        merged_programming.append(item)
    existing_course_list = existing.get("courses", [])
    previous_programming_order = {
        item.get("id"): index
        for index, item in enumerate(existing_course_list)
        if item.get("academyId") == "programming"
    }
    # Keep the existing catalog order stable; source filename sorting must not
    # silently reshuffle learner-facing course cards during an import.
    merged_programming.sort(
        key=lambda item: previous_programming_order.get(
            item["id"], len(previous_programming_order)
        )
    )
    existing["courses"] = [
        item for item in existing_course_list
        if item.get("academyId") != "programming"
    ] + merged_programming

    # Parse every generated document before writing anything.
    for _, document in converted:
        json.loads(json.dumps(document, ensure_ascii=False))
    json.loads(json.dumps(existing, ensure_ascii=False))

    print(
        f"Validated {len(files)} courses, {total_levels} levels, "
        f"{total_lessons} lessons, {total_assessments} assessments; "
        f"{len(converted)} split documents."
    )
    if args.check_only:
        return 0

    written = 0
    preserved = 0
    for path, document in converted:
        if path.exists() and not args.overwrite:
            preserved += 1
            continue
        path.parent.mkdir(parents=True, exist_ok=True)
        path.write_text(json.dumps(document, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
        written += 1
    args.catalog_output.parent.mkdir(parents=True, exist_ok=True)
    args.catalog_output.write_text(json.dumps(existing, ensure_ascii=False, indent=2) + "\n", encoding="utf-8")
    print(
        f"Wrote {written} split documents and preserved {preserved} existing documents "
        f"under {args.output_root}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
