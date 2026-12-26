import runpy
import unittest
from pathlib import Path

CHECK = runpy.run_path(str(Path(__file__).resolve().parents[1] / "check-native-exports.py"))


class NativeExportTests(unittest.TestCase):
    def test_undefined_hidden_and_local_functions_cannot_satisfy_lookups(self):
        symbols = """
        Num: Value Size Type Bind Vis Ndx Name
          0: 00000    0 NOTYPE LOCAL DEFAULT UND
          1: 00000    0 FUNC GLOBAL DEFAULT UND rodin_host_missing
          2: 00100   16 FUNC GLOBAL HIDDEN    7 rodin_host_hidden
          3: 00110   16 FUNC LOCAL  DEFAULT   7 rodin_host_local
          4: 00120   16 OBJECT GLOBAL DEFAULT  8 rodin_host_data
          5: 00130   16 FUNC GLOBAL DEFAULT   7 rodin_host_callable
          6: 00140   16 FUNC WEAK PROTECTED   7 Java_weak_bridge
        """
        self.assertEqual(
            CHECK["exported_functions"](symbols), {"rodin_host_callable", "Java_weak_bridge"}
        )
