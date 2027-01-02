"""Inspect, update English listing assets on, or commit one existing Storeflight draft."""
import base64
from collections import Counter
from copy import deepcopy
from difflib import unified_diff
import hashlib
import html
import json
import os
import re
import shutil
import stat
import struct
import sys
import tempfile
import time
from urllib.error import HTTPError, URLError
from urllib.parse import quote, unquote
import urllib.request
import xml.etree.ElementTree as ET
import zipfile
import zlib

from check_release_notes import APP, checked_notes
import read_evidence as read

PRODUCT_URL = read.BASE + read.PRODUCT
LISTING = APP / 'packaging/msstore/listing/en-US.json'
UPLOAD = 'dartpdf-windows-store.msixupload'
PICTURES = APP.parent / 'doc/marketing/app/windows'
BLOCK = 4 * 1024**2
LIMIT = 1024**3
MANIFEST_LIMIT = 1024**2
SHORT_NAME = 'DartPDF'
MANIFEST_NS = {
    'm': 'http://schemas.microsoft.com/appx/manifest/foundation/windows10',
    'u': 'http://schemas.microsoft.com/appx/manifest/uap/windows10',
}
LEGACY_MINIMUMS = ('minimumDirectXVersion', 'minimumSystemRam')


class Refused(Exception):
    """Only fixed, public diagnostics belong here."""


class Report:
    def __init__(self, summary):
        self.summary = summary
        self.phase = 'compare'
        self.secrets = []

    def __call__(self, *fields, limit=None, suffix='…'):
        # Provider messages may echo credentials, signed links or Markdown.
        require(all(isinstance(field, (str, bool, type(None))) for field in fields),
                'Unexpected summary field type.')
        line = ' '.join(str(field) for field in fields)
        for secret in self.secrets:
            if isinstance(secret, str) and secret:
                line = line.replace(secret, '[redacted]')
        line = re.sub(r'(?i)https?://dart-pdf\.com(?:/\S*)?(?=\s|$)', '[link]', line)
        line = re.sub(r'(?i)https?://\S+|bearer\s+\S+|fileUploadUrl', '[redacted]', line)
        line = re.sub(r'(?i)\b(?:sig|signature)(?:=|%3d)\S+', '[redacted]', line)
        if limit and len(line) > limit:
            line = line[:limit - len(suffix)] + suffix
        print('<pre>' + html.escape(line) + '</pre>', file=self.summary, flush=True)

    def failure(self, error):
        diagnostics = []
        if isinstance(error, Refused):
            reason = str(error)
        elif isinstance(error, HTTPError):
            reason = f'HTTP {error.code:d}'
            try:
                with error:
                    raw = error.read(read.LIMIT + 1)
                data = json.loads(raw) if len(raw) <= read.LIMIT else {}
                data = data.get('error', data)
                code = data.get('code')
                if isinstance(code, str) and re.fullmatch(r'[A-Za-z0-9_.-]{1,60}', code):
                    reason += ' ' + code
                if self.phase != 'token':
                    diagnostics = provider_details(data)
            except Exception:
                pass  # Even a malformed or unreadable error body must stay private.
        else:
            reason = type(error).__name__
        self('Failed during', self.phase, '-', reason)
        if diagnostics:
            self('Provider:', *diagnostics, limit=300)


def provider_details(data):
    fields = [data.get('target')]
    details = data.get('details')
    if isinstance(details, list):
        for item in details:
            if isinstance(item, dict):
                fields.extend((item.get('target'), item.get('code')))
    fields.append(data.get('message'))
    return [field for field in fields if isinstance(field, str) and field]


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


# microsoft/msstore-cli v0.4.5, MSStore.API/Packaged/Models/DevCenterSubmission.
# System.Text.Json writes PascalCase properties including nulls. Dictionary
# keys and untyped platform overrides are data and retain their original case.
def model(source, fields, **children):
    if source is None:
        return None
    result = {}
    for name in fields.split():
        key = name[0].lower() + name[1:]
        value = source.get(key, DEFAULTS.get(name))
        result[name] = children[name](value) if value is not None and name in children else value
    return result


