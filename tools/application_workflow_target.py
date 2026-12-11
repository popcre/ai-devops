"""Validate the one reviewed application-owned HTS sandbox workflow target.

This validates admission metadata, not HTTP execution. The caller must prove
live target identity immediately before requests and retain actual acceptance.
"""
import json
import pathlib
import datetime
import hashlib
import hmac
import math
import os
import re
import stat
import subprocess
import sys

TARGET = {
    "schema_version": 1,
    "repository": "popcre/designflow-backend",
    "issue": "https://github.com/popcre/designflow-backend/issues/94",
    "route": "authenticated-application-http",
    "api_origin": "https://api.alsand.designflow.app/api/core",
    "project": "lithe-breaker-323913",
    "region": "us-east4",
    "service": "popcre-albert-core-sandbox",
    "scope": "hts-non-operative-shadow-writes-provider-calls-learning-replay-retrieval",
    "routes": ["POST /api/cross/evidence", "POST /api/hts-rag/precheck-v2",
               "POST /api/hts-rag/shadow-classify",
               "GET /api/hts-rag/history", "GET /api/hts-rag/history/:id/turns"],
    "forbidden": ["sql", "schema", "cloud-mutation", "manual-promotion",
                  "runtime-flag-change", "rfq-apply-save", "production", "merge"],
}

# Preserve the original ordinary declaration. This second closed declaration
# admits one already-existing audited retry and the reads needed to verify it;
# it is not a configurable route allowlist or new administrator grant.
RECOVERY_TARGET = {
    **TARGET,
    "scope": "hts-non-operative-audited-retry-and-live-acceptance",
    "routes": TARGET["routes"] + [
        "GET /api/hts-rag/debate-runs/:id",
        "POST /api/hts-rag/debate-runs/:id/retry",
        "POST /getRFQItemById",
    ],
    "recovery": {
        "debate_run_id": "95d13e95-8901-40c5-8fd3-3fa4f6eb68fd",
        "maximum_requeues": 1,
        "rfq_item_id": 17543,
        "required_status": "dead_letter",
        "required_credit_state": "positive-verified",
        "required_eligible_backlog": 0,
        "before_snapshot": "immutable-full-run-provider-audit",
        "scheduler": "existing-automatic-bounded",
        "manual_drain": False,
    },
}

# Canonical SHA-256 of the sorted pair of original random determination IDs.
# The raw identifiers remain in the private evidence file. Renewing a manifest
# or generating a new HMAC key cannot substitute other sandbox records.
HTS_EIGHT_INTERVIEWS_RECOVERY_IDS = "88e3883ac74b206fe6971078edc32d44a0170245828965a385461dbbbf59f128"


