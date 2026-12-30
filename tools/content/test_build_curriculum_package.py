import hashlib
import json
import tempfile
import unittest
from pathlib import Path
from zipfile import ZipFile

from build_curriculum_package import build_package, create_template


class CurriculumPackageBuilderTests(unittest.TestCase):
    def test_template_builds_a_valid_zip_and_asset_map(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            output = root / "curriculum.zip"
            create_template(source, "sample-course")

            result = build_package(source, output)

            self.assertTrue(output.is_file())
            self.assertEqual(result["courseId"], "sample-course")
            self.assertEqual(result["levels"], 1)
            self.assertEqual(result["assets"], 1)
            self.assertEqual(result["rightsReviewRequired"], ["assets/images/sample.png"])
            self.assertTrue(Path(result["assetMap"]).is_file())

            with ZipFile(output) as archive:
                names = set(archive.namelist())
                self.assertIn("package.json", names)
                self.assertIn("courses/sample-course/course.json", names)
                self.assertIn("courses/sample-course/levels/level-1.json", names)
                self.assertIn("media/manifest.json", names)
                self.assertIn("assets/images/sample.png", names)

                package = json.loads(archive.read("package.json"))
                manifest = json.loads(archive.read("media/manifest.json"))
                asset = manifest["assets"][0]
                self.assertEqual(package["format"], "academiyat-content-package")
                self.assertEqual(asset["relativePath"], "assets/images/sample.png")
                self.assertEqual(asset["sha256"], hashlib.sha256(
                    archive.read("assets/images/sample.png")).hexdigest())
                self.assertEqual(asset["rights"]["status"], "unknown")

    def test_asset_ids_are_stable_for_same_relative_path(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            create_template(source, "sample-course")
            first = build_package(source, root / "first.zip")
            first_map = json.loads(Path(first["assetMap"]).read_text(encoding="utf-8"))

            second = build_package(source, root / "second.zip")
            second_map = json.loads(Path(second["assetMap"]).read_text(encoding="utf-8"))

            self.assertEqual(first_map, second_map)

    def test_rights_file_is_applied_to_asset_manifest(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            create_template(source, "sample-course")
            rights_file = source / "media" / "asset-rights.json"
            rights_file.write_text(json.dumps({
                "assets": {
                    "assets/images/sample.png": {
                        "status": "owned",
                        "licenseId": "academy-owned",
                        "attribution": "MY ACADEMY",
                    }
                }
            }), encoding="utf-8")

            output = root / "curriculum.zip"
            build_package(source, output)
            with ZipFile(output) as archive:
                manifest = json.loads(archive.read("media/manifest.json"))
            rights = manifest["assets"][0]["rights"]
            self.assertEqual(rights["status"], "owned")
            self.assertEqual(rights["licenseId"], "academy-owned")
            self.assertEqual(rights["attribution"], "MY ACADEMY")

    def test_builder_rejects_undeclared_asset_reference(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            create_template(source, "sample-course")
            level_file = source / "levels" / "level-1.json"
            level = json.loads(level_file.read_text(encoding="utf-8"))
            level["units"][0]["lessons"][0]["content"]["blocks"].append({
                "id": "image-block",
                "type": "image",
                "assetId": "asset-does-not-exist",
            })
            level_file.write_text(json.dumps(level), encoding="utf-8")

            with self.assertRaisesRegex(ValueError, "undeclared asset IDs"):
                build_package(source, root / "curriculum.zip")

    def test_builder_rejects_missing_media_files(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            create_template(source, "sample-course")
            (source / "assets" / "images" / "sample.png").unlink()

            with self.assertRaisesRegex(ValueError, "at least one media file"):
                build_package(source, root / "curriculum.zip")

    def test_builder_rejects_unsupported_asset_extensions(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            create_template(source, "sample-course")
            (source / "assets" / "payload.exe").write_bytes(b"MZ")

            with self.assertRaisesRegex(ValueError, "unsupported asset extension"):
                build_package(source, root / "curriculum.zip")

    def test_builder_rejects_course_or_level_identity_mismatch(self):
        with tempfile.TemporaryDirectory() as temporary:
            root = Path(temporary)
            source = root / "curriculum"
            create_template(source, "sample-course")
            level_file = source / "levels" / "level-1.json"
            level = json.loads(level_file.read_text(encoding="utf-8"))
            level["courseId"] = "other-course"
            level_file.write_text(json.dumps(level), encoding="utf-8")

            with self.assertRaisesRegex(ValueError, "must belong to course"):
                build_package(source, root / "curriculum.zip")


if __name__ == "__main__":
    unittest.main()
