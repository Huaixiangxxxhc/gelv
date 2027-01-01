"""Standard-library tests for the review state machine and audit sampling."""

from __future__ import annotations

import copy
import json
import sys
import unittest
from pathlib import Path

from review_state import (
    DEFAULT_RECORDS,
    INITIAL_NOTE,
    ReviewTransitionError,
    audit_sample,
    canonical_json_bytes,
    generate_initial_records,
    transition_record,
    validate_record,
)


def base_fixture_record() -> dict:
    return {
        "record_id": "test:component:item",
        "target_type": "release_component",
        "target_id": "item",
        "status": "fixture_only",
        "reviewers": [],
        "signoff": None,
        "evidence": [],
        "reviewed_at": None,
        "note": "fixture only",
        "history": [],
    }


class ReviewStateTests(unittest.TestCase):
    def test_initial_records_are_pending_and_never_signed(self) -> None:
        document = generate_initial_records()
        self.assertFalse(document["signed_by_human"])
        self.assertEqual(document["generated_by"], "DSH-AI-draft")
        self.assertEqual(len(document["records"]), 9)
        for record in document["records"]:
            self.assertEqual(record["status"], "pending_review")
            self.assertEqual(record["reviewers"], [])
            self.assertIsNone(record["signoff"])
            self.assertEqual(record["note"], INITIAL_NOTE)
            self.assertEqual(record["history"], [])
            validate_record(record)

        if DEFAULT_RECORDS.exists():
            self.assertEqual(
                DEFAULT_RECORDS.read_bytes(), canonical_json_bytes(document)
            )

    def test_legal_two_reviewer_approval(self) -> None:
        record = transition_record(base_fixture_record(), "pending_review")
        approved = transition_record(
            record,
            "reviewed",
            reviewers=["reviewer-a", "reviewer-b"],
            evidence=["ev:check-1", "ev:check-2"],
            reviewed_at="2026-12-30",
            note="two reviewers approved fixture",
            signoff={
                "signed_by": ["reviewer-a", "reviewer-b"],
                "signed_at": "2026-12-30",
                "decision": "approved",
            },
        )
        self.assertEqual(approved["status"], "reviewed")
        self.assertEqual(approved["reviewers"], ["reviewer-a", "reviewer-b"])
        self.assertEqual(len(approved["evidence"]), 2)
        self.assertEqual(approved["signoff"]["decision"], "approved")
        self.assertEqual(
            [entry["to"] for entry in approved["history"]],
            ["pending_review", "reviewed"],
        )

    def test_skip_from_fixture_to_reviewed_is_forbidden(self) -> None:
        with self.assertRaisesRegex(ReviewTransitionError, "非法状态迁移"):
            transition_record(
                base_fixture_record(),
                "reviewed",
                reviewers=["reviewer-a", "reviewer-b"],
                evidence=["ev:1"],
                reviewed_at="2026-12-30",
                note="skip",
                signoff={
                    "signed_by": ["reviewer-a", "reviewer-b"],
                    "signed_at": "2026-12-30",
                },
            )

    def test_reviewed_requires_two_distinct_reviewers_and_metadata(self) -> None:
        pending = transition_record(base_fixture_record(), "pending_review")
        common = {
            "evidence": ["ev:1"],
            "reviewed_at": "2026-12-30",
            "note": "approved",
        }
        with self.assertRaises(ReviewTransitionError):
            transition_record(
                pending,
                "reviewed",
                reviewers=["reviewer-a"],
                signoff={
                    "signed_by": ["reviewer-a"],
                    "signed_at": "2026-12-30",
                },
                **common,
            )
        with self.assertRaises(ReviewTransitionError):
            transition_record(
                pending,
                "reviewed",
                reviewers=["reviewer-a", "reviewer-a"],
                signoff={
                    "signed_by": ["reviewer-a", "reviewer-a"],
                    "signed_at": "2026-12-30",
                },
                **common,
            )
        with self.assertRaises(ReviewTransitionError):
            transition_record(
                pending,
                "reviewed",
                reviewers=["reviewer-a", "reviewer-b"],
                evidence=[],
                reviewed_at="2026-12-30",
                note="missing evidence",
                signoff={
                    "signed_by": ["reviewer-a", "reviewer-b"],
                    "signed_at": "2026-12-30",
                },
            )
        with self.assertRaises(ReviewTransitionError):
            transition_record(
                pending,
                "reviewed",
                reviewers=["reviewer-a", "reviewer-b"],
                evidence=["ev:1"],
                reviewed_at="not-a-date",
                note="bad date",
                signoff={
                    "signed_by": ["reviewer-a", "reviewer-b"],
                    "signed_at": "not-a-date",
                },
            )
        with self.assertRaises(ReviewTransitionError):
            transition_record(
                pending,
                "reviewed",
                reviewers=["reviewer-a", "reviewer-b"],
                evidence=["ev:1"],
                reviewed_at="2026-12-30",
                note="",
                signoff={
                    "signed_by": ["reviewer-a", "reviewer-b"],
                    "signed_at": "2026-12-30",
                },
            )

    def test_rejected_cannot_transition_directly_to_reviewed(self) -> None:
        pending = transition_record(base_fixture_record(), "pending_review")
        rejected = transition_record(
            pending,
            "rejected",
            reviewers=["reviewer-a"],
            evidence=["ev:issue"],
            reviewed_at="2026-12-30",
            note="needs correction",
        )
        self.assertEqual(rejected["status"], "rejected")
        self.assertIsNone(rejected["signoff"])
        with self.assertRaisesRegex(ReviewTransitionError, "非法状态迁移"):
            transition_record(
                rejected,
                "reviewed",
                reviewers=["reviewer-a", "reviewer-b"],
                evidence=["ev:new"],
                reviewed_at="2026-12-31",
                note="cannot revive directly",
                signoff={
                    "signed_by": ["reviewer-a", "reviewer-b"],
                    "signed_at": "2026-12-31",
                },
            )

        reworked = transition_record(
            rejected, "fixture_only", note="rework from fixture"
        )
        self.assertEqual(reworked["status"], "fixture_only")
        self.assertEqual(reworked["reviewers"], [])
        self.assertIsNone(reworked["signoff"])
        self.assertIsNone(reworked["reviewed_at"])
        self.assertEqual(reworked["evidence"], [])

    def test_rejection_requires_evidence_date_and_note(self) -> None:
        pending = transition_record(base_fixture_record(), "pending_review")
        with self.assertRaises(ReviewTransitionError):
            transition_record(
                pending,
                "rejected",
                reviewers=["reviewer-a"],
                evidence=[],
                reviewed_at="2026-12-30",
                note="bad",
            )

    def test_audit_sample_is_deterministic_and_proportional(self) -> None:
        document = generate_initial_records()
        first = audit_sample(document, 0.25, seed="seed-a")
        second = audit_sample(document, 0.25, seed="seed-a")
        self.assertEqual(first, second)
        self.assertEqual(first["population_size"], 9)
        self.assertEqual(first["sample_size"], 3)
        self.assertEqual(first["method"], "deterministic_sha256_bottom_k")
        self.assertEqual(len(first["sample_ids"]), 3)
        self.assertEqual(
            first["sample_ids"], sorted(set(first["sample_ids"]))
        )
        self.assertEqual(
            sum(first["sample_status_counts"].values()), 3
        )

        other = audit_sample(document, 0.25, seed="seed-b")
        self.assertEqual(other["sample_size"], 3)
        self.assertNotEqual(first["sample_ids"], other["sample_ids"])

    def test_invalid_ratio_is_rejected(self) -> None:
        document = generate_initial_records()
        for ratio in (0, -0.1, 1.1):
            with self.assertRaises(ReviewTransitionError):
                audit_sample(document, ratio)


if __name__ == "__main__":
    for stream in (sys.stdout, sys.stderr):
        if hasattr(stream, "reconfigure"):
            stream.reconfigure(encoding="utf-8")
    unittest.main()