# These time-limited declarations authorize only the existing DesignFlow
# sandbox proofs. The hashes bind private fixture IDs, recipient/group identity,
# and cleanup IDs without placing those identifiers in GitHub source.
DESIGNFLOW_QA_TARGETS = {
    "hts-eight-interviews": {
        **TARGET,
        "issue": "https://github.com/popcre/designflow-backend/issues/794",
        "scope": "hts-eight-interviews",
        "routes": ["POST /findUserLoginInfo", "POST /api/hts-rag/jobs",
                   "GET /api/hts-rag/jobs/:id", "POST /api/hts-rag/jobs/:id/answer"],
        "limits": {
            "maximum_fixtures": 8, "maximum_answers_per_fixture": 2,
            "maximum_job_creation_attempts_per_fixture": 1,
            "maximum_total_job_creation_attempts": 8,
            # The bound executor counts each POST before sending it and uses
            # read-only evidence to reconcile uncertainty. If reconciliation
            # fails, it stops. An uncertain POST never permits a retry.
            "uncertain_job_creation_policy": "reconcile-before-continuing-or-stop",
            "maximum_total_cost_usd": 10, "synthetic_only": True,
            "existing_records_read_only": True, "apply_classifications": False,
        },
        "private_binding_keys": ["actor_sha256", "case_records_sha256", "executor_sha256"],
    },
    "hts-eight-interviews-recovery": {
        **TARGET,
        "issue": "https://github.com/popcre/designflow-backend/issues/794",
        "scope": "hts-eight-interviews-recovery",
        "routes": ["POST /findUserLoginInfo", "GET /api/hts-rag/jobs/:id",
                   "POST /api/hts-rag/jobs/:id/retry"],
        "limits": {
            "maximum_determinations": 2,
            "maximum_retries_per_determination": 1,
            "maximum_total_retries": 2,
            "maximum_total_cost_usd": 10,
            "synthetic_only": True,
            "preserve_submitted_answers": True,
            "uncertain_retry_policy": "reconcile-without-reposting",
            "apply_classifications": False,
        },
        "private_binding_keys": ["actor_sha256", "determination_ids_sha256", "executor_sha256"],
    },
    "tracking-photo-removal": {
        "schema_version": 1,
        "repository": "popcre/designflow-tracking",
        "issue": "https://github.com/popcre/designflow-tracking/issues/214",
        "route": "authenticated-application-http",
        "api_origin": "https://api.sandbox-albert.designflow.app/api/tracking",
        "project": "lithe-breaker-323913",
        "region": "us-east4",
        "service": "popcre-albert-tracking-sandbox",
        "scope": "tracking-photo-removal",
        "routes": [
            "POST /sample/guided-create",
            "POST /sample/getPreSignedUrl",
            "POST /sample/setObjectPublic",
            "POST /sample/photos",
            "GET /sample/:id/photos",
            "DELETE /sample/photos/:attId",
            "POST /sample/qa-fixtures/cleanup",
        ],
        "limits": {
            "synthetic_only": True,
            "maximum_fixtures": 1,
            "maximum_photos": 1,
            "maximum_photo_delete_attempts": 3,
            "existing_records_read_only": True,
            "messages": False,
        },
        "forbidden": ["production", "direct-sql", "schema", "real-records",
                      "unlisted-route", "cleanup-outside-fixture"],
        "private_binding_keys": ["actor_sha256", "sample_id_sha256",
                                  "photo_id_sha256", "cleanup_ids_sha256"],
    },
    "tracking-reminder-retry": {
        "schema_version": 1,
        "repository": "popcre/designflow-tracking",
        "issue": "https://github.com/popcre/designflow-tracking/issues/212",
        "route": "authenticated-application-http",
        "api_origin": "https://api.sandbox-albert.designflow.app/api/tracking",
        "project": "lithe-breaker-323913",
        "region": "us-east4",
        "service": "popcre-albert-tracking-sandbox",
        "scope": "tracking-reminder-retry",
        "authorized_recipient": "u2giants@gmail.com",
        "routes": [
            "POST /prod-tracking/qa-fixtures",
            "POST /prod-tracking/qa-fixtures/:fixtureId/run",
            "POST /prod-tracking/qa-fixtures/:fixtureId/cleanup",
        ],
        "limits": {
            "synthetic_only": True,
            "maximum_fixtures": 1,
            "maximum_schedule_rows": 1,
            "maximum_factory_emails": 1,
            "maximum_simulated_rejections": 1,
            "maximum_retries": 1,
            "in_app_notifications_idempotent": True,
            "existing_records_read_only": True,
        },
        "forbidden": ["production", "direct-sql", "schema", "real-records",
                      "broad-overdue-scan", "unlisted-recipient", "cleanup-outside-fixture"],
        "private_binding_keys": ["actor_sha256", "order_id_sha256",
                                  "schedule_id_sha256", "recipient_sha256",
                                  "cleanup_ids_sha256"],
    },
    "item-master-teams-delivery": {
        "schema_version": 1,
        "repository": "popcre/designflow-item-master",
        "issue": "https://github.com/popcre/designflow-item-master/issues/262",
        "route": "authenticated-application-http",
        "api_origin": "https://api.sandbox-albert.designflow.app/api/item_master",
        "project": "lithe-breaker-323913",
        "region": "us-east4",
        "service": "popcre-albert-item-sandbox",
        "scope": "item-master-teams-delivery",
        "authorized_teams_group": "MasterData migration",
        "routes": [
            "POST /lib/createItem",
            "POST /detail/AddLicensingStatus",
            "POST /detail/UpdateLicensingStatus",
            "POST /detail/DeleteLicensingStatus",
        ],
        "limits": {
            "synthetic_only": True,
            "maximum_items": 1,
            "maximum_licensing_status_writes": 1,
            "maximum_teams_messages": 1,
            "maximum_email_recipients": 0,
            "email_fanout_suppressed": True,
            "test_prefix_required": True,
            "recipient_set_must_match": True,
            "existing_records_read_only": True,
        },
        "forbidden": ["production", "direct-sql", "schema", "real-records",
                      "unlisted-recipient", "unlisted-group", "cleanup-outside-fixture"],
        "private_binding_keys": ["actor_sha256", "item_id_sha256",
                                  "licensing_status_id_sha256", "teams_group_sha256",
                                  "recipient_set_sha256", "cleanup_ids_sha256"],
    },
    "item-master-teams-check": {
        "schema_version": 1,
        "repository": "popcre/designflow-item-master",
        "issue": "https://github.com/popcre/designflow-item-master/issues/262",
        "route": "authenticated-application-http",
        "api_origin": "https://api.sandbox-albert.designflow.app/api/item_master",
        "project": "lithe-breaker-323913",
        "region": "us-east4",
        "service": "popcre-albert-item-sandbox",
        "scope": "item-master-teams-check",
        "authorized_teams_group": "MasterData migration",
        "message_prefix": "TEST ONLY:",
        "routes": ["POST /qa/teams-masterdata-recipient-check"],
        "limits": {
            "synthetic_only": True,
            "maximum_teams_messages": 1,
            "maximum_email_recipients": 0,
            "email_fanout_suppressed": True,
            "maximum_attachment_count": 0,
            "test_prefix_required": True,
            "recipient_set_must_match": True,
            "no_database_writes": True,
            "existing_records_read_only": True,
        },
        "forbidden": ["production", "direct-sql", "schema", "real-records",
                      "unlisted-route", "unlisted-recipient", "unlisted-group",
                      "attachments", "repeat-send"],
        "private_binding_keys": ["actor_sha256", "teams_chat_sha256",
                                  "teams_group_sha256",
                                  "recipient_set_sha256"],
    },
    "rfq-sourcing-offer-upload": {
        "schema_version": 1,
        "repository": "popcre/designflow-backend",
        "issue": "https://github.com/popcre/designflow-frontend/issues/733",
        "route": "authenticated-application-http",
        "api_origin": "https://api.alsand.designflow.app/api/core",
        "project": "lithe-breaker-323913",
        "region": "us-east4",
        "service": "popcre-albert-core-sandbox",
        "scope": "rfq-sourcing-offer-upload",
        "routes": [
            "GET /getRFQFactoryTemplate",
            "POST /importFactoryRFQ",
            "POST /findRFQItemByPriceCode",
            "POST /getRfqItemVendors",
            "POST /deleteRFQItem",
        ],
        "limits": {
            "synthetic_only": True,
            "maximum_fixtures": 1,
            "maximum_rfq_groups": 1,
            "maximum_rfq_items": 1,
            "maximum_upload_attempts": 1,
            "maximum_delete_attempts": 1,
            "maximum_attachments": 0,
            "existing_records_read_only": True,
            "messages": False,
        },
        "forbidden": ["production", "direct-sql", "schema", "real-records",
                      "unlisted-route", "delete-outside-fixture"],
        "private_binding_keys": ["actor_sha256", "factory_id_sha256",
                                  "workbook_sha256"],
    },
    "rfq-delete-copies": {
        "schema_version": 1,
        "repository": "popcre/designflow-backend",
        "issue": "https://github.com/popcre/designflow-backend/issues/459",
        "route": "authenticated-application-http",
        "api_origin": "https://api.alsand.designflow.app/api/core",
        "project": "lithe-breaker-323913",
        "region": "us-east4",
        "service": "popcre-albert-core-sandbox",
        "scope": "rfq-delete-copies",
        "routes": [
            "GET /getRFQGroup",
            "POST /addNewRFQGroup",
            "POST /addRfqItem",
            "POST /getRFQItemById",
            "POST /deleteRFQItem",
        ],
        "limits": {
            "synthetic_only": True,
            "maximum_fixtures": 1,
            "maximum_rfq_groups": 1,
            "maximum_rfq_items": 2,
            "maximum_delete_attempts": 4,
            "existing_records_read_only": True,
            "messages": False,
        },
        "forbidden": ["production", "direct-sql", "schema", "real-records",
                      "unlisted-route", "delete-outside-fixture"],
        "private_binding_keys": ["actor_sha256", "group_id_sha256",
                                  "item_ids_sha256"],
    },
}

