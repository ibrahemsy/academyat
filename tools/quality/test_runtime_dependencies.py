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
        self.assertIsNotNone(MODULE.REMOTE_CODE.search('<script src="https://cdn.example/lib.js"></script>'))

    def test_remote_stylesheet_is_detected(self):
        self.assertIsNotNone(MODULE.REMOTE_CODE.search('<link rel="stylesheet" href="https://cdn.example/app.css">'))

    def test_local_bootstrap_is_allowed(self):
        self.assertIsNone(MODULE.REMOTE_CODE.search('<script src="flutter_bootstrap.js" async></script>'))

if __name__ == "__main__":
    unittest.main()
