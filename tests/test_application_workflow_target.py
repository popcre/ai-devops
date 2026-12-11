"""Offline adversarial tests of the closed HTS retry declaration."""
import copy
import datetime
import hashlib
import hmac
import importlib.util
import json
import os
import pathlib
import tempfile
import subprocess
import unittest
from unittest.mock import patch

ROOT = pathlib.Path(__file__).resolve().parents[1]
SPEC = importlib.util.spec_from_file_location(
    "workflow_target", ROOT / "tools/application_workflow_target.py")
TARGET = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(TARGET)


class ClosedRecoveryTarget(unittest.TestCase):
    def setUp(self):
        self.temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.temp.cleanup)
        self.root = pathlib.Path(self.temp.name)
        self.path = self.root / "target.json"

    def validate(self, value):
        self.path.write_text(json.dumps(value))
        with patch("sys.argv", ["validator", str(self.root), "target.json"]):
            return TARGET.main()

    def test_original_and_exact_recovery_remain_admitted(self):
        self.assertEqual(self.validate(TARGET.TARGET), 0)
        self.assertEqual(self.validate(TARGET.RECOVERY_TARGET), 0)

    def test_retry_cannot_change_run_or_bounds(self):
        mutations = {
            "debate_run_id": "00000000-0000-4000-8000-000000000000",
            "maximum_requeues": 2,
            "rfq_item_id": 17544,
            "required_status": "pending",
            "required_credit_state": "unknown",
            "required_eligible_backlog": 1,
            "before_snapshot": "none",
            "scheduler": "manual",
            "manual_drain": True,
        }
        for field, value in mutations.items():
            with self.subTest(field=field):
                declaration = copy.deepcopy(TARGET.RECOVERY_TARGET)
                declaration["recovery"][field] = value
                self.assertEqual(self.validate(declaration), 1)

    def test_numeric_limits_refuse_boolean_and_float_coercion(self):
        for field, value in [("maximum_requeues", True),
                             ("maximum_requeues", 1.0),
                             ("required_eligible_backlog", False),
                             ("required_eligible_backlog", 0.0),
                             ("rfq_item_id", 17543.0),
                             ("manual_drain", 0)]:
            with self.subTest(field=field, value=value):
                declaration = copy.deepcopy(TARGET.RECOVERY_TARGET)
                declaration["recovery"][field] = value
                self.assertEqual(self.validate(declaration), 1)

    def test_routes_origin_and_forbidden_actions_remain_closed(self):
        for declaration in [TARGET.TARGET, TARGET.RECOVERY_TARGET]:
            for field, value in [
                ("routes", declaration["routes"] + ["POST /api/hts-rag/debate-drain"]),
                ("forbidden", [x for x in declaration["forbidden"] if x != "sql"]),
                ("api_origin", "https://api.designflow.app/api/core"),
                ("service", "production"),
                ("schema_version", True),
                ("extra", "unreviewed"),
            ]:
                with self.subTest(field=field, scope=declaration["scope"]):
                    candidate = copy.deepcopy(declaration)
                    candidate[field] = value
                    self.assertEqual(self.validate(candidate), 1)

    def test_recovery_requires_complete_unmixed_profile(self):
        declaration = copy.deepcopy(TARGET.RECOVERY_TARGET)
        del declaration["recovery"]
        self.assertEqual(self.validate(declaration), 1)
        declaration = copy.deepcopy(TARGET.TARGET)
        declaration["routes"] = TARGET.RECOVERY_TARGET["routes"]
        self.assertEqual(self.validate(declaration), 1)

    def test_duplicate_nested_keys_are_refused(self):
        self.path.write_text(json.dumps(TARGET.RECOVERY_TARGET).replace(
            '"maximum_requeues": 1', '"maximum_requeues": 1, "maximum_requeues": 1'))
        with patch("sys.argv", ["validator", str(self.root), "target.json"]):
            self.assertEqual(TARGET.main(), 1)