DEFAULTS = dict.fromkeys("""
    AutomaticBackupEnabled CanInstallOnRemovableMedia IsGameDvrEnabled HasExternalInAppProducts
    MeetAccessibilityGuidelines AllowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies
    IsAdvancedPricingModel IsMandatoryUpdate IsPackageRollout IsLocalMultiplayer IsLocalCooperative
    IsOnlineMultiplayer IsOnlineCooperative IsBroadcastingPrivilegeGranted IsCrossPlayEnabled
""".split(), False)
DEFAULTS['PackageRolloutPercentage'] = 0


def rows(fields, **children):
    return lambda items: [model(item, fields, **children) for item in items]


def mapping(fields, **children):
    return lambda items: {key: model(item, fields, **children) for key, item in items.items()}


def store_date(value):
    # System.Text.Json trims trailing fractional zeros on ISO DateTime values.
    return re.sub(r'(\.\d*?)0+(?=Z?$)', r'\1', value).replace('.Z', 'Z').rstrip('.')


def validate_write(submission):
    price = (submission.get('pricing') or {}).get('priceId')
    require(isinstance(price, str) and price.strip() and price.strip().lower() != 'base',
            'Cannot preserve the draft price.')
    for listing in submission['listings'].values():
        for image in listing['baseListing'].get('images') or []:
            require(not image.get('description'), 'Cannot preserve a non-empty image description.')


def writable(submission):
    body = model(submission, """
        Id ApplicationCategory Pricing Visibility TargetPublishMode TargetPublishDate Listings
        HardwarePreferences AutomaticBackupEnabled CanInstallOnRemovableMedia IsGameDvrEnabled
        GamingOptions HasExternalInAppProducts MeetAccessibilityGuidelines NotesForCertification
        Status StatusDetails FileUploadUrl ApplicationPackages PackageDeliveryOptions EnterpriseLicensing
        AllowMicrosoftDecideAppAvailabilityToFutureDeviceFamilies AllowTargetFutureDeviceFamilies
        FriendlyName Trailers
    """, Pricing=lambda p: model(p, 'TrialPeriod MarketSpecificPricings PriceId IsAdvancedPricingModel'),
        TargetPublishDate=store_date,
        Listings=mapping('BaseListing PlatformOverrides', BaseListing=lambda base: model(base, """
            Keywords Description Features ReleaseNotes Images RecommendedHardware MinimumHardware
            Title LicenseTerms CopyrightAndTrademarkInfo ShortDescription ShortTitle VoiceTitle DevStudio
        """, Images=rows('FileName FileStatus Id ImageType'))),
        ApplicationPackages=rows("""
            FileName FileStatus Id Version Architecture Languages Capabilities MinimumDirectXVersion
            MinimumSystemRam
        """),
        PackageDeliveryOptions=lambda d: model(d, 'PackageRollout IsMandatoryUpdate MandatoryUpdateEffectiveDate',
            MandatoryUpdateEffectiveDate=store_date,
            PackageRollout=lambda r: model(r, 'IsPackageRollout PackageRolloutPercentage '
                                             'PackageRolloutStatus FallbackSubmissionId')),
        StatusDetails=lambda d: model(d, 'Errors Warnings CertificationReports',
            Errors=rows('Code Details'), Warnings=rows('Code Details'),
            CertificationReports=rows('Date ReportUrl')),
        GamingOptions=rows("""
            Genres IsLocalMultiplayer IsLocalCooperative IsOnlineMultiplayer IsOnlineCooperative
            IsBroadcastingPrivilegeGranted IsCrossPlayEnabled KinectDataForExternal
        """),
        Trailers=rows('Id VideoFileName VideoFileId TrailerAssets',
            TrailerAssets=mapping('Title ImageList', ImageList=rows('FileName Id Description'))))
    families = dict(body['AllowTargetFutureDeviceFamilies'] or {})
    for family in ('Desktop', 'Mobile', 'Holographic', 'Xbox'):
        families.setdefault(family, family == 'Desktop')
    body['AllowTargetFutureDeviceFamilies'] = families
    return body


