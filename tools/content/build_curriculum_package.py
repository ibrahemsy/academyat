#!/usr/bin/env python3
"""Build a safe Academiyat curriculum ZIP from an editable course folder.

The tool uses only the Python standard library. It does not generate or translate
lesson content. Every generated document starts as a private draft requiring review.
"""
from __future__ import annotations

import argparse
import hashlib
import json
import mimetypes
import re
import struct
import sys
import zlib
from datetime import datetime, timezone
from pathlib import Path, PurePosixPath
from typing import Any
from zipfile import ZIP_DEFLATED, ZipFile, ZipInfo

SAFE_ID = re.compile(r"^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$")
MAX_ASSET_BYTES = 128 * 1024 * 1024
MAX_ARCHIVE_BYTES = 128 * 1024 * 1024
MAX_EXPANDED_BYTES = 512 * 1024 * 1024
MAX_ENTRIES = 2_000
MAX_JSON_BYTES = 8 * 1024 * 1024

SUPPORTED = {
    ".png": ("image/png", "image"),
    ".jpg": ("image/jpeg", "image"),
    ".jpeg": ("image/jpeg", "image"),
    ".webp": ("image/webp", "image"),
    ".gif": ("image/gif", "image"),
    ".mp3": ("audio/mpeg", "audio"),
    ".wav": ("audio/wav", "audio"),
    ".ogg": ("audio/ogg", "audio"),
    ".mp4": ("video/mp4", "video"),
    ".webm": ("video/webm", "video"),
    ".pdf": ("application/pdf", "pdf"),
    ".txt": ("text/plain", "transcript"),
    ".srt": ("text/plain", "transcript"),
    ".vtt": ("text/vtt", "subtitle"),
    ".csv": ("text/csv", "spreadsheet"),
    ".docx": ("application/vnd.openxmlformats-officedocument.wordprocessingml.document", "document"),
    ".xlsx": ("application/vnd.openxmlformats-officedocument.spreadsheetml.sheet", "spreadsheet"),
    ".pptx": ("application/vnd.openxmlformats-officedocument.presentationml.presentation", "document"),
}
RIGHTS = {
    "unknown", "owned", "licensed", "public_domain",
    "creative_commons", "permission_required", "rejected",
}


def _read_json(path: Path) -> dict[str, Any]:
    try:
        value = json.loads(path.read_text(encoding="utf-8"))
    except (OSError, json.JSONDecodeError) as exc:
        raise ValueError(f"{path}: {exc}") from exc
    if not isinstance(value, dict):
        raise ValueError(f"{path}: the JSON root must be an object")
    return value


def _write_json(path: Path, value: Any) -> None:
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_text(
        json.dumps(value, ensure_ascii=False, indent=2) + "\n",
        encoding="utf-8",
    )


def _safe_files(directory: Path) -> list[Path]:
    if not directory.exists():
        return []
    root = directory.resolve()
    result: list[Path] = []
    for path in sorted(directory.rglob("*")):
        if path.is_symlink():
            raise ValueError(f"Symbolic links are not allowed in a curriculum package: {path}")
        if path.is_file():
            resolved = path.resolve()
            if root not in resolved.parents:
                raise ValueError(f"File escapes package directory: {path}")
            result.append(path)
    return result


def _png_1x1_rgba() -> bytes:
    def chunk(kind: bytes, data: bytes) -> bytes:
        payload = kind + data
        return struct.pack(">I", len(data)) + payload + struct.pack(">I", zlib.crc32(payload) & 0xFFFFFFFF)

    return (
        b"\x89PNG\r\n\x1a\n"
        + chunk(b"IHDR", struct.pack(">IIBBBBB", 1, 1, 8, 6, 0, 0, 0))
        + chunk(b"IDAT", zlib.compress(b"\x00\xff\xff\xff\x00"))
        + chunk(b"IEND", b"")
    )