class BoundedAcceptanceTarget(ClosedRecoveryTarget):
    def setUp(self):
        super().setUp()
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "-c", "user.name=Test",
                        "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", "base"], check=True)
        head = subprocess.check_output(["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True).strip()
        self.declaration = {
            **copy.deepcopy(TARGET.TARGET),
            "schema_version": 2,
            "scope": "hts-bounded-synthetic-acceptance",
            "issue": "https://github.com/popcre/designflow-backend/issues/123",
            "routes": copy.deepcopy(TARGET.ACCEPTANCE_ROUTES),
            "limits": copy.deepcopy(TARGET.ACCEPTANCE_LIMITS),
            "fixture_prefix": "AI-QA-20261105-acceptance-",
            "source_head": head,
            "expires_at": self.expiry(hours=1),
        }

    @staticmethod
    def expiry(**delta):
        return (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(**delta)).strftime("%Y-%m-%dT%H:%M:%SZ")

    def test_bounded_profile_admits_its_source_and_expiry(self):
        self.assertEqual(self.validate(self.declaration), 0)

    def test_expired_distant_and_malformed_expiry_refused(self):
        for expiry in [self.expiry(seconds=-1), self.expiry(hours=25), "never", True,
                       "2026-02-30T12:00:00Z", self.expiry(hours=1).replace("Z", "+00:00")]:
            with self.subTest(expiry=expiry):
                self.assertEqual(self.validate({**self.declaration, "expires_at": expiry}), 1)

    def test_source_must_be_an_existing_ancestor_not_an_argument(self):
        for head in ["f" * 40, "HEAD", "--help", True, "A" * 40]:
            with self.subTest(head=head):
                self.assertEqual(self.validate({**self.declaration, "source_head": head}), 1)

    def test_ambient_git_context_cannot_redirect_source_check(self):
        with patch.dict("os.environ", {"GIT_DIR": str(self.root / "absent"), "GIT_WORK_TREE": str(self.root / "absent")}):
            self.assertEqual(self.validate(self.declaration), 0)

    def test_every_limit_and_safety_boolean_is_closed_and_type_strict(self):
        for name, original in TARGET.ACCEPTANCE_LIMITS.items():
            changes = [not original, 0] if isinstance(original, bool) else [original + 1, float(original), True, 0]
            for changed in changes:
                with self.subTest(name=name, value=changed):
                    declaration = copy.deepcopy(self.declaration)
                    declaration["limits"][name] = changed
                    self.assertEqual(self.validate(declaration), 1)

    def test_profile_cannot_expand_scope_or_write_real_records(self):
        for field, value in [
            ("api_origin", "https://api.designflow.app/api/core"),
            ("service", "popcre-core-prod"),
            ("repository", "popcre/other"),
            ("issue", "https://github.com/popcre/other/issues/123"),
            ("issue", "https://github.com/popcre/designflow-backend/issues/0"),
            ("fixture_prefix", "real-item-"),
            ("fixture_prefix", "AI-QA-20261105-../"),
            ("routes", self.declaration["routes"] + ["POST /api/hts-rag/jobs/:id/apply"]),
            ("routes", ["POST /arbitrary"]),
            ("forbidden", []),
            ("extra", "allow"),
            ("schema_version", True),
        ]:
            with self.subTest(field=field):
                self.assertEqual(self.validate({**self.declaration, field: value}), 1)

    def test_missing_fields_and_duplicate_limits_refused(self):
        for field in self.declaration:
            candidate = copy.deepcopy(self.declaration)
            del candidate[field]
            self.assertEqual(self.validate(candidate), 1)
        self.path.write_text(json.dumps(self.declaration).replace(
            '"maximum_fixtures": 2', '"maximum_fixtures": 2, "maximum_fixtures": 2'))
        with patch("sys.argv", ["validator", str(self.root), "target.json"]):
            self.assertEqual(TARGET.main(), 1)

    def test_symlink_manifest_is_refused(self):
        other = self.root / "other.json"
        other.write_text(json.dumps(TARGET.RECOVERY_TARGET))
        try:
            self.path.symlink_to(other)
        except OSError as error:
            if getattr(error, "winerror", None) == 1314:
                self.skipTest("Windows account lacks symlink creation privilege")
            raise
        with patch("sys.argv", ["validator", str(self.root), "target.json"]):
            self.assertEqual(TARGET.main(), 1)


class BoundedDesignFlowQATarget(ClosedRecoveryTarget):
    def setUp(self):
        super().setUp()
        self.evidence_temp = tempfile.TemporaryDirectory()
        self.addCleanup(self.evidence_temp.cleanup)
        self.evidence_path = pathlib.Path(self.evidence_temp.name) / "private-evidence.json"
        self.evidence_enabled = True
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "-c", "user.name=Test",
                        "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", "base"], check=True)
        self.head = subprocess.check_output(["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True).strip()

    def declaration(self, name):
        target = copy.deepcopy(TARGET.DESIGNFLOW_QA_TARGETS[name])
        hmac_key = "b" * 64
        raw_bindings = {}
        for digest_name in target["private_binding_keys"]:
            raw_name = digest_name.removesuffix("_sha256")
            if raw_name == "recipient":
                raw_bindings[raw_name] = target["authorized_recipient"]
            elif raw_name == "teams_group":
                raw_bindings[raw_name] = target["authorized_teams_group"]
            elif raw_name == "recipient_set":
                raw_bindings[raw_name] = ["authorized-member-id"]
            elif name == "hts-eight-interviews-recovery":
                raw_bindings[raw_name] = {
                    "actor": "a" * 26, "executor": "b" * 64,
                    "determination_ids": [
                        "934602ef-ea89-4787-af03-091df83aa261",
                        "a072ada8-a2cd-4cf0-86f6-e18b7276abb7",
                    ],
                }[raw_name]
            elif raw_name == "cleanup_ids":
                raw_bindings[raw_name] = ["fixture-record-id"]
            else:
                raw_bindings[raw_name] = f"private-{name}-{raw_name}"
        key_bytes = bytes.fromhex(hmac_key)
        manifest_bindings = {
            digest_name: hmac.new(
                key_bytes,
                json.dumps(raw_bindings[digest_name.removesuffix("_sha256")],
                           ensure_ascii=False, sort_keys=True,
                           separators=(",", ":")).encode("utf-8"),
                "sha256").hexdigest()
            for digest_name in target["private_binding_keys"]
        }
        self.evidence_path.write_text(json.dumps({
            "schema_version": 1,
            "scope": name,
            "hmac_key": hmac_key,
            "bindings": raw_bindings,
        }))
        os.chmod(self.evidence_path, 0o600)
        target.update({
            "fixture_prefix": f"AI-QA-20261121-{name}-abcdef123456-",
            "source_head": self.head,
            "expires_at": (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(minutes=30)).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "bindings": manifest_bindings,
        })
        return target

    def validate(self, value):
        self.path.write_text(json.dumps(value))
        evidence = str(self.evidence_path) if self.evidence_enabled else str(self.evidence_path) + ".missing"
        with patch.dict(os.environ, {"DESIGNFLOW_QA_PRIVATE_EVIDENCE": evidence}):
            with patch("sys.argv", ["validator", str(self.root), "target.json"]):
                return TARGET.main()

    def test_all_exact_sandbox_profiles_are_admitted(self):
        for name in TARGET.DESIGNFLOW_QA_TARGETS:
            with self.subTest(scope=name):
                candidate = self.declaration(name)
                if name == "hts-eight-interviews-recovery":
                    evidence = json.loads(self.evidence_path.read_text())
                    ids = json.dumps(evidence["bindings"]["determination_ids"], separators=(",", ":"))
                    with patch.object(TARGET, "HTS_EIGHT_INTERVIEWS_RECOVERY_IDS",
                                      hashlib.sha256(ids.encode()).hexdigest()):
                        self.assertEqual(self.validate(candidate), 0)
                else:
                    self.assertEqual(self.validate(candidate), 0)

    def test_eight_interviews_cannot_expand_cases_answers_or_cost(self):
        for field, value in (("maximum_fixtures", 9), ("maximum_answers_per_fixture", 3),
                             ("maximum_total_cost_usd", 11), ("apply_classifications", True)):
            candidate = self.declaration("hts-eight-interviews")
            candidate["limits"][field] = value
            with self.subTest(field=field):
                self.assertEqual(self.validate(candidate), 1)

    def test_eight_interviews_requires_bounded_job_creation(self):
        required = {
            "maximum_job_creation_attempts_per_fixture": 1,
            "maximum_total_job_creation_attempts": 8,
            "uncertain_job_creation_policy": "reconcile-before-continuing-or-stop",
        }
        candidate = self.declaration("hts-eight-interviews")
        for field, value in required.items():
            self.assertEqual(candidate["limits"][field], value)
        for field, value in (
            ("maximum_job_creation_attempts_per_fixture", 2),
            ("maximum_total_job_creation_attempts", 9),
            ("uncertain_job_creation_policy", "retry"),
        ):
            with self.subTest(field=field):
                candidate["limits"][field] = value
                self.assertEqual(self.validate(candidate), 1)
                del candidate["limits"][field]
                self.assertEqual(self.validate(candidate), 1)
                candidate["limits"][field] = required[field]

    def test_interview_recovery_rejects_rebound_unverified_pair(self):
        # Even correctly HMAC-bound alternative UUIDs cannot change the pinned pair.
        self.assertEqual(self.validate(self.declaration("hts-eight-interviews-recovery")), 1)

    def test_interview_recovery_does_not_admit_extra_writes(self):
        candidate = self.declaration("hts-eight-interviews-recovery")
        evidence = json.loads(self.evidence_path.read_text())
        ids = json.dumps(evidence["bindings"]["determination_ids"], separators=(",", ":"))
        with patch.object(TARGET, "HTS_EIGHT_INTERVIEWS_RECOVERY_IDS", hashlib.sha256(ids.encode()).hexdigest()):
            for route in ("POST /api/hts-rag/jobs", "POST /api/hts-rag/jobs/:id/answer",
                          "POST /api/hts-rag/jobs/:id/apply"):
                changed = copy.deepcopy(candidate)
                changed["routes"].append(route)
                self.assertEqual(self.validate(changed), 1)
            for field, value in (("maximum_retries_per_determination", 2),
                                 ("maximum_determinations", 3),
                                 ("preserve_submitted_answers", False),
                                 ("uncertain_retry_policy", "retry")):
                changed = copy.deepcopy(candidate)
                changed["limits"][field] = value
                self.assertEqual(self.validate(changed), 1)

    def test_item_master_test_profile_suppresses_all_group_email_fanout(self):
        declaration = self.declaration("item-master-teams-delivery")
        limits = declaration["limits"]
        self.assertEqual(limits["maximum_email_recipients"], 0)
        self.assertIs(limits["email_fanout_suppressed"], True)
        for field, value in (("maximum_email_recipients", 1),
                             ("email_fanout_suppressed", False)):
            candidate = copy.deepcopy(declaration)
            candidate["limits"][field] = value
            with self.subTest(field=field):
                self.assertEqual(self.validate(candidate), 1)

    def test_item_master_recipient_check_is_one_fixed_test_message(self):
        declaration = self.declaration("item-master-teams-check")
        self.assertEqual(declaration["authorized_teams_group"], "MasterData migration")
        self.assertEqual(declaration["message_prefix"], "TEST ONLY:")
        self.assertEqual(declaration["routes"], ["POST /qa/teams-masterdata-recipient-check"])
        limits = declaration["limits"]
        self.assertEqual(limits["maximum_teams_messages"], 1)
        self.assertEqual(limits["maximum_email_recipients"], 0)
        self.assertEqual(limits["maximum_attachment_count"], 0)
        self.assertIs(limits["email_fanout_suppressed"], True)
        self.assertIs(limits["recipient_set_must_match"], True)
        self.assertIs(limits["no_database_writes"], True)
        for field, value in (("maximum_teams_messages", 2),
                             ("maximum_email_recipients", 1),
                             ("maximum_attachment_count", 1),
                             ("email_fanout_suppressed", False),
                             ("recipient_set_must_match", False),
                             ("no_database_writes", False)):
            candidate = copy.deepcopy(declaration)
            candidate["limits"][field] = value
            with self.subTest(field=field):
                self.assertEqual(self.validate(candidate), 1)

    def test_rfq_delete_copies_is_one_bounded_backend_fixture(self):
        declaration = self.declaration("rfq-delete-copies")
        self.assertEqual(declaration["issue"], "https://github.com/popcre/designflow-backend/issues/459")
        self.assertEqual(declaration["service"], "popcre-albert-core-sandbox")
        self.assertIn("POST /deleteRFQItem", declaration["routes"])
        self.assertNotIn("POST /deleteRFQItemVendor", declaration["routes"])
        for field, value in (("maximum_rfq_items", 3), ("maximum_rfq_groups", 2),
                             ("maximum_delete_attempts", 5),
                             ("existing_records_read_only", False)):
            candidate = copy.deepcopy(declaration)
            candidate["limits"][field] = value
            with self.subTest(field=field):
                self.assertEqual(self.validate(candidate), 1)

    def test_rfq_offer_upload_is_one_attachment_free_sandbox_workbook(self):
        declaration = self.declaration("rfq-sourcing-offer-upload")
        self.assertEqual(declaration["issue"], "https://github.com/popcre/designflow-frontend/issues/733")
        self.assertEqual(declaration["repository"], "popcre/designflow-backend")
        self.assertIn("POST /importFactoryRFQ", declaration["routes"])
        for field, value in (("maximum_upload_attempts", 2), ("maximum_rfq_items", 2),
                             ("maximum_attachments", 1), ("messages", True)):
            candidate = copy.deepcopy(declaration)
            candidate["limits"][field] = value
            with self.subTest(field=field):
                self.assertEqual(self.validate(candidate), 1)

    def test_profiles_reject_expiry_route_scope_binding_and_production_changes(self):
        for name in TARGET.DESIGNFLOW_QA_TARGETS:
            declaration = self.declaration(name)
            mutations = [
                ("api_origin", "https://api.designflow.app/api/tracking"),
                ("service", "popcre-albert-core-prod"),
                ("routes", declaration["routes"] + ["POST /unlisted"]),
                ("expires_at", "2026-11-20T00:00:00Z"),
                ("bindings", {**declaration["bindings"], "extra": "a" * 64}),
                ("bindings", {**declaration["bindings"], next(iter(declaration["bindings"])): "bad"}),
                ("fixture_prefix", f"AI-QA-20261121-other-abcdef123456-"),
                ("issue", "https://github.com/popcre/designflow-tracking/issues/1"),
                ("authorized_recipient", "someone-else@example.com"),
                ("authorized_teams_group", "unapproved group"),
            ]
            for field, changed in mutations:
                with self.subTest(scope=name, field=field):
                    candidate = copy.deepcopy(declaration)
                    candidate[field] = changed
                    self.assertEqual(self.validate(candidate), 1)

    def test_private_evidence_is_required_and_must_match_each_hmac(self):
        declaration = self.declaration("tracking-photo-removal")
        self.evidence_enabled = False
        self.assertEqual(self.validate(declaration), 1)
        self.evidence_enabled = True
        placeholders = {key: "a" * 64 for key in declaration["bindings"]}
        self.assertEqual(self.validate({**declaration, "bindings": placeholders}), 1)
        evidence = json.loads(self.evidence_path.read_text())
        evidence["bindings"]["sample_id"] = "a different sample"
        self.evidence_path.write_text(json.dumps(evidence))
        os.chmod(self.evidence_path, 0o600)
        self.assertEqual(self.validate(declaration), 1)


class BoundedLegacyProofTarget(BoundedAcceptanceTarget):
    def setUp(self):
        super().setUp()
        self.declaration.update({
            "schema_version": 3,
            "scope": "hts-bounded-synthetic-legacy-proof",
            "routes": copy.deepcopy(TARGET.LEGACY_PROOF_ROUTES),
            "limits": copy.deepcopy(TARGET.LEGACY_PROOF_LIMITS),
            "legacy_proof": {**TARGET.LEGACY_PROOF_BOUNDS,
                             "description_prefix": self.declaration["fixture_prefix"]},
        })

    def test_legacy_bounds_are_exact_and_type_strict(self):
        for name, original in self.declaration["legacy_proof"].items():
            changes = [True, None, "unreviewed"]
            if type(original) in (int, float):
                changes += [original + 1, 0]
            for changed in changes:
                if type(changed) is type(original) and changed == original:
                    continue
                with self.subTest(name=name, value=changed):
                    candidate = copy.deepcopy(self.declaration)
                    candidate["legacy_proof"][name] = changed
                    self.assertEqual(self.validate(candidate), 1)

    def test_no_generic_chat_shadow_or_fixture_mutation_routes(self):
        for route in ["POST /api/openrouter/chat", "POST /api/hts-rag/classify",
                      "POST /createRfqItem", "POST /updateRfqItem", "POST /arbitrary"]:
            candidate = copy.deepcopy(self.declaration)
            candidate["routes"].append(route)
            self.assertEqual(self.validate(candidate), 1)

    def test_new_total_bounds_cannot_expand_or_change_type(self):
        for name in ("maximum_total_provider_turns", "maximum_total_cost_usd",
                     "maximum_new_fixtures", "maximum_new_containers"):
            for changed in [True, None, -1, self.declaration["limits"][name] + 1]:
                candidate = copy.deepcopy(self.declaration)
                candidate["limits"][name] = changed
                self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["legacy_proof"]["maximum_output_tokens"] = 512.0
        self.assertEqual(self.validate(candidate), 1)

    def test_profiles_cannot_mix_and_prefix_must_match(self):
        for field, value in [("schema_version", 2),
                             ("scope", "hts-bounded-synthetic-acceptance"),
                             ("routes", TARGET.ACCEPTANCE_ROUTES)]:
            self.assertEqual(self.validate({**self.declaration, field: value}), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["legacy_proof"]["description_prefix"] = "AI-QA-20261105-other-"
        self.assertEqual(self.validate(candidate), 1)


class BoundedLegacyEnvelopeTarget(BoundedLegacyProofTarget):
    def setUp(self):
        super().setUp()
        self.declaration.update(
            schema_version=4,
            scope="hts-bounded-synthetic-legacy-envelope-proof",
            prior_usage={"provider_calls": 2, "actual_cost_usd": 0.02,
                         "snapshot_sha256": "a" * 64,
                         "source": "session-provider-usage-verified"},
            limits={**copy.deepcopy(TARGET.LEGACY_PROOF_LIMITS),
                    "maximum_total_provider_turns": 11,
                    "maximum_provider_turns_per_fixture": 11,
                    "maximum_total_cost_usd": 10},
            legacy_proof={**TARGET.LEGACY_ENVELOPE_BOUNDS,
                          "description_prefix": self.declaration["fixture_prefix"]},
        )

    def test_aggregate_is_exactly_verified_prior_plus_nine_not_http_count(self):
        self.assertEqual(self.validate(self.declaration), 0)
        for field in ["maximum_total_provider_turns", "maximum_provider_turns_per_fixture"]:
            for value in [1, 3, 9, 10, 12, 11.0, True]:
                candidate = copy.deepcopy(self.declaration)
                candidate["limits"][field] = value
                self.assertEqual(self.validate(candidate), 1)

    def test_prior_usage_requires_complete_typed_hash_bound_receipt_declaration(self):
        for field, values in {
            "provider_calls": [-1, True, 2.0, "2", None],
            "actual_cost_usd": [-0.1, True, "0.02", None, float("nan"), float("inf"), 10 ** 1000],
            "snapshot_sha256": ["unknown", "A" * 64, True, None],
            "source": ["estimated", "client-reported", None],
        }.items():
            for value in values:
                with self.subTest(field=field, value=value):
                    candidate = copy.deepcopy(self.declaration)
                    candidate["prior_usage"][field] = value
                    self.assertEqual(self.validate(candidate), 1)
        for field in self.declaration["prior_usage"]:
            candidate = copy.deepcopy(self.declaration)
            del candidate["prior_usage"][field]
            self.assertEqual(self.validate(candidate), 1)

    def test_cumulative_ten_dollar_cap_reserves_the_full_request_upper_risk(self):
        candidate = copy.deepcopy(self.declaration)
        candidate["prior_usage"]["actual_cost_usd"] = 6.77
        self.assertEqual(self.validate(candidate), 0)
        for prior in [6.770001, 9.99, 10]:
            candidate["prior_usage"]["actual_cost_usd"] = prior
            self.assertEqual(self.validate(candidate), 1)

    def test_old_version_cannot_claim_the_larger_internal_envelope(self):
        self.assertEqual(self.validate({**self.declaration, "schema_version": 3}), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["prior_usage"]["extra"] = "unreviewed"
        self.assertEqual(self.validate(candidate), 1)


class FrozenEvaluationTarget(ClosedRecoveryTarget):
    def setUp(self):
        super().setUp()
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "-c", "user.name=Test",
                        "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", "base"], check=True)
        head = subprocess.check_output(["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True).strip()
        self.declaration = {
            **copy.deepcopy(TARGET.TARGET), "schema_version": 5,
            "issue": "https://github.com/popcre/designflow-backend/issues/278",
            "scope": "hts-frozen-r9-diagnostic-evaluation", "routes": TARGET.FROZEN_ROUTES,
            "frozen": {"membership_sha256": TARGET.FROZEN_HASH, "maximum_items": 83,
                       "common_ledger": "git-common-dir:hts-r9-frozen-live-eval.json",
                       "single_run": True, "resume_existing_only": True},
            "limits": {**TARGET.FROZEN_LIMITS, "maximum_session_provider_calls": 8237,
                       "minimum_start_credit_usd": 8.75},
            "provider": TARGET.FROZEN_PROVIDER,
            "executor": "scripts/hts-live-holdout-eval.js",
            "prior_usage": {"reported_provider_calls": 5, "provider_calls_upper_bound": 20,
                            "accounted_cost_usd": 0.25, "unobserved_cost_reserve_usd": 1,
                            "budget_baseline_usd": 1.25, "snapshot_sha256": "a" * 64,
                            "source": "session-provider-exposure-verified"},
            "bindings": {key: "b" * 64 for key in TARGET.FROZEN_BINDINGS},
            "source_head": head, "served_source": "c" * 40,
            "served_revision": "popcre-albert-core-sandbox-00001-test",
            "expires_at": BoundedAcceptanceTarget.expiry(hours=1),
        }

    def test_exact_real_cohort_profile_admitted_without_synthetic_relabeling(self):
        self.assertEqual(self.validate(self.declaration), 0)
        self.assertNotIn("fixture_prefix", self.declaration)
        self.assertFalse(self.declaration["limits"]["hard_cost_ceiling"])

    def test_frozen_lifetime_is_bounded_to_72_hours_without_renewal(self):
        now = datetime.datetime(2026, 11, 5, 12, tzinfo=datetime.timezone.utc)
        class FixedDatetime(datetime.datetime):
            @classmethod
            def now(cls, tz=None):
                return now
        with patch.object(TARGET.datetime, "datetime", FixedDatetime):
            for seconds, expected in [(72 * 3600, 0), (72 * 3600 + 1, 1), (0, 1)]:
                expiry = (now + datetime.timedelta(seconds=seconds)).strftime("%Y-%m-%dT%H:%M:%SZ")
                self.assertEqual(self.validate({**self.declaration, "expires_at": expiry}), expected)

    def test_every_frozen_binding_is_required_and_typed(self):
        for key in TARGET.FROZEN_BINDINGS:
            for bad in [None, True, "x" * 64, "A" * 64, "a" * 63]:
                candidate = copy.deepcopy(self.declaration)
                candidate["bindings"][key] = bad
                self.assertEqual(self.validate(candidate), 1)
            candidate = copy.deepcopy(self.declaration)
            del candidate["bindings"][key]
            self.assertEqual(self.validate(candidate), 1)

    def test_routes_and_frozen_membership_cannot_be_broadened(self):
        for field, bad in [("membership_sha256", "a" * 64), ("maximum_items", 84),
                           ("single_run", False), ("resume_existing_only", False),
                           ("common_ledger", "/tmp/new-ledger")]:
            candidate = copy.deepcopy(self.declaration)
            candidate["frozen"][field] = bad
            self.assertEqual(self.validate(candidate), 1)
        for route in ["POST /api/hts-rag/jobs/:id/answer", "PUT /api/hts-rag/items/:id/facts", "POST /addRfqItem"]:
            self.assertEqual(self.validate({**self.declaration, "routes": TARGET.FROZEN_ROUTES + [route]}), 1)

    def test_observed_stop_is_distinct_from_exposure_and_dynamic_credit(self):
        for field, bad in [("maximum_session_provider_calls", 7470),
                           ("minimum_start_credit_usd", 42.27), ("minimum_start_credit_usd", 10),
                           ("maximum_authorized_exposure_usd", 10), ("hard_cost_ceiling", True),
                           ("maximum_inflight_inquiries", 2), ("owner_answers", True),
                           ("maximum_provider_calls_per_inquiry", 9), ("maximum_attempts_per_job", 1),
                           ("cost_basis", "provider-invoice"), ("compression_billing", "included"),
                           ("item_writes", True), ("learning", True), ("ambiguous_post_retry", True)]:
            candidate = copy.deepcopy(self.declaration)
            candidate["limits"][field] = bad
            self.assertEqual(self.validate(candidate), 1)

    def test_unknown_prior_or_zero_remaining_credit_is_refused(self):
        for key, bad in [("reported_provider_calls", True), ("reported_provider_calls", -1),
                         ("reported_provider_calls", 21), ("provider_calls_upper_bound", True),
                         ("provider_calls_upper_bound", -1), ("provider_calls_upper_bound", 10**1000),
                         ("accounted_cost_usd", True), ("accounted_cost_usd", -1),
                         ("accounted_cost_usd", 10**1000),
                         ("accounted_cost_usd", float("nan")), ("accounted_cost_usd", float("inf")),
                         ("unobserved_cost_reserve_usd", True), ("unobserved_cost_reserve_usd", -1),
                         ("unobserved_cost_reserve_usd", float("inf")),
                         ("budget_baseline_usd", True), ("budget_baseline_usd", 10),
                         ("budget_baseline_usd", 9.999999999), ("budget_baseline_usd", 0.25),
                         ("snapshot_sha256", "unverified"), ("source", "estimated")]:
            candidate = copy.deepcopy(self.declaration)
            candidate["prior_usage"][key] = bad
            self.assertEqual(self.validate(candidate), 1)

    def test_exposure_receipt_is_exact_and_never_relabels_reported_usage_as_total(self):
        for key in self.declaration["prior_usage"]:
            candidate = copy.deepcopy(self.declaration)
            del candidate["prior_usage"][key]
            self.assertEqual(self.validate(candidate), 1)
        for prior in [
                {"provider_calls": 5, "actual_cost_usd": 0.25,
                 "snapshot_sha256": "a" * 64, "source": "session-provider-usage-verified"},
                {**self.declaration["prior_usage"], "extra": "unreviewed"}]:
            self.assertEqual(self.validate({**self.declaration, "prior_usage": prior}), 1)

    def test_budget_baseline_binds_sum_and_positive_remaining_credit(self):
        for accounted, reserve, baseline in [(0.25, 1, 0.25), (9, 1, 10),
                                               (1e308, 1e308, 1e308), (9.999999999, 0, 10)]:
            candidate = copy.deepcopy(self.declaration)
            candidate["prior_usage"].update(accounted_cost_usd=accounted,
                unobserved_cost_reserve_usd=reserve, budget_baseline_usd=baseline)
            self.assertEqual(self.validate(candidate), 1)

    def test_identity_expiry_provider_and_old_profile_guards_remain_closed(self):
        for key, bad in [("served_source", "HEAD"), ("served_revision", "production"),
                         ("source_head", "f" * 40), ("expires_at", BoundedAcceptanceTarget.expiry(seconds=-1)),
                         ("issue", "https://github.com/popcre/designflow-backend/issues/94"),
                         ("fixture_prefix", "AI-QA-20261105-fake-"), ("schema_version", 4)]:
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["provider"]["model"] = "unapproved-model"
        self.assertEqual(self.validate(candidate), 1)


class FrozenOperationalContinuationTarget(FrozenEvaluationTarget):
    def setUp(self):
        super().setUp()
        self.declaration.update(schema_version=6, scope="hts-frozen-r9-operational-continuation")
        self.declaration["operational_continuation"] = {
            "purpose": "pre-provider-immutable-input-repair", "receipt_sha256": "1" * 64,
            "original_ledger_sha256": "2" * 64, "original_admission_sha256": "3" * 64,
            "original_manifest_sha256": "4" * 64, "original_readiness_sha256": "5" * 64,
            "original_runner_sha256": "6" * 64, "original_served_source": "d" * 40,
            "original_served_revision": "popcre-albert-core-sandbox-00000-original",
            "original_served_digest": "sha256:" + "7" * 64,
            "original_expires_at": self.declaration["expires_at"], "original_schema_version": 5,
        }

    def test_frozen_lifetime_is_bounded_to_72_hours_without_renewal(self):
        # The existing v5 72-hour boundary tests remain unchanged. V6 additionally
        # requires the original expiry, rather than granting another lifetime.
        for key in ("expires_at", "original_expires_at"):
            candidate = copy.deepcopy(self.declaration)
            if key == "expires_at":
                candidate[key] = BoundedAcceptanceTarget.expiry(hours=2)
            else:
                candidate["operational_continuation"][key] = BoundedAcceptanceTarget.expiry(hours=2)
            self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["expires_at"] = candidate["operational_continuation"]["original_expires_at"] = BoundedAcceptanceTarget.expiry(hours=73)
        self.assertEqual(self.validate(candidate), 1)

    def test_every_original_epoch_binding_is_required_and_typed(self):
        for key in self.declaration["operational_continuation"]:
            candidate = copy.deepcopy(self.declaration)
            del candidate["operational_continuation"][key]
            self.assertEqual(self.validate(candidate), 1)
            for bad in (None, True, [], {}):
                candidate = copy.deepcopy(self.declaration)
                candidate["operational_continuation"][key] = bad
                self.assertEqual(self.validate(candidate), 1)

    def test_original_hash_source_and_digest_bindings_reject_malformed_values(self):
        for key in ("receipt_sha256", "original_ledger_sha256", "original_admission_sha256",
                    "original_manifest_sha256", "original_readiness_sha256", "original_runner_sha256"):
            for bad in ("A" * 64, "a" * 63, "x" * 64):
                candidate = copy.deepcopy(self.declaration)
                candidate["operational_continuation"][key] = bad
                self.assertEqual(self.validate(candidate), 1)
        for key, bad in (("original_served_source", "HEAD"), ("original_served_source", "A" * 40),
                         ("original_served_revision", "production"), ("original_served_digest", "7" * 64)):
            candidate = copy.deepcopy(self.declaration)
            candidate["operational_continuation"][key] = bad
            self.assertEqual(self.validate(candidate), 1)

    def test_no_chaining_general_failure_exception_or_failed_retry(self):
        for key, bad in (("original_schema_version", 6), ("original_schema_version", 5.0),
                         ("purpose", "any-operational-error"), ("maximum_transitions", 2),
                         ("retry_failed_inquiry", True), ("reset_ledger", True)):
            candidate = copy.deepcopy(self.declaration)
            candidate["operational_continuation"][key] = bad
            self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["routes"] += ["POST /api/hts-rag/jobs/:id/retry"]
        self.assertEqual(self.validate(candidate), 1)

    def test_new_runner_and_source_are_required(self):
        for key, value in (("original_runner_sha256", self.declaration["bindings"]["runner_sha256"]),
                           ("original_served_source", self.declaration["served_source"])):
            candidate = copy.deepcopy(self.declaration)
            candidate["operational_continuation"][key] = value
            self.assertEqual(self.validate(candidate), 1)
        for bad in (None, True, [], "not-bindings"):
            self.assertEqual(self.validate({**self.declaration, "bindings": bad}), 1)

    def test_schema_scope_and_original_v5_are_not_mixed(self):
        for key, bad in (("schema_version", 6.0), ("schema_version", True),
                         ("scope", "hts-frozen-r9-diagnostic-evaluation")):
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)
        original = copy.deepcopy(self.declaration)
        original.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation")
        self.assertEqual(self.validate(original), 1)
        del original["operational_continuation"]
        self.assertEqual(self.validate(original), 0)


class FrozenJsonLiteralContinuationTarget(FrozenOperationalContinuationTarget):
    def setUp(self):
        super().setUp()
        self.declaration.update(schema_version=7, scope="hts-frozen-r9-json-literal-operational-continuation")
        self.declaration["operational_continuation"].update(
            purpose="pre-snapshot-json-literal-bind-repair", original_schema_version=6)

    def test_no_chaining_general_failure_exception_or_failed_retry(self):
        for key, bad in (("original_schema_version", 5), ("original_schema_version", 7),
                         ("original_schema_version", 6.0), ("purpose", "pre-provider-immutable-input-repair"),
                         ("purpose", "any-operational-error"), ("maximum_transitions", 3),
                         ("retry_failed_inquiry", True), ("reset_ledger", True)):
            candidate = copy.deepcopy(self.declaration)
            candidate["operational_continuation"][key] = bad
            self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["routes"] += ["POST /api/hts-rag/jobs/:id/retry"]
        self.assertEqual(self.validate(candidate), 1)

    def test_schema_scope_and_original_v5_are_not_mixed(self):
        for key, bad in (("schema_version", 7.0), ("schema_version", True),
                         ("schema_version", 6), ("scope", "hts-frozen-r9-operational-continuation")):
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)
        original = copy.deepcopy(self.declaration)
        original.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation")
        self.assertEqual(self.validate(original), 1)
        del original["operational_continuation"]
        self.assertEqual(self.validate(original), 0)


class FrozenPrepackIdentityContinuationTarget(FrozenJsonLiteralContinuationTarget):
    def setUp(self):
        super().setUp()
        self.declaration.update(schema_version=8, scope="hts-frozen-r9-prepack-identity-operational-continuation")
        self.declaration["operational_continuation"].update(
            purpose="prepack-item-identity-join-repair", original_schema_version=7)

    def test_no_chaining_general_failure_exception_or_failed_retry(self):
        for key, bad in (("original_schema_version", 5), ("original_schema_version", 6),
                         ("original_schema_version", 8), ("original_schema_version", 7.0),
                         ("purpose", "pre-snapshot-json-literal-bind-repair"),
                         ("purpose", "pre-provider-immutable-input-repair"),
                         ("purpose", "any-operational-error"), ("maximum_transitions", 4),
                         ("retry_failed_inquiry", True), ("reset_ledger", True)):
            candidate = copy.deepcopy(self.declaration)
            candidate["operational_continuation"][key] = bad
            self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration)
        candidate["routes"] += ["POST /api/hts-rag/jobs/:id/retry"]
        self.assertEqual(self.validate(candidate), 1)

    def test_schema_scope_and_original_v5_are_not_mixed(self):
        for key, bad in (("schema_version", 8.0), ("schema_version", True),
                         ("schema_version", 7), ("scope", "hts-frozen-r9-json-literal-operational-continuation")):
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)
        original = copy.deepcopy(self.declaration)
        original.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation")
        self.assertEqual(self.validate(original), 1)
        del original["operational_continuation"]
        self.assertEqual(self.validate(original), 0)