def settings(submission):
    # Compare GETs independently of the CLI projection so drift in fields
    # outside the wire model (including package metadata) remains detectable.
    body = deepcopy(submission)
    drop(body, 'id', 'submissionId', 'status', 'statusDetails', 'fileUploadUrl',
         'lastModifiedDate', 'sales', 'applicationPackages')
    drop(body.get('pricing') or {}, 'isAdvancedPricingModel', 'sales')
    delivery = body.get('packageDeliveryOptions') or {}
    drop(delivery.get('packageRollout') or {}, 'packageRolloutStatus', 'fallbackSubmissionId')
    for obj, key in [(body, 'targetPublishDate'), (delivery, 'mandatoryUpdateEffectiveDate')]:
        if obj.get(key):
            obj[key] = store_date(obj[key])
    for listing in body['listings'].values():
        base = listing['baseListing']
        drop(base, 'privacyPolicy', 'supportContact', 'websiteUrl')
        for image in base.get('images') or []:
            if image.get('description') in (None, ''):
                drop(image, 'description')
    return body


def comparable(submission):
    body = settings(submission)
    for listing in body['listings'].values():
        drop(listing['baseListing'], 'releaseNotes')
    return body


def packages(submission):
    rows = deepcopy(submission['applicationPackages'])
    for row in rows:
        for key in LEGACY_MINIMUMS:
            if row.get(key) in (None, '', 'None'):
                drop(row, key)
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
        report('\n'.join(diff), limit=2000, suffix='\n… (diff truncated)')


def validate(draft, sid, version):
    require(draft['id'] == sid and draft['status'] == 'PendingCommit',
            'Expected the requested PendingCommit draft.')
    uploads = [p for p in draft['applicationPackages'] if p['fileStatus'] != 'PendingDelete']
    require(len(uploads) == 1 and uploads[0]['fileStatus'] == 'PendingUpload'
            and uploads[0]['fileName'] == UPLOAD, 'Unexpected package replacement.')
    require(uploads[0].get('version') in (None, '', version + '.0'),
            'Staged package version differs from the release.')


def listing_bases(draft):
    for language, listing in draft['listings'].items():
        yield (language, None), listing['baseListing']
        for platform, base in (listing.get('platformOverrides') or {}).items():
            yield (language, platform), base


def images(draft):
    for _, base in listing_bases(draft):
        yield from base.get('images') or []


def pending_images(draft):
    return {i['fileName'].replace('\\', '/') for i in images(draft)
            if i['fileStatus'] == 'PendingUpload'}