# This declaration is admission metadata, never an HTTP credential or executor.
# Every write must independently prove that its record is a declared synthetic
# fixture. Existing business records are read-only under this profile.
ACCEPTANCE_ROUTES = [
    "GET /api/hts-rag/facts/dictionary",
    "GET /api/hts-rag/items/:itemRef/facts",
    "PUT /api/hts-rag/items/:itemRef/facts",
    "GET /api/hts-rag/jobs/:id",
    "POST /api/hts-rag/jobs",
    "POST /api/hts-rag/jobs/:id/answer",
    "GET /getRFQGroup",
    "POST /addNewRFQGroup",
    "POST /addRfqItem",
    "POST /archiveRFQItem",
    "POST /getRFQItemById",
]
ACCEPTANCE_LIMITS = {
    "synthetic_only": True,
    "existing_records_read_only": True,
    "maximum_fixtures": 2,
    "maximum_containers": 1,
    "maximum_provider_turns_per_fixture": 3,
    "maximum_total_cost_usd": 10,
    "send_messages": False,
    "apply_classifications": False,
}

# A separate, tighter profile for one synthetic legacy-provider proof. It adds
# no fixture writes, general chat, alternate provider, or arbitrary HTTP route.
LEGACY_PROOF_ROUTES = [
    "GET /api/hts-rag/runtime-config",
    "GET /api/hts-rag/jobs/:id",
    "GET /getRFQGroup",
    "POST /getRFQItemById",  # Existing read-only application operation.
    "POST /api/openrouter/hts-classify",
]
LEGACY_PROOF_LIMITS = {
    **ACCEPTANCE_LIMITS,
    "maximum_total_provider_turns": 3,
    "maximum_total_cost_usd": 0.10,
    "maximum_new_fixtures": 0,
    "maximum_new_containers": 0,
}
LEGACY_PROOF_BOUNDS = {
    "maximum_calls": 1,
    "maximum_output_tokens": 512,
    "maximum_cost_usd": 0.10,
    "automatic_retry": False,
    "required_actual_model": "openai/gpt-6-luna-20260922",
    "required_actual_api": "openrouter",
    "required_credit_state": "positive-live-binding-verified",
}

# One ordinary HTS HTTP request can contain several bounded internal calls.
# This distinct profile preserves v3 rather than relabeling HTTP as inference.
LEGACY_ENVELOPE_BOUNDS = {
    **LEGACY_PROOF_BOUNDS,
    "maximum_output_tokens": 4096,
    "maximum_cost_usd": 3.23,
    "maximum_internal_provider_calls": 9,
    "model_context_tokens": 1050000,
    "model_max_completion_tokens": 128000,
    "provider_retry": False,
    "billable_tools": False,
    "separate_preprocessing_requests": False,
}


def bounded_legacy_envelope(value, root):
    """Verified prior usage plus one fixed inference envelope; no executor."""
    if not isinstance(value, dict):
        return False
    prior = value.get("prior_usage")
    if not isinstance(prior, dict) or prior.keys() != {
            "provider_calls", "actual_cost_usd", "snapshot_sha256", "source"}:
        return False
    calls, cost = prior["provider_calls"], prior["actual_cost_usd"]
    if (type(calls) is not int or calls < 0
            or type(cost) not in (int, float) or cost < 0 or cost > 6.77
            or not math.isfinite(cost)
            or prior["source"] != "session-provider-usage-verified"
            or not isinstance(prior["snapshot_sha256"], str)
            or not re.fullmatch(r"[0-9a-f]{64}", prior["snapshot_sha256"])):
        return False
    aggregate = calls + LEGACY_ENVELOPE_BOUNDS["maximum_internal_provider_calls"]
    dynamic = {"issue", "source_head", "expires_at", "fixture_prefix", "prior_usage"}
    expected = {
        **TARGET,
        "schema_version": 4,
        "scope": "hts-bounded-synthetic-legacy-envelope-proof",
        "routes": LEGACY_PROOF_ROUTES,
        "limits": {**LEGACY_PROOF_LIMITS,
                   "maximum_total_provider_turns": aggregate,
                   "maximum_provider_turns_per_fixture": aggregate,
                   "maximum_total_cost_usd": 10},
        "legacy_proof": {**LEGACY_ENVELOPE_BOUNDS,
                         "description_prefix": value.get("fixture_prefix")},
    }
    if value.keys() != expected.keys() | dynamic:
        return False
    if not exact({key: value[key] for key in expected if key != "issue"},
                 {key: item for key, item in expected.items() if key != "issue"}):
        return False
    return bounded_metadata(value, root)


def bounded_acceptance(value, root):
    """A clean, expiring source-pinned declaration with no configurable routes."""
    if not isinstance(value, dict):
        return False
    dynamic = {"issue", "source_head", "expires_at", "fixture_prefix"}
    expected = {
        **TARGET,
        "schema_version": 2,
        "scope": "hts-bounded-synthetic-acceptance",
        "routes": ACCEPTANCE_ROUTES,
        "limits": ACCEPTANCE_LIMITS,
    }
    if value.keys() != expected.keys() | dynamic:
        return False
    if not exact({key: value[key] for key in expected if key != "issue"},
                 {key: item for key, item in expected.items() if key != "issue"}):
        return False
    return bounded_metadata(value, root)


def bounded_legacy_proof(value, root):
    """One fixed legacy route, no new records, and a matching synthetic prefix."""
    if not isinstance(value, dict):
        return False
    dynamic = {"issue", "source_head", "expires_at", "fixture_prefix"}
    expected = {
        **TARGET,
        "schema_version": 3,
        "scope": "hts-bounded-synthetic-legacy-proof",
        "routes": LEGACY_PROOF_ROUTES,
        "limits": LEGACY_PROOF_LIMITS,
        "legacy_proof": {**LEGACY_PROOF_BOUNDS,
                         "description_prefix": value.get("fixture_prefix")},
    }
    if value.keys() != expected.keys() | dynamic:
        return False
    if not exact({key: value[key] for key in expected if key != "issue"},
                 {key: item for key, item in expected.items() if key != "issue"}):
        return False
    return bounded_metadata(value, root)


