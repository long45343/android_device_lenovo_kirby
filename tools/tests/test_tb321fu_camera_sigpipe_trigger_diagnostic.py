#!/usr/bin/env python3
"""Static parser and threshold tests for the SIGPIPE trigger diagnostic."""

from __future__ import annotations

import importlib.util
import sys
import unittest
from pathlib import Path


TOOL = Path(__file__).resolve().parents[1] / "tb321fu_camera_sigpipe_trigger_diagnostic.py"
SPEC = importlib.util.spec_from_file_location("sigpipe_trigger", TOOL)
assert SPEC and SPEC.loader
MODULE = importlib.util.module_from_spec(SPEC)
sys.modules[SPEC.name] = MODULE
SPEC.loader.exec_module(MODULE)


class TriggerDiagnosticTest(unittest.TestCase):
    def test_retained_previous_session_error_is_excluded(self) -> None:
        dump = """Number of camera devices: 2
Active Camera Clients:
**********Dumpsys from previous open session**********
Device status: ERROR
Broken pipe (-32)
Client package: org.lineageos.aperture
"""
        self.assertTrue(MODULE.camera_idle(dump))
        self.assertEqual(MODULE.camera_error_count(dump), 0)
        self.assertEqual(MODULE.open_camera_clients(dump), [])

    def test_preview_requires_current_continuous_picture_state(self) -> None:
        dump = """Number of camera devices: 2
Device 0 is open. Client instance dump:
  Client package: org.lineageos.aperture
  Latest received frame:
    android.control.afMode (10007): byte[1]
      [CONTINUOUS_PICTURE ]
"""
        self.assertTrue(MODULE.photo_preview_healthy(dump))
        self.assertFalse(MODULE.camera_idle(dump))

    def test_m8997_sigpipe_line_is_strict(self) -> None:
        log = "1783998379.898 1 1 I init : Service 'vendor.camera-provider' (pid 3735) received SIGPIPE\n"
        strict, pipe_lines, max_five, max_identical = MODULE.log_findings(log)
        self.assertEqual(len(strict), 1)
        self.assertEqual(pipe_lines, [])
        self.assertEqual(max_five, 0)
        self.assertEqual(max_identical, 0)

    def test_pipe_rate_threshold_inputs_are_counted(self) -> None:
        log = "".join(
            f"1000.{index:03d} 9 9 E CamX : Broken pipe EPIPE\n"
            for index in range(51)
        )
        strict, pipe_lines, max_five, max_identical = MODULE.log_findings(log)
        self.assertEqual(strict, [])
        self.assertEqual(len(pipe_lines), 51)
        self.assertEqual(max_five, 51)
        self.assertEqual(max_identical, 51)

    def test_pipeline_log_is_not_misclassified_as_epipe(self) -> None:
        log = """1000.001 3544 3584 I ChiX : OnConfigurePipeline Posting Pipeline Creation
1000.002 3544 3584 I CamX : CreatePipelineDescriptor pipeline RealTimePreview
"""
        strict, pipe_lines, max_five, max_identical = MODULE.log_findings(log)
        self.assertEqual(strict, [])
        self.assertEqual(pipe_lines, [])
        self.assertEqual(max_five, 0)
        self.assertEqual(max_identical, 0)

    def test_camera_log_properties_require_stock_quiet_masks(self) -> None:
        values = {key: "0x0" for key in MODULE.NOISY_LOG_PROPS}
        values.update(MODULE.FIXED_LOG_PROPS)
        self.assertEqual(MODULE.camera_log_property_failures(values), [])
        values["persist.vendor.camera.chiLogVerboseMask"] = "0xFFFFFFFF"
        self.assertEqual(
            MODULE.camera_log_property_failures(values),
            [
                "runtime_persist.vendor.camera.chiLogVerboseMask:"
                "0xFFFFFFFF:0x0"
            ],
        )

    def test_marked_output_parser(self) -> None:
        output = """__TB321FU_META__
provider_pid=3544
__TB321FU_PROVIDER_STATUS__
SigIgn:\t0000002000001000
__TB321FU_PROVIDER_STAT__
3544 (provider) S 1 2 3
__TB321FU_TOTAL_STAT__
cpu 1 2 3 4
__TB321FU_CAMERA_DUMPSYS__
Number of camera devices: 2
"""
        sections = MODULE.split_marked_output(output)
        self.assertEqual(set(sections), set(MODULE.MARKERS))
        self.assertIn("provider_pid=3544", sections["META"])

    def test_post_mutation_transport_loss_requires_failback(self) -> None:
        self.assertEqual(
            MODULE.unexpected_failure_classification(True, False),
            "device_fail",
        )
        self.assertEqual(
            MODULE.unexpected_failure_classification(True, True),
            "host_error",
        )
        self.assertEqual(
            MODULE.unexpected_failure_classification(False, False),
            "host_error",
        )


if __name__ == "__main__":
    unittest.main()