def picture_hash(path):
    # Check the PNG chunks and compressed scanlines, including indexed PNGs.
    require(not path.is_symlink() and path.stat().st_size <= 50_000_000,
            'Expected a local screenshot of at most 50 MB.')
    data = path.read_bytes()
    invalid = 'Invalid PNG screenshot.'
    require(data.startswith(b'\x89PNG\r\n\x1a\n') and data[8:16] == b'\0\0\0\rIHDR'
            and len(data) >= 33, invalid)
    w, h, depth, color, compression, filtering, interlace = struct.unpack('>IIBBBBB', data[16:29])
    short, long = sorted((w, h))
    require(768 <= short <= 2160 and 1366 <= long <= 3840,
            'Expected desktop screenshots from 1366 × 768 through 3840 × 2160.')
    channels = {0: 1, 2: 3, 3: 1, 4: 2, 6: 4}.get(color)
    require(channels and depth in (1, 2, 4, 8, 16) and (depth >= 8 or color in (0, 3))
            and not (color == 3 and depth == 16) and compression == filtering == 0
            and interlace in (0, 1), invalid)
    pos, palette, compressed = 8, False, bytearray()
    while True:
        size = int.from_bytes(data[pos:pos + 4], 'big')
        kind = data[pos + 4:pos + 8]
        end = pos + 8 + size
        require(end + 4 <= len(data) and zlib.crc32(data[pos + 4:end])
                == int.from_bytes(data[end:end + 4], 'big'), invalid)
        if kind == b'PLTE':
            require(0 < size <= 768 and size % 3 == 0 and not compressed, invalid)
            palette = True
        elif kind == b'IDAT':
            compressed.extend(data[pos + 8:end])
        elif kind == b'IEND':
            require(size == 0 and end + 4 == len(data) and (color != 3 or palette), invalid)
            break
        else:
            require(pos == 8 or kind[:1].islower(), invalid)
        pos = end + 4
    # Adam7 interlacing stores seven smaller passes, each with its own row width.
    passes = [(0, 0, 8, 8), (4, 0, 8, 8), (0, 4, 4, 8), (2, 0, 4, 4),
              (0, 2, 2, 4), (1, 0, 2, 2), (0, 1, 1, 2)] if interlace else [(0, 0, 1, 1)]
    rows = [1 + (len(range(x, w, dx)) * channels * depth + 7) // 8
            for x, y, dx, dy in passes for _ in range(y, h, dy)]
    decoder = zlib.decompressobj()
    try:
        pixels = decoder.decompress(compressed, sum(rows) + 1)
    except zlib.error:
        raise Refused(invalid) from None
    require(decoder.eof and not decoder.unused_data and len(pixels) == sum(rows), invalid)
    pos = 0
    for row in rows:
        require(pixels[pos] <= 4, invalid)
        pos += row
    return hashlib.sha256(data).digest()


def blob_request(url, data=None, headers=None):
    require(isinstance(url, str) and re.fullmatch(
        r'https://[a-z0-9]{3,24}\.blob\.core\.windows\.net/[^?#\s]+\?[^#\s]+', url),
        'Expected a signed HTTPS Azure blob URL.')
    request = urllib.request.Request(url.replace('+', '%2B'), data, headers or {},
                                     method='GET' if data is None else 'PUT')
    try:
        return urllib.request.build_opener(read.NoRedirect).open(request, timeout=60)
    except HTTPError as error:
        error.close()
        operation = 'read staged ZIP' if data is None else 'upload combined ZIP'
        raise Refused(f'Cannot {operation} (HTTP {error.code:d}). Check blob permissions and expiry.') from None


def download(url, file):
    try:
        with blob_request(url) as response:
            while chunk := response.read(BLOCK):
                require(file.tell() + len(chunk) <= LIMIT, 'Staged ZIP exceeds the size limit.')
                file.write(chunk)
            return response.headers['ETag']
    except Refused:
        raise
    except Exception:
        raise Refused('Cannot read staged ZIP. Check blob read permission and expiry.') from None


def upload(url, file, etag):
    # Only Put Block List replaces the blob. Keep concurrent replacements intact.
    require(etag and file.seek(0, 2) <= LIMIT, 'Missing blob ETag or oversized ZIP.')
    file.seek(0)
    prefix = os.urandom(44)
    blocks = []
    while chunk := file.read(BLOCK):
        block = base64.b64encode(prefix + len(blocks).to_bytes(4, 'big')).decode()
        with blob_request(url + '&comp=block&blockid=' + quote(block, safe=''), chunk):
            blocks.append(f'<Uncommitted>{block}</Uncommitted>')
    body = ('<BlockList>' + ''.join(blocks) + '</BlockList>').encode()
    with blob_request(url + '&comp=blocklist', body,
                      {'If-Match': etag, 'x-ms-blob-content-type': 'application/zip'}):
        pass


