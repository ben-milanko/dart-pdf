"""Offline validation of sanitized delivery and metrics receipts; never contacts providers."""
import argparse
from datetime import date
import json
import re
import sys

# Status is only as authoritative as the original readback attached to the receipt.
# Each lane has a distinct production channel and native readback.
LANES = {
    "apple_macos": ("app_store_connect", "app_store", True),
    "apple_ios": ("app_store_connect", "app_store", True),
    "google_play": ("play_console", "production", True),
    "microsoft_store": ("partner_center", "production", True),
    "snap": ("snap_store", "stable", False),
    "flatpak": ("flatpak_repo", "stable", False),
    "github_release": ("github_releases", "public", False),
    "web": ("web_origin", "production", False),
}
SIGNATURES = {
    "apple_macos": {"distribution_verified"},
    "apple_ios": {"distribution_verified"},
    "google_play": {"upload_key_verified"},
    "microsoft_store": {"unsigned_store_package"},
    "snap": {"unsigned_store_package", "store_assertion_verified"},
    "flatpak": {"repository_signature_verified"},
    "github_release": {"unsigned_direct_package", "distribution_verified"},
    "web": {"unsigned_web_bundle"},
}
METRICS = {
    "install_events": ("events", "installs"),
    "first_time_downloads": ("downloads", "acquisition_proxy"),
    "device_acquisitions": ("devices", "acquisition_proxy"),
    "first_time_user_acquisitions": ("users", "acquisition_proxy"),
    "active_users_30d": ("users", "active_users"),
    "active_devices_30d": ("devices", "active_device_proxy"),
    "first_opens": ("events", "activation_proxy"),
    "asset_downloads": ("downloads", "download_proxy"),
    "search_clicks": ("clicks", "traffic_proxy"),
}
SOURCES = {
    "apple_macos": ("asc_app_analytics", {"install_events", "first_time_downloads", "active_devices_30d"}),
    "apple_ios": ("asc_app_analytics", {"install_events", "first_time_downloads", "active_devices_30d"}),
    "google_play": ("play_console", {"install_events", "device_acquisitions", "first_time_user_acquisitions", "active_devices_30d", "first_opens"}),
    "microsoft_store": ("partner_center", {"install_events", "first_time_user_acquisitions", "active_users_30d", "active_devices_30d"}),
    "snap": ("snap_publisher", {"install_events", "active_devices_30d"}),
    "flatpak": ("flatpak_first_party", {"install_events", "active_users_30d"}),
    "github_release": ("github_release_api", {"asset_downloads"}),
    "web": ("web_first_party", {"active_users_30d", "first_opens"}),
}

def require(ok, message):
    if not ok:
        raise ValueError(message)

def ident(value):
    return isinstance(value, str) and bool(re.fullmatch(r"[A-Za-z0-9_.:/-]{1,160}", value))

def hex_digest(value, n):
    return isinstance(value, str) and bool(re.fullmatch("[0-9a-f]{%d}" % n, value))

def iso(value):
    require(isinstance(value, str) and bool(re.fullmatch(r"\d{4}-\d{2}-\d{2}", value)), "invalid date")
    return date.fromisoformat(value)

def fields(row, allowed, label):
    require(isinstance(row, dict) and set(row) == set(allowed.split()), label + ": unexpected/missing fields")

def unique(rows, key):
    require(isinstance(rows, list), "expected receipt list")
    result = {}
    for row in rows:
        require(isinstance(row, dict) and isinstance(row.get(key), str), "missing receipt key")
        require(row[key] not in result, "duplicate receipt key")
        result[row[key]] = row
    return result

def check_release(row, target, as_of):
    fields(row, "lane identity build upload review published available", "release")
    lane = row["lane"]
    require(lane in LANES and ident(row["identity"]), "unknown lane or invalid identity")
    provider, channel, reviewed = LANES[lane]
    states = {}
    build = row["build"]
    if build is not None:
        fields(build, "target observed_on run_id artifact_sha256 signature", "build")
        require(build["target"] == target, "wrong build target")
        require(iso(build["observed_on"]) <= as_of, "future build receipt")
        require(ident(build["run_id"]) and hex_digest(build["artifact_sha256"], 64), "invalid artifact receipt")
        require(build["signature"] in SIGNATURES[lane], "invalid signature status for lane")
        states["build"] = build["signature"]
    else:
        states["build"] = "missing"
    last_day = iso(build["observed_on"]) if build else None
    release_id = None
    evidence_ids = set()
    for phase in ("upload", "review", "published", "available"):
        receipt = row[phase]
        if phase in ("upload", "review") and not reviewed:
            require(receipt is None, "unexpected submission stage for direct channel")
            states[phase] = "not_applicable"
            continue
        if receipt is None:
            states[phase] = "missing"
            continue
        fields(receipt, "target observed_on provider identity release_id channel evidence_id state", phase)
        require(receipt["target"] == target, "wrong provider target")
        require(receipt["provider"] == provider and receipt["identity"] == row["identity"], "wrong provider or app")
        require(receipt["channel"] == channel, "not production channel")
        require(ident(receipt["release_id"]) and ident(receipt["evidence_id"]), "missing provider receipt ID")
        require(receipt["evidence_id"] not in evidence_ids, "reused provider receipt")
        evidence_ids.add(receipt["evidence_id"])
        observed = iso(receipt["observed_on"])
        require(observed <= as_of and (last_day is None or observed >= last_day), "out-of-order provider receipt")
        last_day = observed
        require(release_id is None or release_id == receipt["release_id"], "unlinked provider release")
        release_id = receipt["release_id"]
        allowed = {
            "upload": {"uploaded"},
            "review": {"submitted", "in_review", "approved", "rejected"},
            "published": {"published", "not_published"},
            "available": {"available", "not_available"},
        }[phase]
        require(receipt["state"] in allowed, "invalid provider phase state")
        states[phase] = receipt["state"]
    accepted = (states["build"] != "missing"
                and (not reviewed or (states["upload"] == "uploaded" and states["review"] == "approved"))
                and states["published"] == "published" and states["available"] == "available")
    return {"lane": lane, "states": states, "receipt_complete": accepted}