class DiagnosticMetadataCloseout(unittest.TestCase):
    validate = ClosedRecoveryTarget.validate

    def setUp(self):
        ClosedRecoveryTarget.setUp(self)
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "-c", "user.name=Test", "-c",
                        "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", "fixture"], check=True)
        head = subprocess.check_output(["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True).strip()
        self.value = {**copy.deepcopy(TARGET.TARGET), "schema_version": 9,
            "issue": "https://github.com/popcre/designflow-backend/issues/278",
            "scope": "hts-frozen-r9-diagnostic-metadata-closeout",
            "routes": ["POST /api/hts-rag/jobs/diagnostic-tags"],
            "executor": "scripts/hts-diagnostic-inquiry-tags.js",
            "authority": "verified-admin-single-stored-owner-sandbox-only",
            "scenario": "evaluation-mark", "snapshot_state": "captured",
            "limits": {**TARGET.DIAGNOSTIC_TAG_COMMON_LIMITS, **TARGET.DIAGNOSTIC_TAG_SCENARIOS["evaluation-mark"]},
            "forbidden": TARGET.TARGET["forbidden"] + ["provider-call", "new-inquiry", "answer", "retry"],
            "source_head": head, "served_source": head,
            "served_revision": "popcre-albert-core-sandbox-synthetic",
            "served_digest": "sha256:" + "a" * 64,
            "expires_at": (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=1)).strftime("%Y-%m-%dT%H:%M:%SZ"),
            "target_count": 2,
            "bindings": {key: "b" * 64 for key in TARGET.DIAGNOSTIC_TAG_BINDINGS}}

    def test_exact_zero_provider_metadata_only_target(self):
        self.assertEqual(self.validate(self.value), 0)

    def test_scenarios_are_closed_and_honest(self):
        for scenario, limits in TARGET.DIAGNOSTIC_TAG_SCENARIOS.items():
            value = copy.deepcopy(self.value)
            value.update(scenario=scenario, limits={**TARGET.DIAGNOSTIC_TAG_COMMON_LIMITS, **limits})
            value["target_count"] = 1
            if scenario == "inspect":
                value["snapshot_state"] = "not-yet-captured"
                value["bindings"]["snapshot_sha256"] = None
            self.assertEqual(self.validate(value), 0)
            for key in ["maximum_state_changes", "maximum_metadata_reads", "state_sequence"]:
                bad = copy.deepcopy(value); bad["limits"][key] = None
                self.assertEqual(self.validate(bad), 1)
            if scenario == "synthetic-roundtrip":
                value["target_count"] = 2
                self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.value); value["scenario"] = "arbitrary"
        self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.value); value["snapshot_state"] = "not-yet-captured"
        self.assertEqual(self.validate(value), 1)

    def test_count_is_strict_and_bounded(self):
        for count in [0, 84, True, 1.0, "2", None]:
            with self.subTest(count=count):
                value = copy.deepcopy(self.value); value["target_count"] = count
                self.assertEqual(self.validate(value), 1)
        for count in [1, 83]:
            value = copy.deepcopy(self.value); value["target_count"] = count
            self.assertEqual(self.validate(value), 0)

    def test_all_bindings_required_exact_and_private_opaque(self):
        for key in TARGET.DIAGNOSTIC_TAG_BINDINGS:
            for bad in [None, "a" * 63, "A" * 64, "private-id"]:
                value = copy.deepcopy(self.value); value["bindings"][key] = bad
                self.assertEqual(self.validate(value), 1)
            value = copy.deepcopy(self.value); del value["bindings"][key]
            self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.value); value["bindings"]["extra"] = "a" * 64
        self.assertEqual(self.validate(value), 1)

    def test_no_authority_route_or_budget_expansion(self):
        for key, bad in [("schema_version", 8), ("authority", "owner"),
                         ("api_origin", "https://api.designflow.app/api/core"),
                         ("scope", "general-metadata"), ("executor", "other.js"),
                         ("routes", ["POST /api/hts-rag/jobs"]),
                         ("forbidden", [])]:
            value = copy.deepcopy(self.value); value[key] = bad
            self.assertEqual(self.validate(value), 1)
        for key in self.value["limits"]:
            value = copy.deepcopy(self.value); value["limits"][key] = None
            self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.value); value["provider"] = {"model": "anything"}
        self.assertEqual(self.validate(value), 1)

    def test_source_digest_and_expiry_fail_closed(self):
        for key, bad in [("source_head", "f" * 40), ("served_source", "c" * 40),
                         ("served_digest", "mutable:latest"), ("served_revision", "production"),
                         ("expires_at", "2020-01-01T00:00:00Z"),
                         ("expires_at", (datetime.datetime.now(datetime.timezone.utc) + datetime.timedelta(hours=25)).strftime("%Y-%m-%dT%H:%M:%SZ"))]:
            value = copy.deepcopy(self.value); value[key] = bad
            self.assertEqual(self.validate(value), 1)



