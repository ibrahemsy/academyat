#!/usr/bin/env python3
"""
Academiyat Phase-1 Global Curriculum Audit
- Detects structural gaps, thin content, missing assessments
- Produces JSON + Markdown reports
- Does not modify course content; read-only analysis
"""
from __future__ import annotations

import json
import os
import sys
from datetime import datetime, timezone
from pathlib import Path
from typing import Any

MIN_CONTENT_CHARS = 80
MIN_OBJECTIVES = 1
EXPECTED_LEVELS = 5


def load_json(path: Path) -> Any:
    with path.open(encoding="utf-8") as f:
        return json.load(f)


def content_len(lesson: dict) -> int:
    content = lesson.get("content") or {}
    if isinstance(content, dict):
        return max(len((content.get("ar") or "")), len((content.get("en") or "")))
    return len(str(content))


def has_assessment(lesson: dict) -> bool:
    a = lesson.get("assessment")
    if not a:
        return False
    qs = a.get("questions") or []
    return len(qs) >= 1


def has_objectives(lesson: dict) -> bool:
    objs = lesson.get("learningObjectives") or lesson.get("objectives") or []
    return len(objs) >= MIN_OBJECTIVES


def audit_course(course: dict, source_path: str) -> dict:
    levels = course.get("levels") or []
    lessons_total = 0
    gaps: list[dict] = []
    thin = 0
    missing_assessment = 0
    missing_objectives = 0
    missing_duration = 0

    for level in levels:
        for lesson in level.get("lessons") or []:
            lessons_total += 1
            lid = lesson.get("id", "?")
            clen = content_len(lesson)
            if clen < MIN_CONTENT_CHARS:
                thin += 1
                gaps.append({"lessonId": lid, "issue": f"thin_content({clen})", "severity": "high"})
            if not has_assessment(lesson):
                missing_assessment += 1
                gaps.append({"lessonId": lid, "issue": "missing_assessment", "severity": "high"})
            if not has_objectives(lesson):
                missing_objectives += 1
                gaps.append({"lessonId": lid, "issue": "missing_objectives", "severity": "medium"})
            if not lesson.get("durationMinutes"):
                missing_duration += 1
                gaps.append({"lessonId": lid, "issue": "missing_duration", "severity": "low"})

    level_count = len(levels)
    checks = {
        "hasFiveLevels": level_count >= EXPECTED_LEVELS,
        "levelCount": level_count,
        "lessonCount": lessons_total,
        "thinContentCount": thin,
        "missingAssessmentCount": missing_assessment,
        "missingObjectivesCount": missing_objectives,
        "missingDurationCount": missing_duration,
        "bilingualTitles": bool(
            isinstance(course.get("title"), dict)
            and course["title"].get("ar")
            and course["title"].get("en")
        ),
        "sourceDocumented": bool(course.get("source") or course.get("id")),
    }

    score = 100.0
    if not checks["hasFiveLevels"]:
        score -= 15
    if lessons_total == 0:
        score -= 40
    if lessons_total:
        score -= min(30, (thin / lessons_total) * 40)
        score -= min(25, (missing_assessment / lessons_total) * 35)
        score -= min(15, (missing_objectives / lessons_total) * 20)
    score = max(0, round(score, 1))

    if score >= 85 and thin == 0 and missing_assessment == 0:
        status = "ready_for_review"
    elif score >= 60:
        status = "partial"
    else:
        status = "incomplete"

    return {
        "courseId": course.get("id"),
        "title": course.get("title"),
        "sourcePath": source_path,
        "generatedAt": datetime.now(timezone.utc).isoformat(),
        "checks": checks,
        "gapsSample": gaps[:40],
        "gapsTotal": len(gaps),
        "overallScore": score,
        "status": status,
    }


def main() -> int:
    root = Path(os.environ.get("CURRICULUM_ROOT", "content/catalog/imported/develop-unified-curriculum"))
    if not root.exists():
        root = Path("/home/workdir/artifacts/curriculum/courses")
        if not root.exists():
            print(f"Root not found: {root}", file=sys.stderr)
            return 1

    reports_dir = Path(os.environ.get("REPORTS_DIR", "content/reports/phase1"))
    reports_dir.mkdir(parents=True, exist_ok=True)

    results = []
    for path in sorted(root.rglob("*.json")):
        if path.name in ("index.json", "SOURCE_MANIFEST.json", "courses.json"):
            continue
        try:
            data = load_json(path)
        except Exception as e:
            results.append({"courseId": path.stem, "error": str(e), "status": "error"})
            continue
        if not isinstance(data, dict) or "levels" not in data:
            continue
        results.append(audit_course(data, str(path)))

    summary = {
        "generatedAt": datetime.now(timezone.utc).isoformat(),
        "coursesAudited": len(results),
        "byStatus": {},
        "averageScore": 0.0,
        "courses": results,
    }
    scores = [r["overallScore"] for r in results if "overallScore" in r]
    if scores:
        summary["averageScore"] = round(sum(scores) / len(scores), 1)
    for r in results:
        st = r.get("status", "error")
        summary["byStatus"][st] = summary["byStatus"].get(st, 0) + 1

    out_json = reports_dir / "completeness-report.json"
    with out_json.open("w", encoding="utf-8") as f:
        json.dump(summary, f, ensure_ascii=False, indent=2)

    lines = [
        "# تقرير اكتمال المناهج — المرحلة 1",
        "",
        f"- التاريخ: {summary['generatedAt']}",
        f"- عدد المناهج المدققة: {summary['coursesAudited']}",
        f"- متوسط الدرجة: {summary['averageScore']}",
        f"- حسب الحالة: {summary['byStatus']}",
        "",
        "## تفاصيل",
        "",
        "| المنهج | الدروس | محتوى رقيق | بلا اختبار | الدرجة | الحالة |",
        "|---|---:|---:|---:|---:---|---|" ,
    ]
    for r in sorted(results, key=lambda x: x.get("overallScore", 0)):
        if "checks" not in r:
            continue
        c = r["checks"]
        title = r.get("title") or {}
        name = title.get("ar") or title.get("en") or r.get("courseId")
        lines.append(
            f"| {name} | {c.get('lessonCount', 0)} | {c.get('thinContentCount', 0)} | "
            f"{c.get('missingAssessmentCount', 0)} | {r.get('overallScore')} | {r.get('status')} |"
        )

    lines.extend([
        "",
        "## ملاحظات",
        "",
        "- المحتوى الرقيق = أقل من 80 حرفاً في النص العربي أو الإنجليزي.",
        "- كل الدروس المستوردة تبقى `draft` حتى المراجعة البشرية وتوثيق الحقوق.",
        "- هذا التقرير آلي ولا يغني عن المراجعة العلمية.",
        "",
    ])
    out_md = reports_dir / "completeness-report.md"
    out_md.write_text("\n".join(lines), encoding="utf-8")
    print(f"Wrote {out_json} and {out_md}")
    print(json.dumps({k: summary[k] for k in ("coursesAudited", "averageScore", "byStatus")}, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
