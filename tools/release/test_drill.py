"""Tests for the logical-layer migration/rollback drill."""

from __future__ import annotations

import sys
import unittest

from drill import DEFAULT_REPORT, run_drill


class DrillTests(unittest.TestCase):
    def test_logical_drill_passes_all_checks(self) -> None:
        report = run_drill(report_path=None)
        self.assertTrue(report["passed"])
        self.assertEqual(report["scope"], "logical_layer_only")
        checks = report["checks"]
        self.assertTrue(checks["v1_install_valid"])
        self.assertTrue(checks["v2_update_valid"])
        self.assertTrue(checks["rollback_v1_valid"])
        self.assertTrue(checks["v1_sha256_restored"])
        self.assertTrue(checks["bad_package_rejected"])
        self.assertTrue(checks["old_version_preserved_after_bad_update"])
        self.assertTrue(checks["user_work_unchanged"])
        self.assertEqual(
            checks["user_work_sha256_before"],
            checks["user_work_sha256_after_update"],
        )
        self.assertEqual(
            checks["user_work_sha256_after_update"],
            checks["user_work_sha256_after_rollback"],
        )
        self.assertEqual(
            checks["user_work_sha256_after_rollback"],
            checks["user_work_sha256_after_bad_attempt"],
        )
        self.assertNotEqual(
            report["versions"]["v1"]["package_checksum"],
            report["versions"]["v2"]["package_checksum"],
        )
        self.assertFalse(report["device_execution"]["android"]["executed"])
        self.assertFalse(report["device_execution"]["ios"]["executed"])
        self.assertFalse(report["device_execution"]["windows"]["executed"])

    def test_committed_drill_report_exists_and_passed(self) -> None:
        self.assertTrue(DEFAULT_REPORT.exists())
        import json

        report = json.loads(DEFAULT_REPORT.read_text(encoding="utf-8"))
        self.assertTrue(report["passed"])
        self.assertTrue(report["checks"]["v1_sha256_restored"])
        self.assertTrue(report["checks"]["bad_package_rejected"])
        self.assertTrue(report["checks"]["user_work_unchanged"])


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
