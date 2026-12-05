"""Exact DartPDF 16.4 draft note update; this module cannot commit or publish."""
import hashlib
import json
import os
from pathlib import Path
import re
import subprocess
import tempfile
import sys
import urllib.request
import zipfile
import read_evidence as read
import notes164_plan as plan

REPO='ben-milanko/dart-pdf'
WF='stage-dartpdf-msstore-164-notes.yml'
TARGET=read.BASE+plan.PRODUCT+'/submissions/'+plan.DRAFT
SCOPE='DARTPDF:16.4.0.0:1152921505702603199:EN-US-NOTES-ONLY'
STEP='Save only exact English release notes'

def schema_shape(submission):
    """Report known key names, fixed type booleans and counts, never values."""
    def shape(obj, known):
        if not isinstance(obj, dict):
            return {"is_object": False}
        return {"is_object": True, "known": sorted(known.intersection(obj)),
                "unrecognized": len(set(obj)-known)}

    root = plan.WRITABLE | plan.RECEIPT | {"sales"}
    pricing_keys = {"priceId", "marketSpecificPricings", "trialPeriod", "sales",
                    "isAdvancedPricingModel"}
    origin = shape(submission, root)
    if not origin["is_object"]:
        return {"root": origin}
    pricing = submission.get("pricing")
    summary = {"root": origin, "pricing": shape(pricing, pricing_keys)}
    if isinstance(pricing, dict):
        summary["pricing"].update(
            base_is_free=pricing.get("priceId") == "Free",
            trial_is_string=isinstance(pricing.get("trialPeriod"), str),
            advanced_is_bool_or_absent=("isAdvancedPricingModel" not in pricing or
                                        isinstance(pricing["isAdvancedPricingModel"], bool)),
            has_legacy_sales=bool(pricing.get("sales")),
        )
        markets = pricing.get("marketSpecificPricings")
        summary["pricing"]["two_string_overrides"] = (
            isinstance(markets, dict) and len(markets) == 2 and
            all(isinstance(k, str) and isinstance(v, str) for k, v in markets.items())
        )
    summary["device_default_is_bool"] = isinstance(
        submission.get("allowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies"), bool)
    families = submission.get("allowTargetFutureDeviceFamilies")
    summary["device_map_is_nonempty_bools"] = (
        isinstance(families, dict) and bool(families) and
        all(isinstance(k, str) and isinstance(v, bool) for k, v in families.items()))
    packages = submission.get("applicationPackages")
    summary["packages"] = [shape(p, plan.PACKAGE_WRITE | plan.PACKAGE_RECEIPT)
                           for p in packages[:3]] if isinstance(packages, list) else None
    summary["package_count"] = len(packages) if isinstance(packages, list) else None
    # One fixed classification, not the exception text.
    try:
        plan.state(submission)
        summary["admitted"] = True
    except (plan.Refused, KeyError, TypeError):
        summary["admitted"] = False
    return summary


def once(before, first, mode, no_prior, put, journal, package_sha, phase=lambda _name: None):
    phase("provider-read")
    app,live,draft=before()
    if mode == "inspect":
        plan.ids(app)
        plan.require(live.get("id") == plan.PUBLISHED and draft.get("id") == plan.DRAFT,
                     "wrong schema evidence scope")
        print("DARTPDF_SCHEMA_SHAPES=" + json.dumps(
            {"published": schema_shape(live), "draft": schema_shape(draft)},
            sort_keys=True), flush=True)
    wire,expected=plan.prepare(app,live,draft,first,package_sha=package_sha,phase=phase)
    if wire is None:
        plan.verify(app,draft,expected)
        return 'notes_already_exact'
    if mode=='inspect':
        return 'exact_draft_eligible_for_notes_only_save'
    phase("prior-save-check")
    plan.require(mode=='save' and no_prior(), 'prior save not independently excluded')
    app2,live2,draft2=before()
    plan.require(plan.prepare(app2,live2,draft2,first,package_sha=package_sha)==(wire,expected),
                 'draft or public settings changed before the save')
    phase("save-and-readback")
    journal()
    put(wire)
    final_app,final_live,final_draft=before()
    plan.require(plan.state(final_live)==plan.state(live2), 'published baseline changed')
    plan.verify(final_app,final_draft,expected)
    return 'notes_saved_and_reopened_without_other_changes'

def request_put(path, token, wire):
    plan.require(path==TARGET,'wrong exact draft destination')
    req=urllib.request.Request(path, method='PUT', data=read.canonical(wire),
           headers={'Authorization':'Bearer '+token,'Content-Type':'application/json'})
    with urllib.request.build_opener(read.NoRedirect()).open(req,timeout=45) as res:
        plan.require(res.status==200,'Unexpected Store save response; reconcile before retry')
        # Do not print or retain the provider reply (may contain a signed upload URL).
        plan.require(len(res.read(read.LIMIT+1))<=read.LIMIT,'Unexpected response size')

def gh(path):
    return json.loads(subprocess.check_output(['gh','api',f'repos/{REPO}/{path}'],
                         stderr=subprocess.DEVNULL,timeout=30))