FROZEN_HASH = "8d98654f9729f40e60ffe064fee26c5f4673d3e5c4f7870872463f28262b30df"
FROZEN_ROUTES = ["POST /api/hts-rag/jobs", "GET /api/hts-rag/jobs/:id"]
FROZEN_BINDINGS = {"input_sha256", "readiness_sha256", "qualification_sha256",
                   "prior_spend_sha256", "provenance_sha256", "runner_sha256",
                   "catalog_sha256", "pricing_sha256"}
FROZEN_LIMITS = {
    "maximum_initial_inquiries": 83, "maximum_inflight_inquiries": 1,
    "maximum_run_lifetime_hours": 72, "maximum_classification_timeout_ms": 170000,
    "maximum_record_auto_answers": 2, "maximum_attempts_per_job": 3,
    "maximum_provider_calls_per_inquiry": 99, "maximum_run_provider_calls": 8217,
    "owner_answers": 0, "maximum_person_answers_for_scoring": 3,
    "observed_session_stop_usd": 10, "inflight_overshoot_reserve_usd": 35.4915,
    "maximum_authorized_exposure_usd": 45.5, "hard_cost_ceiling": False,
    "cost_basis": "luna-application-accounted-approved-rates",
    "compression_billing": "unquantified-not-included",
    "apply_classifications": False, "item_writes": False, "learning": False,
    "ambiguous_post_retry": False, "provider_http_retry": False,
    "send_messages": False,
}
FROZEN_PROVIDER = {
    "model": "openai/gpt-6-luna-20260922", "api": "openrouter",
    "reasoning_effort": "high", "rulings_only": True,
    "model_context_tokens": 1050000, "model_max_completion_tokens": 128000,
    "maximum_approved_input_usd_per_token": 0.00000025,
    "maximum_approved_output_usd_per_token": 0.00000075,
    "billable_tools": False,
}


def frozen_evaluation(value, root):
    """One frozen real-cohort diagnostic declaration, never an executor."""
    if not isinstance(value, dict):
        return False
    prior, bindings = value.get("prior_usage"), value.get("bindings")
    if (not isinstance(prior, dict) or not isinstance(bindings, dict)
            or bindings.keys() != FROZEN_BINDINGS):
        return False
    if prior.get("source") == "session-provider-exposure-verified" and prior.keys() == {
            "reported_provider_calls", "provider_calls_upper_bound", "accounted_cost_usd",
            "unobserved_cost_reserve_usd", "budget_baseline_usd", "snapshot_sha256", "source"}:
        reported, calls = prior["reported_provider_calls"], prior["provider_calls_upper_bound"]
        accounted, reserve, cost = (prior[key] for key in (
            "accounted_cost_usd", "unobserved_cost_reserve_usd", "budget_baseline_usd"))
        if (type(reported) is not int or reported < 0 or type(calls) is not int or calls < reported
                or any(type(number) not in (int, float) or number < 0 or number >= 10
                       or not math.isfinite(number)
                       for number in (accounted, reserve, cost))
                or not math.isfinite(accounted + reserve)
                or cost != round(accounted + reserve, 8)):
            return False
    else:
        return False
    if (type(calls) is not int or calls < 0 or calls > 9007199254740991 - 8217 or type(cost) not in (int, float)
            or cost < 0 or cost >= 10 or not math.isfinite(cost)
            or round(10 - cost, 8) <= 0
            or any(not isinstance(sha, str) or not re.fullmatch(r"[0-9a-f]{64}", sha)
                   for sha in [prior["snapshot_sha256"], *bindings.values()])):
        return False
    revision = value.get("served_revision")
    if not isinstance(revision, str) or not re.fullmatch(r"popcre-albert-core-sandbox-[a-z0-9-]+", revision):
        return False
    if not isinstance(value.get("served_source"), str) or not re.fullmatch(r"[0-9a-f]{40}", value["served_source"]):
        return False
    expected = {
        **TARGET, "schema_version": 5,
        "issue": "https://github.com/popcre/designflow-backend/issues/278",
        "scope": "hts-frozen-r9-diagnostic-evaluation", "routes": FROZEN_ROUTES,
        "frozen": {"membership_sha256": FROZEN_HASH, "maximum_items": 83,
                   "common_ledger": "git-common-dir:hts-r9-frozen-live-eval.json",
                   "single_run": True, "resume_existing_only": True},
        "limits": {**FROZEN_LIMITS, "maximum_session_provider_calls": calls + 8217,
                   "minimum_start_credit_usd": round(10 - cost, 8)},
        "provider": FROZEN_PROVIDER,
        "executor": "scripts/hts-live-holdout-eval.js",
    }
    dynamic = {"source_head", "expires_at", "served_source", "served_revision", "prior_usage", "bindings"}
    if value.keys() != expected.keys() | dynamic or not exact(
            {key: value[key] for key in expected}, expected):
        return False
    return bounded_metadata(value, root, synthetic=False, maximum_hours=72)


CONTINUATION_SCOPE = "hts-frozen-r9-operational-continuation"
CONTINUATION_FIELDS = {
    "purpose", "receipt_sha256", "original_ledger_sha256", "original_admission_sha256",
    "original_manifest_sha256", "original_readiness_sha256", "original_runner_sha256",
    "original_served_source", "original_served_revision", "original_served_digest",
    "original_expires_at", "original_schema_version",
}