def checked_entries(archive):
    entries = archive.infolist()
    require(sum(i.file_size for i in entries) <= LIMIT, 'Expanded ZIP exceeds the size limit.')
    seen = set()
    for item in entries:
        name = item.filename
        require(stat.S_IFMT(item.external_attr >> 16) in (0, stat.S_IFREG)
                and item.compress_type in (zipfile.ZIP_STORED, zipfile.ZIP_DEFLATED)
                and not item.flag_bits & 1 and name == item.orig_filename
                and name.casefold() not in seen and '\\' not in name and ':' not in name
                and not {'', '.', '..'}.intersection(name.split('/')),
                'Unexpected ZIP entry.')
        seen.add(name.casefold())
    return entries


def hashes(file):
    try:
        with zipfile.ZipFile(file) as archive:
            result = {}
            for item in checked_entries(archive):
                require(item.file_size, 'Unexpected ZIP entry.')
                with archive.open(item) as source:
                    result[item.filename] = hashlib.file_digest(source, 'sha256').digest()
            return result
    except Refused:
        raise
    except Exception:
        raise Refused('Cannot verify staged ZIP integrity.') from None


class ManifestBuilder(ET.TreeBuilder):
    def doctype(self, name, pubid, system):
        # Reject the declaration before the parser can expand custom entities.
        raise Refused('Unexpected manifest DTD.')


def unpack_archive(archive, name, target):
    # Both nested archives can be large. Keep them seekable without buffering in RAM.
    item = archive.getinfo(name)
    require(0 < item.file_size <= LIMIT, 'Unexpected archive size.')
    with archive.open(item) as source:
        shutil.copyfileobj(source, target, BLOCK)
    require(target.tell() == item.file_size, 'Incomplete archive.')


def package_matches(file, title, version):
    with tempfile.TemporaryFile() as upload_file, tempfile.TemporaryFile() as package_file:
        with zipfile.ZipFile(file) as staged:
            unpack_archive(staged, UPLOAD, upload_file)
        with zipfile.ZipFile(upload_file) as upload:
            names = {item.filename for item in checked_entries(upload)}
            package, = [name for name in names if name.lower().endswith('.msix')]
            require('/' not in package and names <= {package, package.rsplit('.', 1)[0] + '.appxsym'},
                    'Unexpected package upload entries.')
            unpack_archive(upload, package, package_file)
        with zipfile.ZipFile(package_file) as msix:
            checked_entries(msix)
            manifest = msix.getinfo('AppxManifest.xml')
            require(0 < manifest.file_size <= MANIFEST_LIMIT, 'Unexpected manifest size.')
            xml = msix.read(manifest)

    root = ET.fromstring(xml, parser=ET.XMLParser(target=ManifestBuilder()))
    display, = root.findall('m:Properties/m:DisplayName', MANIFEST_NS)
    tile, = root.findall('m:Applications/m:Application/u:VisualElements', MANIFEST_NS)
    identity, = root.findall('m:Identity', MANIFEST_NS)
    return (root.tag == '{' + MANIFEST_NS['m'] + '}Package'
            and display.text == title and len(display) == 0
            and tile.get('DisplayName') == SHORT_NAME and identity.get('Version') == version + '.0')


def inspect_zip(draft, report, *, checking=False, title=None, version=None):
    report.phase = 'inspect staged ZIP'
    zip_error = 'Cannot verify the staged ZIP against the draft.'
    package_error = 'Cannot verify the staged package name and version.'
    readable = matches = name_matches = False
    try:
        with tempfile.TemporaryFile() as file:
            download(draft.get('fileUploadUrl'), file)
            readable = True
            matches = hashes(file).keys() == {UPLOAD} | pending_images(draft)
            if matches and title is not None:
                name_matches = package_matches(file, title, version)
    except Exception:
        # Never expose blob URLs, provider responses, archive paths or XML errors.
        if not checking:
            raise Refused(package_error if matches else zip_error) from None
        name_matches = False
    report('Staged ZIP readable', readable, 'matches draft', matches)
    if title is not None:
        report('Staged package name matches', name_matches)
    if not checking:
        require(matches, zip_error)
        require(title is None or name_matches, package_error)


