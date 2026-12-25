#!/usr/bin/env python3
"""Unit tests for scripts/spinallean_dev.py."""
from __future__ import annotations

import os
import sys
import unittest
from pathlib import Path

sys.path.insert(0, str(Path(__file__).resolve().parent))
import spinallean_dev as dev


class TestSpinalLeanDev(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.root = dev.repo_root()

    def test_scan_backend_test_graph_finds_specs_and_helpers(self) -> None:
        specs, helpers = dev.scan_backend_test_graph(self.root)
        self.assertIn("ConstructSpec", specs)
        self.assertIn("QA2Spec", specs)
        self.assertIn("MemoryEquivalence.scala", helpers)
        self.assertEqual(helpers["MemoryEquivalence.scala"], {"QA2Spec"})
        self.assertIn("ConstructSpec", helpers["Equivalence.scala"])
        self.assertIn("ConstructSpec", helpers["LeanWorkerPool.scala"] | helpers["Equivalence.scala"])

    def test_single_spec_change_runs_only_that_spec(self) -> None:
        plan = dev.select_targets(
            self.root,
            ["SpinalLean/backend/src/test/scala/spinallean/ShiftSpec.scala"],
            spinal_source_set=False,
        )
        self.assertFalse(plan["scala_all"])
        self.assertEqual(plan["scala_specs"], ["ShiftSpec"])
        self.assertEqual(plan["lean_packages"], [])

    def test_helper_change_resolves_transitive_dependents(self) -> None:
        plan = dev.select_targets(
            self.root,
            ["SpinalLean/backend/src/test/scala/spinallean/LeanWorkerPool.scala"],
            spinal_source_set=False,
        )
        self.assertFalse(plan["scala_all"])
        self.assertIn("ConstructSpec", plan["scala_specs"])
        self.assertIn("ProofSpec", plan["scala_specs"])
        self.assertNotIn("N5sSpec", plan["scala_specs"])

        mem_plan = dev.select_targets(
            self.root,
            ["SpinalLean/backend/src/test/scala/spinallean/MemoryEquivalence.scala"],
            spinal_source_set=False,
        )
        self.assertEqual(mem_plan["scala_specs"], ["QA2Spec"])

    def test_focused_emitter_change_limits_specs(self) -> None:
        plan = dev.select_targets(
            self.root,
            ["core/src/main/scala/spinal/core/internals/lean/Provenance.scala"],
            spinal_source_set=False,
        )
        self.assertFalse(plan["scala_all"])
        self.assertEqual(
            set(plan["scala_specs"]),
            {"ProvenanceSpec", "NamesSpec", "N5mSpec", "SwitchSpec"},
        )

    def test_core_translator_change_triggers_full_backend(self) -> None:
        plan = dev.select_targets(
            self.root,
            ["core/src/main/scala/spinal/core/internals/lean/Translator.scala"],
            spinal_source_set=False,
        )
        self.assertTrue(plan["scala_all"])
        self.assertGreater(len(plan["scala_specs"]), 25)
        self.assertNotIn("N5Spec", plan["scala_specs"])

    def test_lean_only_change_skips_scala(self) -> None:
        plan = dev.select_targets(
            self.root,
            ["SpinalLean/plan/lean/WorkExample.lean"],
            spinal_source_set=False,
        )
        self.assertEqual(plan["scala_specs"], [])
        self.assertEqual(plan["lean_packages"], ["SpinalLean/plan/lean"])

    def test_daemon_env_strips_autostart_false(self) -> None:
        env = dev.daemon_env({"SBT_OPTS": "-Xmx3g -Dsbt.server.autostart=false -Dsbt.ci=true"})
        self.assertNotIn("autostart=false", env["SBT_OPTS"])
        self.assertIn("-Xmx3g", env["SBT_OPTS"])
        self.assertIn("-Dsbt.ci=true", env["SBT_OPTS"])


if __name__ == "__main__":
    unittest.main()