def retained_package():
    aid=15913317357
    rid=47474673941
    sha='702271b07518ad4d967d1ef2ad5eacd74b4809432e3dd14041dc79ec7f2582d9'
    meta=gh(f'actions/artifacts/{aid}')
    plan.require(meta['id']==aid and meta['name']=='windows-store-msix'
                 and meta['expired'] is False and meta['digest']=='sha256:'+sha
                 and meta['size_in_bytes']==33746029 and meta['workflow_run']['id']==rid
                 and meta['workflow_run']['head_sha']=='7f4f3ec6d8d44f6cc73f4767edf368ccd7b7ad25',
                 'wrong native artifact custody')
    run=gh(f'actions/runs/{rid}')
    job=gh('actions/jobs/145531188873')
    plan.require(run['head_sha']=='7f4f3ec6d8d44f6cc73f4767edf368ccd7b7ad25'
                 and run['conclusion']=='success' and job['run_id']==rid and job['conclusion']=='success'
                 and [(s['name'],s['conclusion']) for s in job['steps']
                      if s['name']=='Stage the Microsoft Store draft only']==
                       [('Stage the Microsoft Store draft only','success')],
                 'exact historical package and draft-stage job not verified')
    with tempfile.TemporaryDirectory(dir=os.environ['RUNNER_TEMP'],prefix='msstore-164-package-') as d:
        p=Path(d)/'receipt.zip'
        with p.open('xb') as out:
            subprocess.run(['gh','api',f'repos/{REPO}/actions/artifacts/{aid}/zip'],stdout=out,
                           stderr=subprocess.DEVNULL,timeout=90,check=True)
        plan.require(p.stat().st_size==33746029 and hashlib.sha256(p.read_bytes()).hexdigest()==sha,
                     'native artifact digest differs')
        with zipfile.ZipFile(p) as z:
            plan.require(z.namelist()==[plan.FILE] and z.getinfo(plan.FILE).file_size==34016522,
                         'wrong MSIX archive members')
            return hashlib.sha256(z.read(plan.FILE)).hexdigest()

def no_prior():
    run_id=int(os.environ['GITHUB_RUN_ID'])
    plan.require(os.environ['GITHUB_RUN_ATTEMPT']=='1','not a first attempt')
    counts=gh(f'actions/workflows/{WF}/runs?event=workflow_dispatch&per_page=100')
    rows=counts['workflow_runs']
    plan.require(len(rows)==counts['total_count'] and any(x['id']==run_id for x in rows),
                 'incomplete exact workflow history')
    for r in rows:
        if r['id']==run_id: continue
        plan.require(r['status']=='completed' and r['run_attempt']==1,'another writer or ambiguous attempt')
        q=gh(f"actions/runs/{r['id']}/jobs?per_page=100")
        plan.require(len(q['jobs'])==q['total_count'],'incomplete job history')
        marks=[s for j in q['jobs'] for s in j['steps'] if s['name']==STEP]
        plan.require(len(marks)==1 and marks[0]['conclusion']=='skipped','possible prior save')
    return True

def main(phase):
    phase("protected-context")
    mode=sys.argv[1:]
    plan.require(mode in (['inspect'],['save']), 'wrong action')
    env=os.environ
    plan.require(env.get('GITHUB_REPOSITORY')==REPO and env.get('GITHUB_REPOSITORY_ID')=='1264447327'
                 and env.get('GITHUB_EVENT_NAME')=='workflow_dispatch' and env.get('GITHUB_REF')=='refs/heads/main'
                 and env.get('GITHUB_REF_PROTECTED')=='true'
                 and env.get('GITHUB_WORKFLOW_REF')==f'{REPO}/.github/workflows/{WF}@refs/heads/main'
                 and re.fullmatch(r'[0-9a-f]{40}',env.get('GITHUB_SHA','')) is not None
                 and env.get('GITHUB_SHA')==env.get('GITHUB_WORKFLOW_SHA'),'wrong protected workflow')
    if mode==['save']:
        plan.require(env.get('CONFIRM_NOTES_ONLY')==SCOPE,'missing exact notes confirmation')
    phase("notes-source")
    notes=(Path(__file__).resolve().parents[2]/'release-notes/16.4.0-stores.txt').read_text()
    plan.require(plan.note_hash(notes)==plan.AFTER_SHA,'frozen notes differ')
    phase("github-native-artifact")
    package_sha=retained_package()
    plan.require(package_sha==plan.PACKAGE_SHA,"wrong exact MSIX payload")
    phase("store-authentication")
    token=read.token_for_store()
    def before():
        base=read.BASE+plan.PRODUCT
        auth={'Authorization':'Bearer '+token}
        return tuple(read.request(base+suffix,headers=auth)
                     for suffix in ('','/submissions/'+plan.PUBLISHED,'/submissions/'+plan.DRAFT))
    result=once(before,notes,mode[0],no_prior,lambda wire:request_put(TARGET,token,wire),
                lambda:print('DARTPDF_NOTES_SAVE_INTENT exact draft 1152921505702603199',flush=True), package_sha, phase)
    print(f'DARTPDF_NOTES_RECEIPT={result}',flush=True)

if __name__=='__main__':
    last = ['entry']
    try:
        main(lambda name: last.__setitem__(0, name))
    except Exception:
        # The phase is a fixed literal, never exception text or provider data.
        print(f'Exact draft notes operation stopped at phase {last[0]}. Reconcile before retry.',file=sys.stderr)
        sys.exit(1)