def create_template(destination: Path, course_id: str) -> None:
    if not SAFE_ID.fullmatch(course_id):
        raise ValueError("course ID must use 1–80 letters, digits, underscores or hyphens")
    destination.mkdir(parents=True, exist_ok=True)
    course = {
        "schemaVersion": "1.0.0",
        "documentType": "course",
        "id": course_id,
        "slug": course_id.replace("_", "-"),
        "title": {"ar": "اسم المنهج", "en": "Curriculum title"},
        "description": {"ar": "وصف مختصر للمنهج", "en": "Short curriculum description"},
        "academic": {
            "stage": "professional",
            "gradeOrYear": None,
            "subjectId": "subject-example",
            "specialtyId": None,
            "qualificationLevel": None,
            "jurisdiction": None,
        },
        "delivery": {"mode": "self_paced", "liveProvider": None},
        "status": "draft",
        "visibility": "private",
        "language": "ar",
        "supportedLanguages": ["ar", "en"],
        "levelRefs": [],
        "assessments": [],
        "instructorIds": [],
        "mediaPolicy": {"streamingOnly": True, "allowDownload": False, "watermark": True},
        "contentVersion": 1,
        "provenance": {"license": "unknown", "reviewStatus": "needs_review"},
    }
    level_id = "level-1"
    level = {
        "schemaVersion": "1.0.0",
        "documentType": "level",
        "id": level_id,
        "courseId": course_id,
        "title": {"ar": "المستوى الأول", "en": "Level 1"},
        "description": {"ar": "وصف المستوى", "en": "Level description"},
        "status": "draft",
        "version": 1,
        "units": [{
            "id": "unit-1",
            "title": {"ar": "الوحدة الأولى", "en": "Unit 1"},
            "order": 1000,
            "lessons": [{
                "id": "lesson-1",
                "title": {"ar": "الدرس الأول", "en": "Lesson 1"},
                "order": 1000,
                "status": "draft",
                "reviewStatus": "needs_review",
                "estimatedMinutes": 20,
                "content": {
                    "blocks": [{
                        "id": "block-1",
                        "type": "text",
                        "text": {
                            "ar": "اكتب محتوى الدرس هنا، مع الشرح والأمثلة والأنشطة.",
                            "en": "Write the lesson explanation, examples and activities here.",
                        },
                    }]
                },
                "media": {"videos": [], "pdfs": []},
                "assessmentRefs": [],
                "prerequisites": [],
                "contentVersion": 1,
            }],
        }],
        "assessments": [],
        "liveSessions": [],
        "provenance": {"license": "unknown", "reviewStatus": "needs_review"},
    }
    (destination / "levels").mkdir(parents=True, exist_ok=True)
    _write_json(destination / "course.json", course)
    _write_json(destination / "levels" / f"{level_id}.json", level)
    asset_path = destination / "assets" / "images" / "sample.png"
    asset_path.parent.mkdir(parents=True, exist_ok=True)
    asset_path.write_bytes(_png_1x1_rgba())
    _write_json(destination / "media" / "asset-rights.json", {
        "assets": {
            "assets/images/sample.png": {
                "status": "unknown",
                "licenseId": None,
                "attribution": None,
            }
        }
    })
    (destination / "README_AR.txt").write_text(
        "قالب أولي لحزمة منهج MY ACADEMY.\n\n"
        "1) عدّل course.json وملفات levels/*.json.\n"
        "2) أضف صوراً وصوتاً وفيديو وملفات تعليمية داخل assets/.\n"
        "3) عدّل media/asset-rights.json لكل أصل. اترك unknown فقط إلى أن تتحقق من الحقوق.\n"
        "4) شغّل build_curriculum_package.py --source هذا_المجلد --output curriculum.zip.\n"
        "5) استخدم media/asset-map.json الناتج لربط assetId داخل كتل الدروس.\n"
        "6) ارفع ZIP في إدارة الأكاديمية، افحص الملفات، راجع الحقوق، ثم اعتمد واستورد.\n",
        encoding="utf-8",
    )


def _asset_id(relative_path: str) -> str:
    digest = hashlib.sha256(relative_path.encode("utf-8")).hexdigest()[:24]
    return f"asset-{digest}"


def _collect_asset_references(value: Any, found: set[str]) -> None:
    if isinstance(value, dict):
        for key, child in value.items():
            if key in {
                "assetId", "imageAssetId", "audioAssetId", "videoAssetId",
                "workbookAssetId", "referenceAssetId", "expectedResultAssetId",
            } and isinstance(child, str):
                found.add(child)
            elif key == "assetIds" and isinstance(child, list):
                found.update(item for item in child if isinstance(item, str))
            else:
                _collect_asset_references(child, found)
    elif isinstance(value, list):
        for child in value:
            _collect_asset_references(child, found)


