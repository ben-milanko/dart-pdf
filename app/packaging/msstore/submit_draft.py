"""Inspect, update English copy on, or commit one existing Storeflight draft."""
from copy import deepcopy
from difflib import unified_diff
import html
import json
import os
import re
import sys
import time
from urllib.error import HTTPError, URLError
import urllib.request

from check_release_notes import APP, checked_notes
import read_evidence as read

PRODUCT_URL = read.BASE + read.PRODUCT
LISTING = APP / 'packaging/msstore/listing/en-US.json'
UPLOAD = 'dartpdf-windows-store.msixupload'
LEGACY_MINIMUMS = ('minimumDirectXVersion', 'minimumSystemRam')


class Refused(Exception):
    """Only fixed, public diagnostics belong here."""


class Report:
    def __init__(self, summary):
        self.summary = summary
        self.phase = 'compare'
        self.secrets = []

    def __call__(self, *fields, limit=None):
        # Provider messages may echo credentials, signed links or Markdown.
        require(all(isinstance(field, (str, bool, type(None))) for field in fields),
                'Unexpected summary field type.')
        line = ' '.join(str(field) for field in fields)
        for secret in self.secrets:
            if isinstance(secret, str) and secret:
                line = line.replace(secret, '[redacted]')
        line = re.sub(r'(?i)https?://dart-pdf\.com(?:/\S*)?(?=\s|$)', '[link]', line)
        line = re.sub(r'(?i)https?://\S+|bearer\s+\S+|fileUploadUrl', '[redacted]', line)
        if limit and len(line) > limit:
            line = line[:limit] + '\n… (diff truncated)'
        print('<pre>' + html.escape(line) + '</pre>', file=self.summary, flush=True)

    def failure(self, error):
        if isinstance(error, Refused):
            reason = str(error)
        elif isinstance(error, HTTPError):
            reason = f'HTTP {error.code:d}'
            try:
                with error:
                    raw = error.read(read.LIMIT + 1)
                code = json.loads(raw).get('code') if len(raw) <= read.LIMIT else None
                if isinstance(code, str) and re.fullmatch(r'[A-Za-z0-9_.-]{1,60}', code):
                    reason += ' ' + code
            except Exception:
                pass  # Even a malformed or unreadable error body must stay private.
        else:
            reason = type(error).__name__
        self('Failed during', self.phase, '-', reason)


def changed_fields(before, after):
    return sorted(k for k in before.keys() | after.keys()
                  if k not in before or k not in after
                  or read.canonical(before[k]) != read.canonical(after[k]))


def require(condition, message):
    if not condition:
        raise Refused(message)


def submission_url(sid):
    require(re.fullmatch('[0-9]+', sid), 'Invalid submission ID.')
    return PRODUCT_URL + '/submissions/' + sid


def drop(obj, *keys):
    for key in keys:
        obj.pop(key, None)


def writable(submission):
    # https://learn.microsoft.com/windows/uwp/monetize/manage-app-submissions
    body = deepcopy(submission)
    drop(body, 'id', 'submissionId', 'status', 'statusDetails', 'fileUploadUrl',
         'lastModifiedDate', 'sales')
    drop(body.get('pricing') or {}, 'isAdvancedPricingModel', 'sales')
    delivery = body.get('packageDeliveryOptions') or {}
    drop(delivery.get('packageRollout') or {}, 'packageRolloutStatus', 'fallbackSubmissionId')
    for listing in body['listings'].values():
        for base in [listing['baseListing'], *(listing.get('platformOverrides') or {}).values()]:
            drop(base, 'privacyPolicy', 'supportContact', 'websiteUrl')
    # These Windows 8 minimums are required on PUT even when ignored.
    body['applicationPackages'] = [
        dict(fileName=p['fileName'], fileStatus=p['fileStatus'],
             **{key: p.get(key) or 'None' for key in LEGACY_MINIMUMS})
        for p in body['applicationPackages']
    ]
    return body


def comparable(submission):
    body = writable(submission)
    del body['applicationPackages']
    for listing in body['listings'].values():
        drop(listing['baseListing'], 'releaseNotes')
    return body


def packages(submission):
    rows = deepcopy(submission['applicationPackages'])
    for row in rows:
        drop(row, *LEGACY_MINIMUMS)
    return sorted(map(read.canonical, rows))


def english(draft):
    return draft['listings']['en-us']['baseListing']


def normalized(text):
    return (text or '').replace('\r\n', '\n').strip()


def report_description(report, draft, description):
    current = normalized(english(draft).get('description'))
    expected = normalized(description)
    report('en-us description matches', current == expected)
    if current != expected:
        diff = unified_diff(current.splitlines(), expected.splitlines(),
                            fromfile='draft', tofile='repository', n=1, lineterm='')
        report('\n'.join(diff), limit=2000)


def validate(draft, sid, version):
    require(draft['id'] == sid and draft['status'] == 'PendingCommit',
            'Expected the requested PendingCommit draft.')
    uploads = [p for p in draft['applicationPackages'] if p['fileStatus'] != 'PendingDelete']
    require(len(uploads) == 1 and uploads[0]['fileStatus'] == 'PendingUpload'
            and uploads[0]['fileName'] == UPLOAD, 'Unexpected package replacement.')
    require(uploads[0].get('version') in (None, '', version + '.0'),
            'Staged package version differs from the release.')