class CommonSenseDevelopmentProof(ClosedRecoveryTarget):
    def setUp(self):
        super().setUp()
        subprocess.run(["git", "init", "-q", str(self.root)], check=True)
        subprocess.run(["git", "-C", str(self.root), "-c", "user.name=Test",
                        "-c", "user.email=test@example.invalid", "commit", "--allow-empty", "-qm", "base"], check=True)
        head = subprocess.check_output(["git", "-C", str(self.root), "rev-parse", "HEAD"], text=True).strip()
        self.declaration = {
            **copy.deepcopy(TARGET.TARGET), "schema_version": 11,
            "issue": "https://github.com/popcre/designflow-backend/issues/278",
            "scope": "hts-common-sense-development-proof",
            "executor": "scripts/hts-common-sense-dev-proof.js",
            "fixture_prefix": "AI-QA-20261106-common-sense-", "actor_id": 77,
            "case_ids": ["CS01", "CS02", "CS03", "CS04", "CS05", "CS06", "CQ01", "CS07"],
            "routes": ["POST /findUserLoginInfo", "POST /api/hts-rag/jobs",
                       "GET /api/hts-rag/jobs/:id", "GET /api/admin/model-pool/key-attestation"],
            "direct_routes": ["POST https://openrouter.ai/api/v1/chat/completions"],
            "provider": {"model": "openai/gpt-6-luna-20260922", "api": "openrouter",
                         "reasoning_effort": "high", "maximum_output_tokens": 32768,
                         "maximum_context_tokens": 1050000, "provider_retry": False,
                         "billable_tools": False},
            "limits": copy.deepcopy(TARGET.COMMON_SENSE_DEV_LIMITS),
            "forbidden": TARGET.TARGET["forbidden"] + ["provider-retry", "billable-tools",
                "requester-answer", "manual-retry", "real-item-write", "master-data-write", "new-infrastructure"],
            "source_head": head, "served_source": head,
            "served_revision": "popcre-albert-core-sandbox-00001-invented",
            "served_digest": "sha256:" + "a" * 64,
            "expires_at": BoundedAcceptanceTarget.expiry(hours=0.5),
            "bindings": {key: "b" * 64 for key in TARGET.COMMON_SENSE_DEV_BINDINGS},
        }
        self.declaration["bindings"]["fixture_sha256"] = "1abecaf37857b960c55cf9bff5b60205f57ef28f4b245c2b4aac754fbbd6eed4"

    def test_exact_independent_development_profile(self):
        self.assertEqual(self.validate(self.declaration), 0)

    def test_all_top_level_fields_are_closed_and_required(self):
        for key in self.declaration:
            candidate = copy.deepcopy(self.declaration); del candidate[key]
            with self.subTest(key=key):
                self.assertEqual(self.validate(candidate), 1)
        self.assertEqual(self.validate({**self.declaration, "extra": True}), 1)

    def test_every_limit_is_exact_typed_and_cannot_expand(self):
        for key, original in self.declaration["limits"].items():
            for bad in [None, True, "unbounded", float("inf"), float("nan")]:
                if type(bad) is type(original) and bad == original:
                    continue
                candidate = copy.deepcopy(self.declaration); candidate["limits"][key] = bad
                with self.subTest(key=key, bad=bad):
                    self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration); candidate["limits"]["maximum_total_provider_calls"] = 125
        self.assertEqual(self.validate(candidate), 1)

    def test_every_binding_is_required_sha_and_no_extra_key(self):
        for key in self.declaration["bindings"]:
            for bad in [None, "", "a" * 63, True, 1]:
                candidate = copy.deepcopy(self.declaration); candidate["bindings"][key] = bad
                self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration); candidate["bindings"]["extra"] = "b" * 64
        self.assertEqual(self.validate(candidate), 1)
        candidate = copy.deepcopy(self.declaration); candidate["bindings"]["fixture_sha256"] = "c" * 64
        self.assertEqual(self.validate(candidate), 1)

    def test_provider_actor_case_and_prefix_cannot_change(self):
        for key, bad in [("actor_id", 74), ("actor_id", True), ("actor_id", 77.0),
                         ("fixture_prefix", "AI-QA-20261106-other-"),
                         ("case_ids", ["CS01"]), ("executor", "scripts/other.js")]:
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)
        for key, bad in [("model", "other"), ("api", "other"), ("reasoning_effort", "none"),
                         ("maximum_output_tokens", 512), ("maximum_context_tokens", 1050001),
                         ("provider_retry", True), ("billable_tools", True)]:
            candidate = copy.deepcopy(self.declaration); candidate["provider"][key] = bad
            self.assertEqual(self.validate(candidate), 1)

    def test_no_other_origin_route_auth_answer_retry_apply_or_private_service(self):
        for key, bad in [("api_origin", "https://wrong.invalid"), ("service", "production"),
                         ("routes", self.declaration["routes"] + ["POST /api/hts-rag/jobs/:id/answer"]),
                         ("direct_routes", ["POST https://openrouter.ai/api/v1/other"]),
                         ("forbidden", []), ("auth_routes", ["POST /findUserLoginInfo"])]:
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)

    def test_source_digest_revision_and_sixty_minute_expiry(self):
        for key, bad in [("served_source", "c" * 40), ("source_head", "c" * 40),
                         ("served_digest", "sha256:short"), ("served_revision", "private-00001"),
                         ("expires_at", BoundedAcceptanceTarget.expiry(hours=1.1)),
                         ("expires_at", BoundedAcceptanceTarget.expiry(hours=-1))]:
            self.assertEqual(self.validate({**self.declaration, key: bad}), 1)

    def test_exact_sixty_minute_boundary_and_unrelated_source(self):
        now = datetime.datetime(2026, 11, 6, 12, tzinfo=datetime.timezone.utc)
        class FixedDatetime(datetime.datetime):
            @classmethod
            def now(cls, tz=None):
                return now
        with patch.object(TARGET.datetime, "datetime", FixedDatetime):
            for seconds, expected in [(3600, 0), (3601, 1), (0, 1), (-1, 1)]:
                expiry = (now + datetime.timedelta(seconds=seconds)).strftime("%Y-%m-%dT%H:%M:%SZ")
                self.assertEqual(self.validate({**self.declaration, "expires_at": expiry}), expected)
        self.assertEqual(self.validate({**self.declaration, "source_head": "c" * 40,
                                        "served_source": "c" * 40}), 1)

    def test_auth_and_key_metadata_do_not_expand_to_other_admin_actions(self):
        for route in ["POST /api/admin/model-pool/key-attestation", "GET /api/admin/model-pool",
                      "GET /api/admin/users", "POST /findUserLoginInfo/retry"]:
            candidate = copy.deepcopy(self.declaration); candidate["routes"].append(route)
            self.assertEqual(self.validate(candidate), 1)
        for key, bad in [("maximum_auth_attempts", 2), ("maximum_key_attestation_reads", 3),
                         ("maximum_credit_metadata_http_requests", 5)]:
            candidate = copy.deepcopy(self.declaration); candidate["limits"][key] = bad
            self.assertEqual(self.validate(candidate), 1)