def _validate_documents(course: dict[str, Any], levels: list[dict[str, Any]]) -> None:
    course_id = course.get("id")
    if not isinstance(course_id, str) or not SAFE_ID.fullmatch(course_id):
        raise ValueError("course.json has an invalid course id")
    if course.get("documentType") != "course":
        raise ValueError("course.json documentType must be 'course'")
    academic = course.get("academic")
    delivery = course.get("delivery")
    if not isinstance(academic, dict) or academic.get("stage") not in {"basic", "secondary", "university", "professional"}:
        raise ValueError("course.json academic.stage is invalid")
    if not isinstance(academic.get("subjectId"), str) or not academic["subjectId"].strip():
        raise ValueError("course.json academic.subjectId is required")
    if not isinstance(delivery, dict) or delivery.get("mode") not in {"self_paced", "instructor_led", "blended", "live_online"}:
        raise ValueError("course.json delivery.mode is invalid")
    title = course.get("title")
    if not isinstance(title, dict) or not any(isinstance(v, str) and v.strip() for v in title.values()):
        raise ValueError("course.json requires a localized title")

    seen_levels: set[str] = set()
    references: list[dict[str, Any]] = []
    for index, level in enumerate(levels, start=1):
        level_id = level.get("id")
        if not isinstance(level_id, str) or not SAFE_ID.fullmatch(level_id) or level_id in seen_levels:
            raise ValueError(f"level document has an invalid or duplicate id: {level_id}")
        seen_levels.add(level_id)
        if level.get("documentType") != "level" or level.get("courseId") != course_id:
            raise ValueError(f"level {level_id} must belong to course {course_id}")
        units = level.get("units")
        if not isinstance(units, list):
            raise ValueError(f"level {level_id} units must be an array")
        unit_ids: set[str] = set()
        lesson_ids: set[str] = set()
        for unit in units:
            if not isinstance(unit, dict):
                raise ValueError(f"level {level_id} contains a malformed unit")
            unit_id = unit.get("id")
            if not isinstance(unit_id, str) or not SAFE_ID.fullmatch(unit_id) or unit_id in unit_ids:
                raise ValueError(f"level {level_id} has an invalid or duplicate unit id")
            unit_ids.add(unit_id)
            lessons = unit.get("lessons")
            if not isinstance(lessons, list):
                raise ValueError(f"unit {unit_id} lessons must be an array")
            for lesson in lessons:
                if not isinstance(lesson, dict):
                    raise ValueError(f"unit {unit_id} contains a malformed lesson")
                lesson_id = lesson.get("id")
                if not isinstance(lesson_id, str) or not SAFE_ID.fullmatch(lesson_id) or lesson_id in lesson_ids:
                    raise ValueError(f"level {level_id} has an invalid or duplicate lesson id")
                lesson_ids.add(lesson_id)
                content = lesson.get("content")
                if not isinstance(content, dict) or not isinstance(content.get("blocks"), list):
                    raise ValueError(f"lesson {lesson_id} requires content.blocks array")
        raw_order = level.get("order")
        order = raw_order if isinstance(raw_order, int) and not isinstance(raw_order, bool) and raw_order > 0 else index * 1000
        references.append({
            "id": level_id,
            "path": f"levels/{level_id}.json",
            "title": level.get("title", {}),
            "order": order,
            "status": "draft",
            "reviewStatus": "needs_review",
            "version": 1,
        })
    if not levels:
        raise ValueError("the course must contain at least one level")
    course["levelRefs"] = references
    course["status"] = "draft"
    course["visibility"] = "private"
    provenance = course.get("provenance")
    if not isinstance(provenance, dict):
        provenance = {}
        course["provenance"] = provenance
    provenance["reviewStatus"] = "needs_review"
    provenance.setdefault("license", "unknown")


def _load_rights(source: Path) -> dict[str, dict[str, Any]]:
    path = source / "media" / "asset-rights.json"
    if not path.exists():
        return {}
    document = _read_json(path)
    assets = document.get("assets", {})
    if not isinstance(assets, dict):
        raise ValueError("media/asset-rights.json assets must be an object")
    result: dict[str, dict[str, Any]] = {}
    for relative, rights in assets.items():
        if not isinstance(relative, str) or not isinstance(rights, dict):
            raise ValueError("asset rights entries must map paths to objects")
        status = rights.get("status", "unknown")
        if status not in RIGHTS:
            raise ValueError(f"unsupported rights status for {relative}: {status}")
        license_id = rights.get("licenseId")
        attribution = rights.get("attribution")
        if license_id is not None and not isinstance(license_id, str):
            raise ValueError(f"licenseId must be text or null for {relative}")
        if attribution is not None and not isinstance(attribution, str):
            raise ValueError(f"attribution must be text or null for {relative}")
        result[relative.replace("\\", "/")] = {
            "status": status,
            "licenseId": license_id,
            "attribution": attribution,
        }
    return result


