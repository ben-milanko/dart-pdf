"""Synthetic fixtures only: never use real credentials or provider/account data."""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import sys
import tempfile
import unittest

from delivery_evidence import evaluate

TARGET = {"version": "16.7.1", "build": 65, "source_sha": "a" * 40}

def fixture():
    def receipt(state):
        return {"target": TARGET.copy(), "observed_on": "2026-12-30", "provider": "play_console",
                "identity": "synthetic.app", "release_id": "fake-65", "channel": "production",
                "evidence_id": "fake-" + state, "state": state}
    def metric(name, unit, count):
        return {"lane": "google_play", "identity": "synthetic.app", "metric": name, "source": "play_console",
                "evidence_id": "fixture", "unit": unit, "population": "all_reported", "segment": "all",
                "period_start": "2026-12-01", "period_end": "2026-12-30", "observed_on": "2026-12-30", "count": count}
    return {
        "schema": 1, "as_of": "2026-12-31", "max_data_lag_days": 3, "target": TARGET.copy(),
        "requested_lanes": ["google_play"],
        "releases": [{
            "lane": "google_play", "identity": "synthetic.app",
            "build": {"target": TARGET.copy(), "observed_on": "2026-12-29", "run_id": "fake-1",
                      "artifact_sha256": "b" * 64, "signature": "upload_key_verified"},
            "upload": receipt("uploaded"), "review": receipt("approved"),
            "published": receipt("published"), "available": receipt("available"),
        }],
        "metrics": [metric("install_events", "events", 10), metric("active_devices_30d", "devices", 5)]
    }

