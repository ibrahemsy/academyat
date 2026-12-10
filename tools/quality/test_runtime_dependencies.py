import importlib.util
import unittest
from pathlib import Path

MODULE_PATH = Path(__file__).with_name("validate_runtime_dependencies.py")
SPEC = importlib.util.spec_from_file_location("runtime_policy", MODULE_PATH)
MODULE = importlib.util.module_from_spec(SPEC)
assert SPEC.loader is not None
SPEC.loader.exec_module(MODULE)


class RuntimeDependencyPolicyTests(unittest.TestCase):
    def test_remote_script_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_HTML_RESOURCE.search('<script src="https://cdn.example/lib.js"></script>'))

    def test_protocol_relative_module_preload_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_HTML_RESOURCE.search('<link rel="modulepreload" href="//cdn.example/app.js">'))

    def test_remote_stylesheet_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_HTML_RESOURCE.search('<link rel="stylesheet" href="https://cdn.example/app.css">'))

    def test_remote_css_import_and_asset_are_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_CSS_RESOURCE.search('@import url("https://cdn.example/theme.css");'))
        self.assertIsNotNone(MODULE.REMOTE_CSS_RESOURCE.search('background: url(//cdn.example/image.png)'))

    def test_remote_module_import_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_JS_MODULE.search('import("https://cdn.example/module.js")'))

    def test_remote_worker_script_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_JS_EXECUTOR.search('new Worker("https://cdn.example/worker.js")'))
        self.assertIsNotNone(MODULE.REMOTE_JS_EXECUTOR.search('importScripts("//cdn.example/worker.js")'))

    def test_remote_service_worker_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_JS_EXECUTOR.search('navigator.serviceWorker.register("https://cdn.example/sw.js")'))

    def test_dynamic_remote_script_source_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_JS_EXECUTOR.search('script.src = "https://cdn.example/runtime.js"'))

    def test_remote_lesson_media_url_is_allowed(self):
        self.assertIsNone(MODULE.REMOTE_JS_EXECUTOR.search('video.src = "https://media.example/lesson.mp4"'))

    def test_remote_script_element_source_is_rejected(self):
        self.assertIsNotNone(MODULE.REMOTE_JS_EXECUTOR.search('scriptElement.src = "https://cdn.example/runtime.js"'))

    def test_local_bootstrap_is_allowed(self):
        self.assertIsNone(MODULE.REMOTE_HTML_RESOURCE.search('<script src="flutter_bootstrap.js" async></script>'))

    def test_certificate_page_is_in_runtime_scan_scope(self):
        self.assertIn(MODULE.ROOT / "certificate.html", MODULE.RUNTIME_HTML_FILES)

    def test_inline_html_script_remote_import_is_detected(self):
        inline_script = 'import("https://cdn.example/module.js")'
        self.assertIsNotNone(MODULE.REMOTE_JS_MODULE.search(inline_script))

    def test_inline_html_style_remote_import_is_detected(self):
        inline_style = '@import url("https://cdn.example/theme.css");'
        self.assertIsNotNone(MODULE.REMOTE_CSS_RESOURCE.search(inline_style))


if __name__ == "__main__":
    unittest.main()