def build_package(source: Path, output: Path, package_id: str | None = None) -> dict[str, Any]:
    source = source.resolve()
    if not source.is_dir():
        raise ValueError(f"source directory does not exist: {source}")
    course_file = source / "course.json"
    if not course_file.is_file() or course_file.is_symlink():
        raise ValueError("source directory must contain course.json")

    course = _read_json(course_file)
    course_id = course.get("id")
    if not isinstance(course_id, str) or not SAFE_ID.fullmatch(course_id):
        raise ValueError("course.json has an invalid course id")

    level_files = _safe_files(source / "levels")
    level_files = [path for path in level_files if path.suffix.lower() == ".json"]
    levels = [_read_json(path) for path in level_files]
    _validate_documents(course, levels)

    if package_id is None:
        package_id = f"pkg-{course_id[:60]}"
    if not SAFE_ID.fullmatch(package_id):
        raise ValueError("package id must use 1–80 letters, digits, underscores or hyphens")

    concepts_dir = source / "concepts"
    concept_files = _safe_files(concepts_dir)
    concept_files = [path for path in concept_files if path.suffix.lower() == ".json"]
    concept_paths: list[str] = []
    concept_documents: list[tuple[str, bytes]] = []
    for concept_file in concept_files:
        if not SAFE_ID.fullmatch(concept_file.stem):
            raise ValueError(f"concept file has an unsafe id: {concept_file.name}")
        document = _read_json(concept_file)
        concept_paths.append(f"concepts/{concept_file.stem}.json")
        concept_documents.append((concept_paths[-1], json.dumps(document, ensure_ascii=False, indent=2).encode("utf-8")))

    rights_by_path = _load_rights(source)
    asset_files = _safe_files(source / "assets")
    if not asset_files:
        raise ValueError("add at least one media file under assets/; the import manifest must not be empty")

    assets_manifest: list[dict[str, Any]] = []
    archive_files: list[tuple[str, bytes, bool]] = []
    asset_map: dict[str, str] = {}
    references: set[str] = set()
    _collect_asset_references(course, references)
    for level in levels:
        _collect_asset_references(level, references)
    for _, concept_bytes in concept_documents:
        _collect_asset_references(json.loads(concept_bytes.decode("utf-8")), references)

    seen_ids: set[str] = set()
    for path in asset_files:
        relative = path.relative_to(source).as_posix()
        extension = path.suffix.lower()
        if extension not in SUPPORTED:
            raise ValueError(f"unsupported asset extension: {relative}")
        mime_type, kind = SUPPORTED[extension]
        size = path.stat().st_size
        if len(path.name) > 255:
            raise ValueError(f"asset file name exceeds 255 characters: {relative}")
        if size <= 0 or size > MAX_ASSET_BYTES:
            raise ValueError(f"asset size must be between 1 byte and 128 MiB: {relative}")
        raw = path.read_bytes()
        asset_id = _asset_id(relative)
        if asset_id in seen_ids:
            raise ValueError(f"duplicate generated asset id: {relative}")
        seen_ids.add(asset_id)
        asset_map[relative] = asset_id
        rights = rights_by_path.get(relative, {"status": "unknown", "licenseId": None, "attribution": None})
        assets_manifest.append({
            "assetId": asset_id,
            "kind": kind,
            "relativePath": relative,
            "fileName": path.name,
            "mimeType": mime_type,
            "sizeBytes": size,
            "sha256": hashlib.sha256(raw).hexdigest(),
            "source": {
                "provider": "zip_import",
                "externalObjectId": None,
                "externalFileName": path.name,
            },
            "rights": rights,
        })
        archive_files.append((relative, raw, extension in {".jpg", ".jpeg", ".png", ".webp", ".gif", ".mp3", ".wav", ".ogg", ".mp4", ".webm", ".pdf"}))

    undeclared = references - seen_ids
    if undeclared:
        raise ValueError("lesson or concept references undeclared asset IDs: " + ", ".join(sorted(undeclared)))

    unknown_rights_paths = sorted(
        item["relativePath"] for item in assets_manifest
        if item["rights"]["status"] in {"unknown", "permission_required"}
    )
    if unknown_rights_paths:
        print(
            f"NOTICE: {len(unknown_rights_paths)} asset(s) require a rights review before approval.",
            file=sys.stderr,
        )

    level_payloads: list[tuple[str, bytes]] = []
    level_ids: list[str] = []
    for level in levels:
        level_id = level["id"]
        level_ids.append(level_id)
        payload = json.dumps(level, ensure_ascii=False, indent=2).encode("utf-8")
        level_payloads.append((f"courses/{course_id}/levels/{level_id}.json", payload))

    course_payload = json.dumps(course, ensure_ascii=False, indent=2).encode("utf-8")
    if len(course_payload) > MAX_JSON_BYTES:
        raise ValueError("course.json exceeds the 8 MiB import limit")
    for level_path, payload in level_payloads:
        if len(payload) > MAX_JSON_BYTES:
            raise ValueError(f"level document exceeds the 8 MiB import limit: {level_path}")
    for concept_path, payload in concept_documents:
        if len(payload) > MAX_JSON_BYTES:
            raise ValueError(f"concept library exceeds the 8 MiB import limit: {concept_path}")
    package = {
        "schemaVersion": "1.0.0",
        "format": "academiyat-content-package",
        "packageId": package_id,
        "title": course.get("title", {}),
        "coursePath": f"courses/{course_id}/course.json",
        "levelPaths": [path for path, _ in level_payloads],
        "conceptLibraryPaths": concept_paths,
        "mediaManifestPath": "media/manifest.json",
        "assetsRoot": "assets",
        "source": {"provider": "zip_import", "label": source.name, "createdBy": None},
        "createdAt": datetime.now(timezone.utc).isoformat().replace("+00:00", "Z"),
    }
    manifest = {
        "schemaVersion": "1.0.0",
        "importId": package_id,
        "format": "academiyat-media-bundle",
        "source": {"provider": "zip_import", "label": source.name, "importedBy": None},
        "assets": assets_manifest,
    }

    archive_files.extend([
        ("package.json", json.dumps(package, ensure_ascii=False, indent=2).encode("utf-8"), False),
        (f"courses/{course_id}/course.json", course_payload, False),
        ("media/manifest.json", json.dumps(manifest, ensure_ascii=False, indent=2).encode("utf-8"), False),
        ("media/asset-map.json", json.dumps(asset_map, ensure_ascii=False, indent=2).encode("utf-8"), False),
    ])
    archive_files.extend((name, data, False) for name, data in level_payloads)
    archive_files.extend((name, data, False) for name, data in concept_documents)
    archive_files.sort(key=lambda item: item[0])
    if len(archive_files) > MAX_ENTRIES:
        raise ValueError(f"package contains more than {MAX_ENTRIES} entries")
    expanded_bytes = sum(len(data) for _, data, _ in archive_files)
    if expanded_bytes > MAX_EXPANDED_BYTES:
        raise ValueError("uncompressed package content exceeds 512 MiB")

    output.parent.mkdir(parents=True, exist_ok=True)
    with ZipFile(output, "w", compression=ZIP_DEFLATED, compresslevel=6) as archive:
        for name, data, store in archive_files:
            info = ZipInfo(name)
            info.date_time = (2026, 1, 1, 0, 0, 0)
            info.compress_type = 0 if store else ZIP_DEFLATED
            info.external_attr = 0o100644 << 16
            archive.writestr(info, data)

    size = output.stat().st_size
    if size > MAX_ARCHIVE_BYTES:
        output.unlink(missing_ok=True)
        raise ValueError("built ZIP exceeds the 128 MiB upload limit")

    asset_map_path = source / "media" / "asset-map.json"
    _write_json(asset_map_path, asset_map)
    return {
        "packageId": package_id,
        "courseId": course_id,
        "levels": len(levels),
        "conceptLibraries": len(concept_paths),
        "assets": len(assets_manifest),
        "zipBytes": size,
        "output": str(output),
        "assetMap": str(asset_map_path),
        "rightsReviewRequired": unknown_rights_paths,
    }


def main() -> int:
    parser = argparse.ArgumentParser(description="Create an Academiyat curriculum ZIP package.")
    parser.add_argument("--init", type=Path, help="create an editable starter curriculum folder")
    parser.add_argument("--course-id", default="sample-course", help="course id used with --init")
    parser.add_argument("--source", type=Path, help="folder containing course.json, levels/, assets/")
    parser.add_argument("--output", type=Path, help="destination ZIP file")
    parser.add_argument("--package-id", help="optional package id")
    args = parser.parse_args()

    try:
        if args.init:
            create_template(args.init, args.course_id)
            print(f"Template created: {args.init}")
            print("Edit the course, level, media and rights files, then run the build command.")
            return 0
        if args.source is None or args.output is None:
            parser.error("use --init DIR or provide both --source DIR and --output FILE")
        result = build_package(args.source, args.output, args.package_id)
        print(json.dumps(result, ensure_ascii=False, indent=2))
        return 0
    except (OSError, ValueError, KeyError) as exc:
        print(f"ERROR: {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    raise SystemExit(main())
