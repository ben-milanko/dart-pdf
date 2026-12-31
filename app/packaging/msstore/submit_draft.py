"""Inspect, update English notes on, or commit one existing Storeflight draft."""
from copy import deepcopy
import html
import json
import os
import re
import sys
import time
import urllib.request

from check_release_notes import APP, checked_notes
import read_evidence as read

PRODUCT_URL = read.BASE + read.PRODUCT
UPLOAD = 'dartpdf-windows-store.msixupload'
LEGACY_MINIMUMS = ('minimumDirectXVersion', 'minimumSystemRam')


class Refused(Exception):
    """Only fixed, public diagnostics belong here."""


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


def matches(draft, notes):
    return (english(draft).get('releaseNotes') or '').replace('\r\n', '\n').strip() == notes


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
        with urllib.request.build_opener(read.NoRedirect).open(request, timeout=45) as response:
            if method == 'GET':
                raw = response.read(read.LIMIT + 1)
                require(len(raw) <= read.LIMIT, 'Status response too large.')
                return json.loads(raw)
            # Never log the response. Reconcile both writes with a fresh read.


def commit(store, report):
    try:
        store.exchange('POST')
    except Exception:
        report('Commit response unclear. Checking status without retrying.')
    for attempt in range(21):
        if attempt:
            time.sleep(15)
        result = store.exchange('GET')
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


def run(version, sid, action, confirm, summary):
    submission_url(sid)
    require(action in ('check', 'save-notes', 'submit'), 'Invalid action.')
    require(action == 'check' or confirm == f'DARTPDF:{version}.0:{sid}:{action}',
            'Confirmation does not match the requested write.')
    require(version, 'Missing version.')
    try:
        _, notes = checked_notes(APP, version)
    except (ValueError, OSError, AttributeError):
        raise Refused('Check the app version, release notes and English listing on main.') from None
    store = Store(sid)
    app = store.get(PRODUCT_URL)
    require(app['id'] == read.PRODUCT and (app.get('pendingApplicationSubmission') or {}).get('id') == sid,
            'Requested submission is not the current draft.')
    draft = store.get(store.url)
    require(draft['id'] == sid, 'Submission identity mismatch.')

    def report(*fields):
        # Provider messages may echo credentials, signed links or Markdown.
        require(all(isinstance(field, (str, bool, type(None))) for field in fields),
                'Unexpected summary field type.')
        line = ' '.join(str(field) for field in fields)
        for secret in (store.token, draft.get('fileUploadUrl')):
            if secret:
                line = line.replace(secret, '[redacted]')
        line = re.sub(r'(?i)https?://\S+|bearer\s+\S+|fileUploadUrl', '[redacted]', line)
        print('<pre>' + html.escape(line) + '</pre>', file=summary, flush=True)

    report('Submission', sid, draft['status'])
    for p in draft['applicationPackages']:
        report('Package', p['fileName'], p['fileStatus'], p.get('version') or '')
    report('Listing languages', ', '.join(sorted(draft['listings'])))
    report('en-us notes match', matches(draft, notes))
    published_id = app['lastPublishedApplicationSubmission']['id']
    published = store.get(submission_url(published_id))
    require(published['id'] == published_id, 'Published submission identity mismatch.')
    before, after = comparable(published), comparable(draft)
    changed = sorted(k for k in before.keys() | after.keys()
                     if k not in before or k not in after or before[k] != after[k])
    report('Other changed fields', ', '.join(changed) or 'none')
    validate(draft, sid, version)
    if action == 'save-notes':
        body = writable(draft)
        english(body)['releaseNotes'] = notes
        store.exchange('PUT', body)
        saved = store.get(store.url)
        validate(saved, sid, version)
        require(matches(saved, notes), 'Saved notes do not match.')
        require(packages(saved) == packages(draft), 'Package rows changed during save.')
        actual = writable(saved)
        english(actual)['releaseNotes'] = notes
        for obj in (body, actual):
            del obj['applicationPackages']
        require(read.canonical(actual) == read.canonical(body), 'Other writable fields changed during save.')
        report('Saved notes verified.')
    elif action == 'submit':
        require(matches(draft, notes), 'Save and verify the English notes before submission.')
        commit(store, report)


def main():
    env = os.environ
    with open(env['GITHUB_STEP_SUMMARY'], 'a', encoding='utf-8') as summary:
        try:
            run(env['VERSION'], env['SUBMISSION_ID'], env['ACTION'], env.get('CONFIRM', ''), summary)
        except Refused as error:
            print(str(error), file=summary)
            return 1
        except Exception:
            print('Release validation or Store request failed. Verify the draft before retrying.', file=summary)
            return 1
    return 0


if __name__ == '__main__':
    sys.exit(main())