def image_key(image):
    description = image.get('description')
    return (image['fileName'].replace('\\', '/'), image['imageType'], image['fileStatus'],
            '' if description is None else description)


def same_image(left, right):
    return image_key(left) == image_key(right) and (
        left.get('id') is None or right.get('id') is None or left['id'] == right['id'])


def pictures_match(expected, actual, report):
    # The Store assigns IDs and may return the new screenshots in display order.
    def split(rows):
        pending, existing = [], []
        for image in rows:
            key = image_key(image)
            if key[1:3] == ('Screenshot', 'PendingUpload'):
                pending.append(image)
            else:
                existing.append(image)
        return pending, existing

    wanted, old = split(expected)
    found, saved = split(actual)
    # Each requested path is unique. Check counts too so duplicates cannot hide.
    by_key = {image_key(image): image for image in found}
    if len(wanted) != len(found) or len(by_key) != len(found):
        return False
    for image in wanted:
        match = by_key.get(image_key(image))
        if match is None or not same_image(image, match):
            return False
    # A deletion may already have taken effect. Keep all other rows in order.
    index = 0
    for image in old:
        if index < len(saved) and same_image(image, saved[index]):
            index += 1
        elif (image['imageType'], image['fileStatus']) != ('Screenshot', 'PendingDelete'):
            return False
    if index != len(saved):
        return False
    if list(map(image_key, wanted)) != list(by_key):
        report('Screenshot order differs from filename order. Shoppers may see a different order.')
    return True


def verify_images(body, actual, report):
    # Remove only verified arrays from the subsequent whole-draft comparison.
    bases = dict(listing_bases(actual))
    for key, base in listing_bases(body):
        if 'images' not in base or key not in bases or 'images' not in bases[key]:
            continue
        expected, saved = base.pop('images'), bases[key].pop('images')
        if key == ('en-us', None):
            require(pictures_match(expected, saved or [], report), 'Saved pictures did not match.')
        elif expected != saved:
            require(expected is not None and saved is not None and len(expected) == len(saved)
                    and all(same_image(a, b) for a, b in zip(expected, saved)),
                    'Other listing images changed during save.')


def stage_pictures(body, url, report):
    report.phase = 'validate pictures'
    paths = sorted(PICTURES.glob('*.png'))
    require(1 <= len(paths) <= 10, 'Expected 1 to 10 desktop screenshots.')
    require(all('\\' not in p.name and ':' not in p.name for p in paths),
            'Unexpected screenshot filename.')
    files = {'en-us/Screenshot_' + p.name: p for p in paths}
    pictures = {name: picture_hash(path) for name, path in files.items()}
    base = english(body)
    previous = base.get('images') or []
    replacement = []
    existing = {}
    for image in previous:
        if image['imageType'] == 'Screenshot':
            if image['fileStatus'] == 'PendingUpload' and image_key(image)[0] in files:
                existing[image_key(image)[0]] = image
                continue
            image = dict(image, fileStatus='PendingDelete')
        replacement.append(image)
    for name in files:
        row = dict(fileName=name, imageType='Screenshot', fileStatus='PendingUpload')
        if existing.get(name, {}).get('id') is not None:
            row['id'] = existing[name]['id']
        replacement.append(row)
    report.phase = 'read staged ZIP'
    with tempfile.TemporaryFile() as file:
        etag = download(url, file)
        current = hashes(file)
        # A previous attempt may have committed the blocks but missed the Store PUT.
        expected = {UPLOAD} | pending_images(body)
        require(current.keys() in (expected, expected | pictures.keys()) and
                all(current[k] == pictures[k] for k in pictures.keys() & current.keys()),
                'Unexpected staged package or pictures.')
        base['images'] = replacement
        require(pending_images(body) == (expected - {UPLOAD}) | pictures.keys(),
                'Cannot replace unrelated pending uploads.')
        if current.keys() != expected | pictures.keys():
            report.phase = 'upload pictures'
            with zipfile.ZipFile(file, 'a', zipfile.ZIP_DEFLATED) as archive:
                for name, path in files.items():
                    if name not in current:
                        archive.write(path, name)
            require(hashes(file) == current | pictures, 'Combined ZIP verification failed.')
            upload(url, file, etag)
            report.phase = 'verify uploaded ZIP'
            with tempfile.TemporaryFile() as saved:
                download(url, saved)
                require(hashes(saved) == current | pictures, 'Uploaded ZIP verification failed.')
    report('Package and picture hashes verified.')
    return not pictures_match(replacement, previous, report)