class DeliveryEvidenceTests(unittest.TestCase):
    def test_store_available_but_active_devices_not_mau(self):
        result = evaluate(fixture())
        self.assertTrue(result["release_receipts_complete"])
        self.assertEqual(result["north_star_gaps"], [{"lane": "google_play", "missing_fresh": "active_users"}])

    def test_no_inference_from_signed_build(self):
        f = fixture()
        for k in ("upload", "review", "published", "available"):
            f["releases"][0][k] = None
        self.assertFalse(evaluate(f)["release_receipts_complete"])

    def test_review_submitted_is_not_approved(self):
        f = fixture()
        f["releases"][0]["review"]["state"] = "submitted"
        self.assertFalse(evaluate(f)["release_receipts_complete"])

    def test_release_not_worldwide_available(self):
        f = fixture()
        f["releases"][0]["available"]["state"] = "not_available"
        self.assertFalse(evaluate(f)["release_receipts_complete"])

    def test_exact_version_build_source(self):
        for k, v in (("version", "16.7.0"), ("build", 64), ("source_sha", "c" * 40)):
            with self.subTest(k=k):
                f = fixture()
                f["releases"][0]["upload"]["target"][k] = v
                with self.assertRaises(ValueError):
                    evaluate(f)

    def test_provider_identity_channel_release_id_mismatch(self):
        for k, v in (("provider", "app_store_connect"), ("identity", "other.app"), ("channel", "internal"), ("release_id", "old")):
            with self.subTest(k=k):
                f = fixture()
                f["releases"][0]["published"][k] = v
                with self.assertRaises(ValueError):
                    evaluate(f)

    def test_missing_requested_lane_does_not_disappear(self):
        f = fixture()
        f["requested_lanes"].append("apple_ios")
        self.assertFalse(evaluate(f)["release_receipts_complete"])
        self.assertEqual(len(evaluate(f)["north_star_gaps"]), 3)

    def test_reused_upload_receipt_not_availability(self):
        f = fixture()
        f["releases"][0]["available"]["evidence_id"] = f["releases"][0]["upload"]["evidence_id"]
        with self.assertRaises(ValueError):
            evaluate(f)

    def test_unsigned_google_upload_is_not_distribution_evidence(self):
        f = fixture()
        f["releases"][0]["build"]["signature"] = "unsigned_store_package"
        with self.assertRaises(ValueError):
            evaluate(f)

    def test_store_msix_expected_unsigned_distinct_from_signature_verified(self):
        f = fixture()
        lane = f["releases"][0]
        lane["lane"] = "microsoft_store"
        lane["build"]["signature"] = "unsigned_store_package"
        f["requested_lanes"] = ["microsoft_store"]
        for phase in ("upload", "review", "published", "available"):
            lane[phase]["provider"] = "partner_center"
        f["metrics"] = []
        self.assertTrue(evaluate(f)["release_receipts_complete"])
        self.assertEqual(evaluate(f)["releases"][0]["states"]["build"], "unsigned_store_package")

    def test_public_github_draft_or_test_channel_not_accepted(self):
        f = fixture()
        lane = f["releases"][0]
        lane["lane"] = "github_release"
        lane["build"]["signature"] = "unsigned_direct_package"
        lane["upload"] = lane["review"] = None
        for phase in ("published", "available"):
            lane[phase]["provider"] = "github_releases"
            lane[phase]["channel"] = "public"
        lane["published"]["state"] = "not_published"
        f["requested_lanes"] = ["github_release"]
        f["metrics"] = []
        self.assertFalse(evaluate(f)["release_receipts_complete"])

    def test_fresh_zero_not_unavailable(self):
        f = fixture()
        f["metrics"][0]["count"] = 0
        result = evaluate(f)
        self.assertEqual(result["metrics"][0]["status"], "fresh")
        f["metrics"][0]["count"] = None
        self.assertEqual(evaluate(f)["metrics"][0]["status"], "unavailable")

    def test_latest_capture_does_not_make_old_period_fresh(self):
        f = fixture()
        f["metrics"][0]["period_end"] = "2026-12-20"
        self.assertEqual(evaluate(f)["metrics"][0]["status"], "stale")

    def test_future_observation_wrong_unit_and_boolean_count(self):
        for k, v in (("observed_on", "2027-01-01"), ("unit", "downloads"), ("count", True), ("count", -1)):
            with self.subTest(k=k):
                f = fixture()
                f["metrics"][0][k] = v
                with self.assertRaises(ValueError):
                    evaluate(f)

    def test_wrong_population_and_cohorts_not_summed(self):
        f = fixture()
        f["metrics"][0]["segment"] = "paid_direct"
        self.assertIn({"lane": "google_play", "missing_fresh": "installs"}, evaluate(f)["north_star_gaps"])

    def test_duplicate_metric_not_summed(self):
        f = fixture()
        f["metrics"].append(deepcopy(f["metrics"][0]))
        with self.assertRaises(ValueError):
            evaluate(f)

    def test_30d_not_calendar_month(self):
        f = fixture()
        f["metrics"][1]["period_start"] = "2026-12-02"
        with self.assertRaises(ValueError):
            evaluate(f)

    def test_bare_github_downloads_not_installs(self):
        f = fixture()
        f["metrics"][0].update(lane="github_release", source="github_release_api")
        f["requested_lanes"].append("github_release")
        with self.assertRaises(ValueError):
            evaluate(f)
        f["metrics"][0].update(metric="asset_downloads", unit="downloads")
        self.assertEqual(evaluate(f)["metrics"][0]["category"], "download_proxy")

    def test_missing_or_extra_fields_fail_closed(self):
        f = fixture()
        f["metrics"][0]["access_token"] = "fixture_not_a_secret"
        with self.assertRaises(ValueError):
            evaluate(f)

    def test_cli_gap_and_invalid_exit_codes(self):
        script = Path(__file__).with_name("delivery_evidence.py")
        with tempfile.TemporaryDirectory() as tmp:
            p = Path(tmp) / "synthetic.json"
            p.write_text(json.dumps(fixture()))
            result = subprocess.run([sys.executable, str(script), str(p)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 1)
            self.assertTrue(json.loads(result.stdout)["release_receipts_complete"])
            p.write_text("{}")
            result = subprocess.run([sys.executable, str(script), str(p)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)
            self.assertEqual(result.stdout, "")
            p.write_text('{"schema": 1, "schema": 1}')
            result = subprocess.run([sys.executable, str(script), str(p)], capture_output=True, text=True)
            self.assertEqual(result.returncode, 2)

if __name__ == "__main__":
    unittest.main()