def frozen_operational_continuation(value, root):
    """Declare one original-v5 repair epoch; the executor verifies private proof."""
    if (not isinstance(value, dict) or type(value.get("schema_version")) is not int
            or value["schema_version"] != 6 or value.get("scope") != CONTINUATION_SCOPE):
        return False
    continuation, bindings = value.get("operational_continuation"), value.get("bindings")
    if (not isinstance(bindings, dict) or not isinstance(continuation, dict)
            or continuation.keys() != CONTINUATION_FIELDS
            or continuation["purpose"] != "pre-provider-immutable-input-repair"
            or type(continuation["original_schema_version"]) is not int
            or continuation["original_schema_version"] != 5
            or not isinstance(continuation["original_expires_at"], str)
            or continuation["original_expires_at"] != value.get("expires_at")):
        return False
    for field in ("receipt_sha256", "original_ledger_sha256", "original_admission_sha256",
                  "original_manifest_sha256", "original_readiness_sha256", "original_runner_sha256"):
        if not isinstance(continuation[field], str) or not re.fullmatch(r"[a-f0-9]{64}", continuation[field]):
            return False
    for field, pattern in (
            ("original_served_source", r"[a-f0-9]{40}"),
            ("original_served_revision", r"popcre-albert-core-sandbox-[a-z0-9-]+"),
            ("original_served_digest", r"sha256:[a-f0-9]{64}")):
        if not isinstance(continuation[field], str) or not re.fullmatch(pattern, continuation[field]):
            return False
    # An unchanged runner cannot implement this explicit operational transition.
    if (continuation["original_runner_sha256"] == bindings.get("runner_sha256")
            or continuation["original_served_source"] == value.get("served_source")):
        return False
    # Reuse every existing v5 constraint without changing its admission behavior.
    original_profile = {key: item for key, item in value.items() if key != "operational_continuation"}
    original_profile.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation")
    return frozen_evaluation(original_profile, root)


def frozen_json_literal_continuation(value, root):
    """Declare the one reviewed v6-parent JSON literal repair; never renew it."""
    if (not isinstance(value, dict) or type(value.get("schema_version")) is not int
            or value["schema_version"] != 7
            or value.get("scope") != "hts-frozen-r9-json-literal-operational-continuation"):
        return False
    continuation, bindings = value.get("operational_continuation"), value.get("bindings")
    if (not isinstance(bindings, dict) or not isinstance(continuation, dict)
            or continuation.keys() != CONTINUATION_FIELDS
            or continuation["purpose"] != "pre-snapshot-json-literal-bind-repair"
            or type(continuation["original_schema_version"]) is not int
            or continuation["original_schema_version"] != 6
            or not isinstance(continuation["original_expires_at"], str)
            or continuation["original_expires_at"] != value.get("expires_at")):
        return False
    for field in ("receipt_sha256", "original_ledger_sha256", "original_admission_sha256",
                  "original_manifest_sha256", "original_readiness_sha256", "original_runner_sha256"):
        if not isinstance(continuation[field], str) or not re.fullmatch(r"[a-f0-9]{64}", continuation[field]):
            return False
    for field, pattern in (
            ("original_served_source", r"[a-f0-9]{40}"),
            ("original_served_revision", r"popcre-albert-core-sandbox-[a-z0-9-]+"),
            ("original_served_digest", r"sha256:[a-f0-9]{64}")):
        if not isinstance(continuation[field], str) or not re.fullmatch(pattern, continuation[field]):
            return False
    if (continuation["original_runner_sha256"] == bindings.get("runner_sha256")
            or continuation["original_served_source"] == value.get("served_source")):
        return False
    # The private executor additionally proves the archived v6 parent's embedded
    # v5 lineage, exactly one prior epoch, paused ledger and preserved failures.
    profile = {key: item for key, item in value.items() if key != "operational_continuation"}
    profile.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation")
    return frozen_evaluation(profile, root)


def frozen_prepack_identity_continuation(value, root):
    """Declare the single v7-parent identity-join repair, without renewal."""
    if (not isinstance(value, dict) or type(value.get("schema_version")) is not int
            or value["schema_version"] != 8
            or value.get("scope") != "hts-frozen-r9-prepack-identity-operational-continuation"):
        return False
    continuation, bindings = value.get("operational_continuation"), value.get("bindings")
    if (not isinstance(bindings, dict) or not isinstance(continuation, dict)
            or continuation.keys() != CONTINUATION_FIELDS
            or continuation["purpose"] != "prepack-item-identity-join-repair"
            or type(continuation["original_schema_version"]) is not int
            or continuation["original_schema_version"] != 7
            or not isinstance(continuation["original_expires_at"], str)
            or continuation["original_expires_at"] != value.get("expires_at")):
        return False
    for field in ("receipt_sha256", "original_ledger_sha256", "original_admission_sha256",
                  "original_manifest_sha256", "original_readiness_sha256", "original_runner_sha256"):
        if not isinstance(continuation[field], str) or not re.fullmatch(r"[a-f0-9]{64}", continuation[field]):
            return False
    for field, pattern in (
            ("original_served_source", r"[a-f0-9]{40}"),
            ("original_served_revision", r"popcre-albert-core-sandbox-[a-z0-9-]+"),
            ("original_served_digest", r"sha256:[a-f0-9]{64}")):
        if not isinstance(continuation[field], str) or not re.fullmatch(pattern, continuation[field]):
            return False
    if (continuation["original_runner_sha256"] == bindings.get("runner_sha256")
            or continuation["original_served_source"] == value.get("served_source")):
        return False
    # The executor proves the full archived lineage, exactly two prior epochs,
    # and the preserved pre-create refusal plus canonical identity contract.
    profile = {key: item for key, item in value.items() if key != "operational_continuation"}
    profile.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation")
    return frozen_evaluation(profile, root)




# Actual canonical status.url, independently read from the one governed
# private service. Predicted aliases and arbitrary hosts are not admitted.
PRIVATE_RUNTIME_ORIGIN = 'https://popcre-albert-hts-r9-01a1ab99-mi7si7t62a-uk.a.run.app'
PRIVATE_RUNTIME_SERVICE = "popcre-albert-hts-r9-01a1ab99"
PRIVATE_RUNTIME_FIELDS = {
    "proof_sha256", "semantic_proof_sha256", "server_source", "server_digest",
    "project_id", "region", "service_name", "origin", "queue_name", "lane",
    "actor_sha256", "process_role",
}


