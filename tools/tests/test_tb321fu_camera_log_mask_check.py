#!/usr/bin/env python3
"""Static tests for the TB321FU camera log-mask checker."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path


TOOL = Path(__file__).resolve().parents[1] / "tb321fu_camera_log_mask_check.py"
SPEC = importlib.util.spec_from_file_location("camera_log_mask_check", TOOL)
assert SPEC and SPEC.loader
MODULE = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = MODULE
SPEC.loader.exec_module(MODULE)


class CameraLogMaskCheckTest(unittest.TestCase):
    def test_stock_and_debug_all_property_contracts(self) -> None:
        values = {key: "0x0" for key in MODULE.NOISY_LOG_PROPS}
        values.update(MODULE.FIXED_LOG_PROPS)
        self.assertEqual(MODULE.property_failures(values, "stock"), [])
        self.assertEqual(len(MODULE.property_failures(values, "debug-all")), 6)
        values.update({key: "0xFFFFFFFF" for key in MODULE.NOISY_LOG_PROPS})
        self.assertEqual(MODULE.property_failures(values, "debug-all"), [])

    def test_stock_allows_absent_persist_properties_when_override_file_is_authoritative(self) -> None:
        self.assertEqual(MODULE.property_failures({}, "stock"), [])
        self.assertEqual(len(MODULE.property_failures({}, "debug-all")), 6)

    def test_present_persist_properties_must_match_contract(self) -> None:
        values = {
            "persist.vendor.camera.logInfoMask": "0x1",
            "persist.vendor.camera.logCoreCfgMask": "0x81",
        }
        self.assertEqual(
            MODULE.property_failures(values, "stock"),
            [
                "property_persist.vendor.camera.logInfoMask:0x1:0x0",
                "property_persist.vendor.camera.logCoreCfgMask:0x81:0x80",
            ],
        )

    def test_previous_session_errors_do_not_fail_current_idle(self) -> None:
        dump = """Number of camera devices: 2
Active Camera Clients:
**********Dumpsys from previous open session**********
Device status: ERROR
Broken pipe (-32)
Client package: org.lineageos.aperture
"""
        self.assertEqual(MODULE.camera_idle_failures(dump), [])

    def test_current_open_camera_fails_idle(self) -> None:
        dump = """Number of camera devices: 2
Device 0 is open. Client instance dump:
  Client package: org.lineageos.aperture
"""
        self.assertEqual(
            MODULE.camera_idle_failures(dump),
            ["camera_current_session_open", "camera_current_client_present"],
        )

    def test_override_parser_ignores_comments(self) -> None:
        values = MODULE.parse_override("; note\nlogInfoMask=0x0\n;;disabled=1\n")
        self.assertEqual(values, {"logInfoMask": "0x0"})

    def test_readiness_allows_only_incomplete_camera_enumeration(self) -> None:
        failures = [
            "sample_0_camera_device_count_not_two",
            "sample_0_provider_pid:missing:3566",
        ]
        self.assertEqual(
            MODULE.readiness_hard_failures(failures),
            ["sample_0_provider_pid:missing:3566"],
        )


if __name__ == "__main__":
    unittest.main()