class Store:
    def __init__(self, sid):
        self.url = submission_url(sid)
        self.token = read.token_for_store()
        self.headers = {'Authorization': 'Bearer ' + self.token, 'Content-Type': 'application/json'}

    def get(self, url):
        return read.request(url, headers=self.headers)

    def exchange(self, method, body=None):
        suffix = {'PUT': '', 'POST': '/commit', 'GET': '/status'}[method]
        data = read.canonical(body) if body is not None else None
        request = urllib.request.Request(self.url + suffix, data, self.headers, method=method)
        # Keep even repeated status timeouts inside the workflow's time budget.
        timeout = 15 if method == 'GET' else 45
        with urllib.request.build_opener(read.NoRedirect).open(request, timeout=timeout) as response:
            if method == 'GET':
                raw = response.read(read.LIMIT + 1)
                require(len(raw) <= read.LIMIT, 'Status response too large.')
                return json.loads(raw)
            # Never log the response. Reconcile both writes with a fresh read.


def transient(error):
    if isinstance(error, HTTPError):
        return error.code == 429 or 500 <= error.code < 600
    return isinstance(error, TimeoutError) or (
        isinstance(error, URLError) and isinstance(error.reason, TimeoutError))


def commit(store, report):
    report.phase = 'commit'
    try:
        store.exchange('POST')
    except Exception as error:
        report.failure(error)
        report('Checking status without repeating the commit.')
    report.phase = 'status'
    attempts = 21
    for attempt in range(attempts):
        if attempt:
            time.sleep(15)
        try:
            result = store.exchange('GET')
        except (URLError, TimeoutError) as error:
            if not transient(error) or attempt == attempts - 1:
                raise
            report.failure(error)
            continue
        state = result['status']
        report('Submission status', state)
        details = result.get('statusDetails') or {}
        for kind in ('errors', 'warnings'):
            for item in details.get(kind) or []:
                report(kind, item.get('code'), item.get('details') or item.get('message'))
        if state != 'CommitStarted':
            require(state in ('PreProcessing', 'Certification', 'Release',
                              'PendingPublication', 'Publishing', 'Published'),
                    'Commit failed or could not be confirmed. Review status before taking action.')
            return
    raise Refused('Commit still in progress. Check status before taking action.')


def run(version, sid, action, confirm, report):
    submission_url(sid)
    require(action in ('check', 'save-notes', 'save-description', 'submit'), 'Invalid action.')
    require(action == 'check' or confirm == f'DARTPDF:{version}.0:{sid}:{action}',
            'Confirmation does not match the requested write.')
    require(version, 'Missing version.')
    _, notes = checked_notes(APP, version)
    description = json.loads(LISTING.read_text(encoding='utf-8'))['description']
    require(isinstance(description, str) and description.strip(), 'Missing English description.')
    report.phase = 'token'
    store = Store(sid)
    report.secrets.append(store.token)
    report.phase = 'read app'
    app = store.get(PRODUCT_URL)
    require(app['id'] == read.PRODUCT and (app.get('pendingApplicationSubmission') or {}).get('id') == sid,
            'Requested submission is not the current draft.')
    report.phase = 'read draft'
    draft = store.get(store.url)
    require(draft['id'] == sid, 'Submission identity mismatch.')

    report.secrets.append(draft.get('fileUploadUrl'))
    report('Submission', sid, draft['status'])
    for p in draft['applicationPackages']:
        report('Package', p['fileName'], p['fileStatus'], p.get('version') or '')
    report('Listing languages', ', '.join(sorted(draft['listings'])))
    notes_match = normalized(english(draft).get('releaseNotes')) == notes
    report('en-us notes match', notes_match)
    report_description(report, draft, description)
    report.phase = 'read published'
    published_id = app['lastPublishedApplicationSubmission']['id']
    published = store.get(submission_url(published_id))
    require(published['id'] == published_id, 'Published submission identity mismatch.')
    report.phase = 'compare'
    before, after = comparable(published), comparable(draft)
    changed = changed_fields(before, after)
    report('Other changed fields', ', '.join(changed) or 'none')
    validate(draft, sid, version)
    edits = {'save-notes': ('releaseNotes', notes, 'notes'),
             'save-description': ('description', description, 'description')}
    if action in edits:
        field, value, label = edits[action]
        report.phase = 'save ' + label
        body = writable(draft)
        english(body)[field] = value
        store.exchange('PUT', body)
        report.phase = 'read back'
        saved = store.get(store.url)
        require(saved['id'] == sid, 'Submission identity mismatch.')
        field_matches = normalized(english(saved).get(field)) == normalized(value)
        actual = writable(saved)
        english(actual)[field] = value
        for obj in (body, actual):
            del obj['applicationPackages']
        changed = changed_fields(body, actual)
        if packages(saved) != packages(draft):
            changed.append('applicationPackages')
        if changed:
            report('Other changed fields', ', '.join(sorted(changed)))
            raise Refused('Other fields changed during save.')
        validate(saved, sid, version)
        require(field_matches, f'Saved {label} did not match.')
        report(f'Saved {label} verified.')
    elif action == 'submit':
        require(notes_match, 'Save and verify the English notes before submission.')
        commit(store, report)


def main():
    env = os.environ
    with open(env['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as summary:
        report = Report(summary)
        try:
            run(env['VERSION'], env['SUBMISSION_ID'], env['ACTION'], env.get('CONFIRM', ''), report)
        except Exception as error:
            report.failure(error)
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