def frozen_private_runtime_continuation(value, root):
    """Exactly one v8-parent routing epoch; no labels, reset or renewal."""
    if (not isinstance(value, dict) or type(value.get("schema_version")) is not int
            or value["schema_version"] != 10
            or value.get("scope") != "hts-frozen-r9-private-immutable-runtime-continuation"
            or not isinstance(PRIVATE_RUNTIME_ORIGIN, str)):
        return False
    continuation, bindings, runtime = (value.get(key) for key in (
        "operational_continuation", "bindings", "private_runtime"))
    if (not isinstance(continuation, dict) or continuation.keys() != CONTINUATION_FIELDS
            or type(continuation["original_schema_version"]) is not int
            or continuation["original_schema_version"] != 8
            or continuation["purpose"] != "private-immutable-runtime-isolation"
            or continuation["original_expires_at"] != value.get("expires_at")
            or not isinstance(bindings, dict) or not isinstance(runtime, dict)
            or runtime.keys() != PRIVATE_RUNTIME_FIELDS):
        return False
    for field in ("receipt_sha256", "original_ledger_sha256", "original_admission_sha256",
                  "original_manifest_sha256", "original_readiness_sha256", "original_runner_sha256"):
        if not isinstance(continuation[field], str) or not re.fullmatch(r"[a-f0-9]{64}", continuation[field]):
            return False
    for field, pattern in (
            ("original_served_source", r"[a-f0-9]{40}"),
            ("original_served_revision", r"popcre-albert-core-sandbox-[a-z0-9-]+"),
            ("original_served_digest", r"sha256:[a-f0-9]{64}")):
        if not isinstance(continuation[field], str) or not re.fullmatch(pattern, continuation[field]):
            return False
    if (continuation["original_runner_sha256"] == bindings.get("runner_sha256")
            or continuation["original_served_source"] == value.get("served_source")
            or value.get("tool_source") != value.get("source_head")):
        return False
    expected_runtime = {
        "project_id": "lithe-breaker-323913", "region": "us-east4",
        "service_name": PRIVATE_RUNTIME_SERVICE, "origin": PRIVATE_RUNTIME_ORIGIN,
        "queue_name": "hts-r9-01a1ab99", "lane": "r9-01a1ab99", "process_role": "isolated-hts",
    }
    if not all(exact(runtime[key], item) for key, item in expected_runtime.items()):
        return False
    for field in ("proof_sha256", "semantic_proof_sha256", "actor_sha256"):
        if not isinstance(runtime[field], str) or not re.fullmatch(r"[a-f0-9]{64}", runtime[field]):
            return False
    if (not isinstance(value.get("served_source"), str)
            or not re.fullmatch(r"[a-f0-9]{40}", value["served_source"])
            or runtime["server_source"] != value["served_source"]
            or not isinstance(value.get("served_digest"), str)
            or not re.fullmatch(r"sha256:[a-f0-9]{64}", value["served_digest"])
            or runtime["server_digest"] != value["served_digest"]
            or not isinstance(value.get("served_revision"), str)
            or not re.fullmatch(re.escape(PRIVATE_RUNTIME_SERVICE) + r"-[a-z0-9-]+", value["served_revision"])
            or value.get("service") != PRIVATE_RUNTIME_SERVICE
            or value.get("api_origin") != PRIVATE_RUNTIME_ORIGIN
            or not exact(value.get("auth_routes"), [{"method": "POST", "path": "/findUserLoginInfo"}])
            or not exact(value.get("auth_limits"), {"max_application_refreshes": 8})):
        return False
    # Validate unchanged original membership/provider/risk/expiry constraints
    # using the existing pure predicate. This normalized object is never an
    # execution manifest or a claim about the actual private deployment.
    extra = {"operational_continuation", "private_runtime", "tool_source", "served_digest", "auth_routes", "auth_limits"}
    profile = {key: item for key, item in value.items() if key not in extra}
    profile.update(schema_version=5, scope="hts-frozen-r9-diagnostic-evaluation",
                   service=TARGET["service"], api_origin=TARGET["api_origin"],
                   served_revision="popcre-albert-core-sandbox-private-validation-only")
    return frozen_evaluation(profile, root)


DIAGNOSTIC_TAG_SCENARIOS = {
    "inspect": {"maximum_target_count": 83, "maximum_metadata_reads": 1,
                "maximum_state_changes": 0, "state_sequence": []},
    "evaluation-mark": {"maximum_target_count": 83, "maximum_metadata_reads": 3,
                        "maximum_state_changes": 1, "state_sequence": [True]},
    "synthetic-roundtrip": {"maximum_target_count": 1, "maximum_metadata_reads": 4,
                            "maximum_state_changes": 3, "state_sequence": [True, False, True]},
}
DIAGNOSTIC_TAG_COMMON_LIMITS = {
    "maximum_provider_calls": 0, "synthetic_only_reversal": True,
    "stop_on_unknown_write": True, "retry_unknown_write": False,
    "preserve_original_evaluation": True,
}
DIAGNOSTIC_TAG_BINDINGS = (
    "run_sha256", "terminal_ledger_sha256", "identity_manifest_sha256",
    "terminal_readiness_sha256", "snapshot_sha256", "client_sha256",
)


def diagnostic_metadata_closeout(value, root):
    """A separate zero-provider metadata action, never an evaluation epoch."""
    if not isinstance(value, dict):
        return False
    expected = {
        **TARGET, "schema_version": 9,
        "issue": "https://github.com/popcre/designflow-backend/issues/278",
        "scope": "hts-frozen-r9-diagnostic-metadata-closeout",
        "routes": ["POST /api/hts-rag/jobs/diagnostic-tags"],
        "executor": "scripts/hts-diagnostic-inquiry-tags.js",
        "authority": "verified-admin-single-stored-owner-sandbox-only",
        "limits": {**DIAGNOSTIC_TAG_COMMON_LIMITS, **DIAGNOSTIC_TAG_SCENARIOS.get(value.get("scenario"), {})},
        "scenario": value.get("scenario"),
        "snapshot_state": "not-yet-captured" if value.get("scenario") == "inspect" else "captured",
        "forbidden": TARGET["forbidden"] + ["provider-call", "new-inquiry", "answer", "retry"],
    }
    if value.get("scenario") not in DIAGNOSTIC_TAG_SCENARIOS:
        return False
    dynamic = {"source_head", "served_source", "served_revision", "served_digest",
               "expires_at", "target_count", "bindings"}
    if value.keys() != expected.keys() | dynamic:
        return False
    if not all(exact(value[key], item) for key, item in expected.items()):
        return False
    if type(value["target_count"]) is not int or not 1 <= value["target_count"] <= DIAGNOSTIC_TAG_SCENARIOS[value["scenario"]]["maximum_target_count"]:
        return False
    for key, pattern in (("served_source", r"[a-f0-9]{40}"),
                         ("served_revision", r"popcre-albert-core-sandbox-[a-z0-9-]+"),
                         ("served_digest", r"sha256:[a-f0-9]{64}")):
        if not isinstance(value[key], str) or not re.fullmatch(pattern, value[key]):
            return False
    if value["served_source"] != value["source_head"]:
        return False
    bindings = value["bindings"]
    if not isinstance(bindings, dict) or set(bindings) != set(DIAGNOSTIC_TAG_BINDINGS):
        return False
    if value["scenario"] == "inspect" and bindings["snapshot_sha256"] is not None:
        return False
    if not all((key == "snapshot_sha256" and value["scenario"] == "inspect" and item is None)
               or (isinstance(item, str) and re.fullmatch(r"[a-f0-9]{64}", item))
               for key, item in bindings.items()):
        return False
    return bounded_metadata(value, root, synthetic=False)