class PrivateImmutableRuntimeContinuation(unittest.TestCase):
    BOUND_ORIGIN = TARGET.PRIVATE_RUNTIME_ORIGIN
    validate = ClosedRecoveryTarget.validate
    ORIGIN = "https://popcre-albert-hts-r9-01a1ab99-synthetic-ue.a.run.app"

    def setUp(self):
        seed = FrozenOperationalContinuationTarget("test_exact_real_cohort_profile_admitted_without_synthetic_relabeling")
        seed.setUp(); self.addCleanup(seed.doCleanups)
        self.root, self.path = seed.root, seed.path
        self.declaration = copy.deepcopy(seed.declaration)
        value = self.declaration
        value.update(schema_version=10, scope="hts-frozen-r9-private-immutable-runtime-continuation",
                     tool_source=value["source_head"], service=TARGET.PRIVATE_RUNTIME_SERVICE,
                     api_origin=self.ORIGIN,
                     served_revision=TARGET.PRIVATE_RUNTIME_SERVICE + "-00001-synthetic",
                     served_digest="sha256:" + "8" * 64,
                     auth_routes=[{"method": "POST", "path": "/findUserLoginInfo"}],
                     auth_limits={"max_application_refreshes": 8})
        value["operational_continuation"].update(original_schema_version=8, purpose="private-immutable-runtime-isolation")
        value["private_runtime"] = {"proof_sha256": "9" * 64, "semantic_proof_sha256": "a" * 64,
            "server_source": value["served_source"], "server_digest": value["served_digest"],
            "project_id": "lithe-breaker-323913", "region": "us-east4",
            "service_name": TARGET.PRIVATE_RUNTIME_SERVICE, "origin": self.ORIGIN,
            "queue_name": "hts-r9-01a1ab99", "lane": "r9-01a1ab99",
            "actor_sha256": "b" * 64, "process_role": "isolated-hts"}
        bound = patch.object(TARGET, "PRIVATE_RUNTIME_ORIGIN", self.ORIGIN)
        bound.start(); self.addCleanup(bound.stop)

    def test_synthetic_bound_shape_admits_only_after_origin_is_bound(self):
        self.assertEqual(self.validate(self.declaration), 0)
        with patch.object(TARGET, "PRIVATE_RUNTIME_ORIGIN", None):
            self.assertEqual(self.validate(self.declaration), 1)

    def test_actual_observed_origin_is_fixed_and_predicted_alias_is_not_admitted(self):
        actual = self.BOUND_ORIGIN
        self.assertEqual(actual, "https://popcre-albert-hts-r9-01a1ab99-mi7si7t62a-uk.a.run.app")
        with patch.object(TARGET, "PRIVATE_RUNTIME_ORIGIN", actual):
            value = copy.deepcopy(self.declaration)
            value["api_origin"] = value["private_runtime"]["origin"] = actual
            self.assertEqual(self.validate(value), 0)
            value["api_origin"] = value["private_runtime"]["origin"] = "https://popcre-albert-hts-r9-01a1ab99-677598988032.us-east4.run.app"
            self.assertEqual(self.validate(value), 1)

    def test_no_fifth_epoch_or_expiry_renewal(self):
        for field, bad in [("original_schema_version", 10), ("original_schema_version", 9),
                           ("original_schema_version", 8.0), ("purpose", "any-routing-change"),
                           ("original_expires_at", BoundedAcceptanceTarget.expiry(hours=2))]:
            value = copy.deepcopy(self.declaration); value["operational_continuation"][field] = bad
            self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.declaration); value["expires_at"] = BoundedAcceptanceTarget.expiry(hours=2)
        self.assertEqual(self.validate(value), 1)

    def test_all_twelve_parent_fields_required_and_new_runner(self):
        for field in TARGET.CONTINUATION_FIELDS:
            value = copy.deepcopy(self.declaration); del value["operational_continuation"][field]
            self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.declaration)
        value["bindings"]["runner_sha256"] = value["operational_continuation"]["original_runner_sha256"]
        self.assertEqual(self.validate(value), 1)

    def test_exact_resource_scope_and_actual_source_digest_congruence(self):
        for field, bad in [("project_id", "other-project"), ("region", "us-central1"),
                           ("service_name", "public-service"), ("origin", "https://other.run.app"),
                           ("queue_name", "default"), ("lane", "public"), ("process_role", "api"),
                           ("server_source", "f" * 40), ("server_digest", "sha256:" + "f" * 64),
                           ("proof_sha256", "unverified"), ("semantic_proof_sha256", None),
                           ("actor_sha256", "wrong-actor")]:
            value = copy.deepcopy(self.declaration); value["private_runtime"][field] = bad
            self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.declaration); value["private_runtime"]["extra"] = True
        self.assertEqual(self.validate(value), 1)

    def test_origin_service_and_tool_pins_cannot_drift(self):
        for field, bad in [("tool_source", "f" * 40), ("service", "public-service"),
                           ("api_origin", self.ORIGIN + "/api/core"),
                           ("served_revision", "popcre-albert-core-sandbox-00001-test"),
                           ("served_digest", "latest"), ("source_head", "f" * 40)]:
            self.assertEqual(self.validate({**self.declaration, field: bad}), 1)

    def test_auth_refresh_is_zero_model_fixed_route_and_bounded(self):
        for routes in [[{"method": "GET", "path": "/findUserLoginInfo"}],
                       [{"method": "POST", "path": "/chat"}], [],
                       [{"method": "POST", "path": "/findUserLoginInfo", "origin": "other"}]]:
            self.assertEqual(self.validate({**self.declaration, "auth_routes": routes}), 1)
        for bad in [9, True, 8.0, 0]:
            self.assertEqual(self.validate({**self.declaration, "auth_limits": {"max_application_refreshes": bad}}), 1)

    def test_original_provider_budget_membership_and_routes_unchanged(self):
        for field, bad in [("owner_answers", 1), ("maximum_initial_inquiries", 84),
                           ("maximum_authorized_exposure_usd", 50), ("ambiguous_post_retry", True)]:
            value = copy.deepcopy(self.declaration); value["limits"][field] = bad
            self.assertEqual(self.validate(value), 1)
        for field, bad in [("model", "other"), ("rulings_only", False), ("billable_tools", True)]:
            value = copy.deepcopy(self.declaration); value["provider"][field] = bad
            self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.declaration); value["routes"] += ["POST /api/hts-rag/jobs/:id/retry"]
        self.assertEqual(self.validate(value), 1)
        value = copy.deepcopy(self.declaration); value["frozen"]["maximum_items"] = 84
        self.assertEqual(self.validate(value), 1)


if __name__ == "__main__":
    unittest.main()
