"""Contract between the trap items and the RedScript that runs them."""

import re
import unittest
from pathlib import Path

from ..items import TRAP_ITEM_NAMES, item_name_to_id, item_table
from .test_generation_regressions import _find_mappings_reds_path


class TestTraps(unittest.TestCase):
    def test_released_trap_ids_are_stable(self) -> None:
        self.assertEqual(item_name_to_id["NCPD False Cyberpsycho Report"], 2077068)
        self.assertEqual(item_name_to_id["Netrunner Virus"], 2077069)
        self.assertEqual(item_name_to_id["Direct Alcohol Injection"], 2077070)

    def test_every_trap_has_a_script_handler(self) -> None:
        reds_path = _find_mappings_reds_path()
        if reds_path is None:
            self.skipTest("RedScript sources are not present outside the mod repository")
        handled: list[str] = []
        for file_name, pattern in (
            ("APTrapSystem.reds", r'StrCmp\("(ap_trp_\w+)", trap\)'),
            ("APDelayedTrapSystem.reds", r'case "(ap_trp_\w+)":'),
        ):
            source = Path(reds_path.parent / file_name).read_text(encoding="utf-8")
            handled += re.findall(pattern, source)
        self.assertEqual(sorted(handled), sorted(item_table[name].name for name in TRAP_ITEM_NAMES))