COMMON_SENSE_DEV_LIMITS = {
    "synthetic_only": True, "maximum_direct_provider_calls": 7,
    "maximum_app_inquiries": 1, "maximum_app_provider_calls": 117,
    "maximum_total_provider_calls": 124, "maximum_attempts_per_job": 3,
    "maximum_auto_answers": 2, "maximum_provider_calls_per_attempt": 13,
    "observed_session_stop_usd": 10, "maximum_authorized_exposure_usd": 45.5,
    "prior_exposure_usd": 4.1417533, "planned_maximum_new_exposure_usd": 35.597424,
    "planned_cumulative_exposure_usd": 39.7391773, "hard_cost_ceiling": False,
    "cost_basis": "luna-application-accounted-approved-rates",
    "compression_billing": "unquantified-not-included", "automatic_post_retry": False,
    "requester_answers": 0, "manual_retries": 0, "apply_classifications": False,
    "maximum_duration_seconds": 3600,
    "maximum_auth_attempts": 1, "maximum_key_attestation_reads": 2,
    "maximum_credit_metadata_http_requests": 4,
}
COMMON_SENSE_DEV_BINDINGS = {
    "executor_sha256", "fixture_sha256", "readiness_sha256", "pricing_sha256",
    "catalog_sha256", "credit_sha256", "prior_exposure_sha256",
    "runtime_bounds_sha256", "key_attestation_sha256",
}


def common_sense_development_proof(value, root):
    """Closed independent development metadata, not execution enforcement."""
    if not isinstance(value, dict):
        return False
    expected = {
        **TARGET, "schema_version": 11,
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
        "limits": COMMON_SENSE_DEV_LIMITS,
        "forbidden": TARGET["forbidden"] + ["provider-retry", "billable-tools",
            "requester-answer", "manual-retry", "real-item-write", "master-data-write",
            "new-infrastructure"],
    }
    dynamic = {"source_head", "served_source", "served_revision", "served_digest",
               "expires_at", "bindings"}
    if value.keys() != expected.keys() | dynamic or not all(
            exact(value[key], item) for key, item in expected.items()):
        return False
    for key, pattern in (("served_source", r"[a-f0-9]{40}"),
                         ("served_revision", r"popcre-albert-core-sandbox-[a-z0-9-]+"),
                         ("served_digest", r"sha256:[a-f0-9]{64}")):
        if not isinstance(value[key], str) or not re.fullmatch(pattern, value[key]):
            return False
    if value["source_head"] != value["served_source"]:
        return False
    bindings = value["bindings"]
    if not isinstance(bindings, dict) or bindings.keys() != COMMON_SENSE_DEV_BINDINGS:
        return False
    if not all(isinstance(item, str) and re.fullmatch(r"[a-f0-9]{64}", item)
               for item in bindings.values()):
        return False
    if bindings["fixture_sha256"] != "1abecaf37857b960c55cf9bff5b60205f57ef28f4b245c2b4aac754fbbd6eed4":
        return False
    return bounded_metadata(value, root, maximum_hours=1)


def bounded_metadata(value, root, synthetic=True, maximum_hours=24,
                     repository="popcre/designflow-backend", maximum_purpose_length=40):
    """Shared source, issue, prefix and expiry checks for bounded profiles."""
    if not isinstance(value["issue"], str) or not re.fullmatch(
            r"https://github\.com/" + re.escape(repository) + r"/issues/[1-9][0-9]*", value["issue"]):
        return False
    if synthetic and (not isinstance(value["fixture_prefix"], str) or not re.fullmatch(
            rf"AI-QA-[0-9]{{8}}-[a-z0-9][a-z0-9-]{{0,{maximum_purpose_length - 1}}}-",
            value["fixture_prefix"])):
        return False
    head = value["source_head"]
    if not isinstance(head, str) or not re.fullmatch(r"[0-9a-f]{40}", head):
        return False
    expiry = value["expires_at"]
    if not isinstance(expiry, str) or not re.fullmatch(
            r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}Z", expiry):
        return False
    try:
        expires = datetime.datetime.strptime(expiry, "%Y-%m-%dT%H:%M:%SZ").replace(
            tzinfo=datetime.timezone.utc)
        now = datetime.datetime.now(datetime.timezone.utc)
        if not datetime.timedelta(0) < expires - now <= datetime.timedelta(hours=maximum_hours):
            return False
        # Ignore ambient Git routing and replacement-object configuration.
        env = {key: item for key, item in os.environ.items() if not key.startswith("GIT_")}
        result = subprocess.run(
            ["git", "--no-replace-objects", "-C", str(root), "merge-base", "--is-ancestor", head, "HEAD"],
            env=env, stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=10,
            check=False)
        return result.returncode == 0
    except (OSError, ValueError, subprocess.TimeoutExpired):
        return False