def check_metric(row, as_of, max_lag):
    fields(row, "lane identity metric source evidence_id unit population segment period_start period_end observed_on count", "metric")
    lane, metric = row["lane"], row["metric"]
    require(lane in SOURCES and metric in METRICS, "unknown metric or lane")
    source, allowed = SOURCES[lane]
    require((row["source"] == source and metric in allowed) or
            (lane == "web" and row["source"] == "search_console" and metric == "search_clicks"),
            "metric not supported by source")
    unit, category = METRICS[metric]
    require(row["unit"] == unit, "wrong metric unit")
    require(ident(row["identity"]) and ident(row["population"]) and ident(row["segment"]) and ident(row["evidence_id"]), "invalid metric provenance")
    start, end, observed = (iso(row[k]) for k in ("period_start", "period_end", "observed_on"))
    require(start <= end <= observed <= as_of, "invalid metric period")
    if metric.endswith("_30d"):
        require((end - start).days == 29, "active metric must be a 30-day period")
    count = row["count"]
    require(count is None or type(count) is int and count >= 0, "invalid metric count")
    status = "unavailable" if count is None else ("stale" if (as_of - end).days > max_lag else "fresh")
    # Never collapse platforms, populations, periods, segments or proxies into a global total.
    return {key: row[key] for key in ("lane", "identity", "metric", "source", "unit", "population", "segment", "period_start", "period_end", "observed_on", "count")} | {"category": category, "status": status}

def evaluate(data):
    fields(data, "schema as_of max_data_lag_days target requested_lanes releases metrics", "manifest")
    require(type(data["schema"]) is int and data["schema"] == 1, "unsupported schema")
    as_of = iso(data["as_of"])
    max_lag = data["max_data_lag_days"]
    require(type(max_lag) is int and 0 <= max_lag <= 31, "invalid freshness policy")
    target = data["target"]
    fields(target, "version build source_sha", "target")
    require(isinstance(target["version"], str) and bool(re.fullmatch(r"\d+\.\d+\.\d+", target["version"])), "invalid target version")
    require(type(target["build"]) is int and target["build"] > 0 and hex_digest(target["source_sha"], 40), "invalid target build or source")
    requested = data["requested_lanes"]
    require(isinstance(requested, list) and requested and all(isinstance(x, str) and x in LANES for x in requested)
            and len(requested) == len(set(requested)), "invalid requested lanes")
    rows = unique(data["releases"], "lane")
    require(set(rows) <= set(requested), "unrequested release")
    releases = [check_release(rows[x], target, as_of) if x in rows else
                {"lane": x, "states": {}, "receipt_complete": False} for x in requested]
    require(isinstance(data["metrics"], list), "expected metric list")
    metrics = [check_metric(row, as_of, max_lag) for row in data["metrics"]]
    seen = set()
    for metric in metrics:
        key = tuple(metric[k] for k in ("lane", "identity", "metric", "source", "population", "segment", "period_start", "period_end"))
        require(key not in seen, "duplicate metric period")
        seen.add(key)
        require(metric["lane"] in requested, "unrequested metric")
        if metric["lane"] in rows:
            require(metric["identity"] == rows[metric["lane"]]["identity"], "wrong metric app")
    gaps = []
    for lane in requested:
        fresh = {m["category"] for m in metrics if m["lane"] == lane and m["status"] == "fresh" and m["segment"] == "all"}
        gaps.extend({"lane": lane, "missing_fresh": k} for k in ("installs", "active_users") if k not in fresh)
    return {"as_of": data["as_of"], "target": target, "release_receipts_complete": all(r["receipt_complete"] for r in releases),
            "releases": releases, "metrics": metrics, "north_star_gaps": gaps,
            "notice": "Receipt structure and consistency only; upstream evidence is not authenticated."}

def main(argv=None):
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("manifest")
    args = parser.parse_args(argv)
    try:
        with open(args.manifest, encoding="utf-8") as stream:
            result = evaluate(json.load(stream, object_pairs_hook=reject_duplicate_keys))
    except (OSError, ValueError, TypeError, KeyError):
        print("Invalid evidence manifest (inspect local sanitized input).", file=sys.stderr)
        return 2
    print(json.dumps(result, indent=2, sort_keys=True))
    return 0 if result["release_receipts_complete"] and not result["north_star_gaps"] else 1

def reject_duplicate_keys(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, "duplicate JSON key")
        result[key] = value
    return result

if __name__ == "__main__":
    sys.exit(main())