class Store:
    def __init__(self, sid):
        self.url = submission_url(sid)
        self.token = read.token_for_store()
        self.headers = {'Authorization': 'Bearer ' + self.token, 'Content-Type': 'application/json; charset=utf-8'}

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
    require(action in ('check', 'save-title', 'save-notes', 'save-description', 'save-pictures', 'submit'), 'Invalid action.')
    require(action == 'check' or confirm == f'DARTPDF:{version}.0:{sid}:{action}',
            'Confirmation does not match the requested write.')
    require(version, 'Missing version.')
    _, notes = checked_notes(APP, version)
    listing = json.loads(LISTING.read_text(encoding='utf-8'))
    title = listing.get('productName')
    require(isinstance(title, str) and title.strip(), 'Missing English productName.')
    description = listing['description']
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

    url = draft.get('fileUploadUrl')
    report.secrets.append(url)
    if isinstance(url, str):
        for signature in re.findall(r'[?&]sig=([^&]+)', url):
            report.secrets.extend((signature, unquote(signature)))
    report('Submission', sid, draft['status'])
    for p in draft['applicationPackages']:
        report('Package', p['fileName'], p['fileStatus'], p.get('version') or '')
    report('Listing languages', ', '.join(sorted(draft['listings'])))
    title_matches = normalized(english(draft).get('title')) == normalized(title)
    report('en-us title matches', title_matches)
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
    edits = {'save-title': ('title', title, 'title'),
             'save-notes': ('releaseNotes', notes, 'notes'),
             'save-description': ('description', description, 'description')}
    if action == 'check':
        counts = Counter((i['imageType'], i['fileStatus']) for i in images(draft))
        report('Listing images', str(sum(counts.values())))
        for (kind, status), count in sorted(counts.items()):
            report(kind, status, str(count))
        inspect_zip(draft, report, checking=True, title=title, version=version)
    elif action in edits or action == 'save-pictures':
        validate_write(draft)
        body = deepcopy(draft)
        if action == 'save-pictures':
            label = 'pictures'
            if not stage_pictures(body, url, report):
                report('Pictures already saved.')
                return
        else:
            field, value, label = edits[action]
            english(body)[field] = value
        report.phase = 'save ' + label
        store.exchange('PUT', writable(body))
        report.phase = 'read back'
        saved = store.get(store.url)
        require(saved['id'] == sid, 'Submission identity mismatch.')
        body, actual = settings(body), settings(saved)
        if action in edits:
            require(normalized(english(saved).get(field)) == normalized(value),
                    f'Saved {label} did not match.')
            english(actual)[field] = value
        else:
            verify_images(body, actual, report)
        changed = changed_fields(body, actual)
        if packages(saved) != packages(draft):
            changed.append('applicationPackages')
        if changed:
            report('Other changed fields', ', '.join(sorted(changed)))
            raise Refused('Other fields changed during save.')
        validate(saved, sid, version)
        report(f'Saved {label} verified.')
    elif action == 'submit':
        require(title_matches or english(draft).get('title') == SHORT_NAME,
                'Save and verify the English title before submission.')
        require(notes_match, 'Save and verify the English notes before submission.')
        if not title_matches:
            inspect_zip(draft, report, title=title, version=version)
        elif pending_images(draft):
            inspect_zip(draft, report)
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