def private_qa_bindings(value, root, target):
    """Compare public HMACs with owner-scoped values in a private evidence file."""
    evidence_name = os.environ.get("DESIGNFLOW_QA_PRIVATE_EVIDENCE", "")
    if not evidence_name:
        return False
    evidence_path = pathlib.Path(evidence_name).expanduser()
    try:
        if not evidence_path.is_absolute() or stat.S_ISLNK(evidence_path.lstat().st_mode):
            return False
        info = evidence_path.stat()
        if not stat.S_ISREG(info.st_mode) or info.st_size > 16384:
            return False
        resolved = evidence_path.resolve(strict=True)
        try:
            resolved.relative_to(root)
            return False
        except ValueError:
            pass
        if os.name == "nt":
            local_app_data = os.environ.get("LOCALAPPDATA", "")
            if not local_app_data:
                return False
            resolved.relative_to(pathlib.Path(local_app_data).resolve(strict=True))
        elif stat.S_IMODE(info.st_mode) & 0o077:
            return False
        with resolved.open("r", encoding="utf-8") as source:
            evidence = json.load(source, object_pairs_hook=unique)
    except (OSError, ValueError, TypeError):
        return False
    if (not isinstance(evidence, dict)
            or evidence.keys() != {"schema_version", "scope", "hmac_key", "bindings"}
            or type(evidence.get("schema_version")) is not int
            or evidence["schema_version"] != 1
            or evidence.get("scope") != target["scope"]
            or not isinstance(evidence.get("hmac_key"), str)
            or not re.fullmatch(r"[a-f0-9]{64}", evidence["hmac_key"])):
        return False
    raw_bindings = evidence.get("bindings")
    expected_keys = {key.removesuffix("_sha256") for key in target["private_binding_keys"]}
    if not isinstance(raw_bindings, dict) or raw_bindings.keys() != expected_keys:
        return False
    if target["scope"] == "hts-eight-interviews-recovery":
        ids = raw_bindings["determination_ids"]
        if (not isinstance(ids, list) or len(ids) != 2
                or not all(isinstance(item, str) and re.fullmatch(
                    r"[0-9a-f]{8}-[0-9a-f]{4}-4[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}", item)
                           for item in ids)
                or ids[0] >= ids[1]
                or not isinstance(raw_bindings["actor"], str)
                or not re.fullmatch(r"[a-z0-9]{26}", raw_bindings["actor"])
                or not isinstance(raw_bindings["executor"], str)
                or not re.fullmatch(r"[a-f0-9]{64}", raw_bindings["executor"])):
            return False
        encoded = json.dumps(ids, separators=(",", ":")).encode("utf-8")
        if not hmac.compare_digest(hashlib.sha256(encoded).hexdigest(),
                                   HTS_EIGHT_INTERVIEWS_RECOVERY_IDS):
            return False
    approved = {
        "recipient": target.get("authorized_recipient"),
        "teams_group": target.get("authorized_teams_group"),
    }
    if any(key in approved and not exact(raw_bindings[key], approved[key])
           for key in raw_bindings):
        return False
    try:
        key = bytes.fromhex(evidence["hmac_key"])
        for digest_name, raw_name in ((name, name.removesuffix("_sha256"))
                                      for name in target["private_binding_keys"]):
            canonical = json.dumps(raw_bindings[raw_name], ensure_ascii=False,
                                   sort_keys=True, separators=(",", ":"),
                                   allow_nan=False).encode("utf-8")
            digest = hmac.new(key, canonical, "sha256").hexdigest()
            if not hmac.compare_digest(value["bindings"].get(digest_name, ""), digest):
                return False
    except (TypeError, ValueError):
        return False
    return True


def bounded_designflow_qa(value, root):
    """Admit only one expiring, exact issue-specific DesignFlow QA declaration."""
    if not isinstance(value, dict):
        return False
    dynamic = {"fixture_prefix", "source_head", "expires_at", "bindings"}
    for name, target in DESIGNFLOW_QA_TARGETS.items():
        if value.keys() != target.keys() | dynamic:
            continue
        if any(not exact(value[key], expected) for key, expected in target.items()):
            continue
        if not isinstance(value["bindings"], dict) or value["bindings"].keys() != set(target["private_binding_keys"]):
            continue
        if not all(isinstance(item, str) and re.fullmatch(r"[a-f0-9]{64}", item)
                   for item in value["bindings"].values()):
            continue
        # The issue belongs to the owning feature repository. Its exact URL and
        # the separate executable repository have already matched above.
        issue_repository = target["issue"].removeprefix("https://github.com/").split("/issues/", 1)[0]
        # The recovery scope takes 29 characters before the separator and 12-character suffix.
        maximum_purpose_length = 42 if name == "hts-eight-interviews-recovery" else 40
        if not bounded_metadata(value, root, maximum_hours=1,
                                repository=issue_repository,
                                maximum_purpose_length=maximum_purpose_length):
            continue
        if not private_qa_bindings(value, root, target):
            continue
        if not re.fullmatch(r"AI-QA-[0-9]{8}-" + re.escape(name) + r"-[a-z0-9]{6,24}-",
                            value["fixture_prefix"]):
            continue
        return True
    return False


def exact(value, expected):
    """JSON equality must not coerce a Boolean or float into a numeric bound."""
    if type(value) is not type(expected):
        return False
    if type(expected) is dict:
        return value.keys() == expected.keys() and all(
            exact(value[key], item) for key, item in expected.items())
    if type(expected) is list:
        return len(value) == len(expected) and all(
            exact(item, wanted) for item, wanted in zip(value, expected))
    return value == expected


def unique(pairs):
    result = {}
    for key, value in pairs:
        if key in result:
            raise ValueError("duplicate key")
        result[key] = value
    return result


def main():
    try:
        root = pathlib.Path(sys.argv[1]).resolve(strict=True)
        relative = pathlib.PurePosixPath(sys.argv[2])
        if relative.is_absolute() or ".." in relative.parts:
            return 1
        path = root
        for part in relative.parts:
            path = path / part
            if stat.S_ISLNK(path.lstat().st_mode):
                return 1
        if not stat.S_ISREG(path.lstat().st_mode):
            return 1
        path.resolve(strict=True).relative_to(root)
        value = json.loads(path.read_text(encoding="utf-8"), object_pairs_hook=unique)
        return 0 if (exact(value, TARGET) or exact(value, RECOVERY_TARGET)
                     or bounded_acceptance(value, root)
                     or bounded_legacy_proof(value, root)
                     or bounded_legacy_envelope(value, root)
                     or frozen_evaluation(value, root)
                     or frozen_operational_continuation(value, root)
                     or frozen_json_literal_continuation(value, root)
                     or frozen_prepack_identity_continuation(value, root)
                     or diagnostic_metadata_closeout(value, root)
                     or frozen_private_runtime_continuation(value, root)
                     or common_sense_development_proof(value, root)
                     or bounded_designflow_qa(value, root)) else 1
    except (OSError, ValueError, TypeError, IndexError):
        return 1


if __name__ == "__main__":
    sys.exit(main())
