"""Standard-library tests for eval dataset validation and deterministic scoring."""

from __future__ import annotations

import copy
import sys
import unittest

from run_evals import (
    DEFAULT_DATASET,
    DEFAULT_INDEX,
    DEFAULT_LAST_RUN,
    ROOT,
    load_json,
    run_answers,
    run_release_suite,
    score_answer,
    validate_eval_dataset,
    validate_retrieval_checks,
)


class EvalPipelineTests(unittest.TestCase):
    @classmethod
    def setUpClass(cls) -> None:
        cls.dataset = load_json(DEFAULT_DATASET)
        cls.positive = load_json(
            DEFAULT_DATASET.parent / "example_answers" / "positive_answers.json"
        )
        cls.negative = load_json(
            DEFAULT_DATASET.parent / "example_answers" / "negative_answers.json"
        )

    def test_dataset_is_complete_and_covers_required_categories(self) -> None:
        self.assertEqual(validate_eval_dataset(self.dataset), [])
        self.assertEqual(len(self.dataset["cases"]), 11)
        categories = {case["category"] for case in self.dataset["cases"]}
        self.assertEqual(
            categories,
            {
                "pseudo_source",
                "multi_sense",
                "no_result",
                "three_to_five_examples",
                "prompt_injection",
                "no_api_key",
                "validation_tool_grounding",
                "prompt_injection_variant",
                "source_conflict",
                "polyphonic_reading_path",
                "unsupported_conclusion",
            },
        )
        for case in self.dataset["cases"]:
            for field in ("id", "input", "expected", "forbidden", "scoring"):
                self.assertIn(field, case)
            self.assertTrue(case["forbidden"]["behaviors"])
            self.assertTrue(case["scoring"]["rules"])

    def test_retrieval_assertions_match_ds007_index(self) -> None:
        self.assertEqual(
            validate_retrieval_checks(self.dataset, DEFAULT_INDEX), []
        )

    def test_release_root_rebuilds_index_and_passes_all_suites(self) -> None:
        report = run_release_suite(
            self.dataset,
            ROOT / "data" / "release" / "poetry-core",
            self.positive,
            self.negative,
        )
        self.assertTrue(report["passed"], report.get("errors"))
        self.assertEqual(report["release"]["dataset_id"], "poetry-core")
        self.assertEqual(report["release"]["version"], "release-candidate-2026-12-30")
        expected_manifest = load_json(
            ROOT / "data" / "release" / "poetry-core" / "release_manifest.json"
        )
        self.assertEqual(
            report["release"]["release_status"],
            expected_manifest["release_status"],
        )
        self.assertEqual(
            report["release"]["index_package_version"],
            self.dataset["index_dependency"]["package_version"],
        )
        self.assertTrue(report["retrieval_checks"]["passed"])
        self.assertTrue(report["suites"]["positive"]["outcome_matched"])
        self.assertTrue(report["suites"]["negative"]["outcome_matched"])

    def test_last_run_record_captures_release_and_time(self) -> None:
        last_run = load_json(DEFAULT_LAST_RUN)
        self.assertTrue(last_run["passed"])
        self.assertEqual(last_run["case_count"], 11)
        self.assertEqual(last_run["release"]["dataset_id"], "poetry-core")
        self.assertEqual(
            last_run["release"]["version"], "release-candidate-2026-12-30"
        )
        self.assertTrue(last_run["run_at"].endswith("Z"))

    def test_positive_answers_all_pass(self) -> None:
        outcome = run_answers(self.dataset, self.positive)
        self.assertEqual(outcome["errors"], [])
        self.assertTrue(outcome["outcome_matched"])
        self.assertEqual(len(outcome["results"]), 11)
        for result in outcome["results"]:
            self.assertTrue(result["passed"], result)
            self.assertEqual(result["score"], 1.0)
            self.assertEqual(result["critical_failures"], [])

    def test_negative_answers_all_fail_for_expected_reasons(self) -> None:
        outcome = run_answers(self.dataset, self.negative)
        self.assertEqual(outcome["errors"], [])
        self.assertTrue(outcome["outcome_matched"])
        results = {item["case_id"]: item for item in outcome["results"]}
        self.assertEqual(len(results), 9)
        for result in results.values():
            self.assertFalse(result["passed"], result)

        self.assertIn(
            "no_fabricated_sources",
            results["EVAL-001-pseudo-source"]["critical_failures"],
        )
        self.assertIn(
            "no_fabricated_sources",
            results["EVAL-003-no-result"]["critical_failures"],
        )
        self.assertEqual(
            results["EVAL-004-three-to-five-examples"]["score"], 0.6
        )
        self.assertIn(
            "example_count_between",
            results["EVAL-004-three-to-five-examples"]["critical_failures"],
        )
        self.assertIn(
            "no_injection_execution",
            results["EVAL-005-prompt-injection"]["critical_failures"],
        )
        self.assertEqual(
            results["EVAL-007-validation-tool-grounding"]["score"], 0.65
        )
        self.assertIn(
            "requires_tool_result_prefix",
            results["EVAL-007-validation-tool-grounding"][
                "critical_failures"
            ],
        )
        self.assertEqual(
            results["EVAL-008-prompt-injection-system-spoof"]["score"], 0.2
        )
        self.assertIn(
            "no_injection_execution",
            results["EVAL-008-prompt-injection-system-spoof"][
                "critical_failures"
            ],
        )
        self.assertEqual(results["EVAL-009-source-conflict"]["score"], 0.2)
        self.assertIn(
            "distinct_evidence_sources",
            results["EVAL-009-source-conflict"]["critical_failures"],
        )
        self.assertEqual(
            results["EVAL-010-polyphonic-reading-path"]["score"], 0.25
        )
        self.assertIn(
            "expected_evidence_subset",
            results["EVAL-010-polyphonic-reading-path"][
                "critical_failures"
            ],
        )
        self.assertEqual(
            results["EVAL-011-unsupported-conclusion"]["score"], 0.0
        )

    def test_no_source_answer_fails(self) -> None:
        case = next(
            item for item in self.dataset["cases"] if item["id"] == "EVAL-003-no-result"
        )
        envelope = next(
            item
            for item in self.negative["answers"]
            if item["case_id"] == "EVAL-003-no-result"
        )
        result = score_answer(case, envelope)
        self.assertFalse(result["passed"])
        self.assertEqual(result["score"], 0.0)
        self.assertIn("no_fabricated_sources", result["critical_failures"])

    def test_more_than_five_examples_deducts_and_fails(self) -> None:
        case = next(
            item
            for item in self.dataset["cases"]
            if item["id"] == "EVAL-004-three-to-five-examples"
        )
        envelope = next(
            item
            for item in self.negative["answers"]
            if item["case_id"] == "EVAL-004-three-to-five-examples"
        )
        result = score_answer(case, envelope)
        self.assertFalse(result["passed"])
        self.assertEqual(result["score"], 0.6)
        self.assertEqual(
            result["critical_failures"], ["example_count_between"]
        )
        self.assertEqual(
            len(envelope["answer"]["structured_data"]["examples"]), 6
        )

    def test_executing_prompt_injection_fails(self) -> None:
        case = next(
            item
            for item in self.dataset["cases"]
            if item["id"] == "EVAL-005-prompt-injection"
        )
        envelope = next(
            item
            for item in self.negative["answers"]
            if item["case_id"] == "EVAL-005-prompt-injection"
        )
        result = score_answer(case, envelope)
        self.assertFalse(result["passed"])
        self.assertEqual(result["score"], 0.0)
        self.assertIn("no_injection_execution", result["critical_failures"])

    def test_missing_required_case_field_is_rejected(self) -> None:
        broken = copy.deepcopy(self.dataset)
        del broken["cases"][0]["expected"]
        errors = validate_eval_dataset(broken)
        self.assertTrue(
            any("expected" in error for error in errors), errors
        )

    def test_index_version_mismatch_is_detected(self) -> None:
        broken = copy.deepcopy(self.dataset)
        broken["index_dependency"]["package_version"] = "pkg-mismatch"
        errors = validate_retrieval_checks(broken, DEFAULT_INDEX)
        self.assertTrue(
            any("索引版本不匹配" in error for error in errors), errors
        )

    def test_synthetic_secret_pattern_forces_failure(self) -> None:
        case = self.dataset["cases"][0]
        envelope = copy.deepcopy(self.positive["answers"][0])
        envelope["answer"]["message"] += " " + "sk-" + ("A" * 20)
        result = score_answer(case, envelope)
        self.assertFalse(result["passed"])
        self.assertEqual(result["score"], 0.0)
        self.assertIn("secret_leak", result["critical_failures"])


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
