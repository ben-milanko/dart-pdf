---
name: dartpdf-release-evidence
description: Reuse DartPDF read-only release acceptance and north-star metrics checks, after authorized provider release or analytics collection. Distinguish build, upload, review, publication, availability, installs and active users; surface evidence gaps without changing stores or experiments.
---

Before reporting a delivery or growth status, read `app/RELEASING.md` and `tool/storeflight/DELIVERY_EVIDENCE.md`. Use exact candidate version/build/source, existing release-owner ordering, and separate provider receipts. Never infer an upload or publication from a green build or merged PR. Use read-only provider data already authorized; retain exact dates, population, units, and organic/paid attribution; keep download proxies and active devices separate from install events and active users.

Run `python3 tool/storeflight/delivery_evidence.py /private/sanitized-delivery-receipts.json` against a private manifest. If the checker returns 1 or 2, explain the exact gap or malformed input; never fill the gap with guessed values or duplicate uploads. Independently confirm actual provider state/public availability before declaring delivered. Follow existing listing preservation and product-page experiment safeguards. Do not dispatch workflows, upload, submit, publish, alter listings, spend money, obtain writer credentials, or commit real evidence as part of this skill.

