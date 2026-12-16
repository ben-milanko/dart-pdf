"""Sign exactly one reviewed retained APK, without uploading to any store."""
from pathlib import Path
import base64
import json
import os
import re
import sys
import tempfile
import zipfile

from retained_android_assets import REPO, SIGNER, apk_payload, command, download, member, sha

SOURCE = '8ac63ce60d68078ba9234558f7963be9e4ef8aee'
RUN = 47488976857
ARTIFACT = 15919273192
ARCHIVE = '7cb618cabcf7de95346aa7f1467753e6446cccd2b3d1edf50ce2bb4b3a2f6490'
APK = '3ba56e6132a6cabc2ef297b564f94cf2bbf900812e0be0a641566b8821c05594'
IDENTITY = b"package: name='dev.milanko.dartpdf' versionCode='59' versionName='16.4.0'"
RECIPIENT_SHA256 = 'bf4fcf2ac4269aaad95fe097b53a13bd00b65287f76d2ef93430da4f25668952'
KEY_NAMES = ('ANDROID_KEYSTORE_BASE64', 'ANDROID_KEYSTORE_PASSWORD',
             'ANDROID_KEY_ALIAS', 'ANDROID_KEY_PASSWORD')


def check(condition, message):
    if not condition:
        raise ValueError(message)


def check_run():
    expected = {'GITHUB_REPOSITORY': REPO, 'GITHUB_REPOSITORY_ID': '1264447327',
                'GITHUB_REF': 'refs/heads/main', 'GITHUB_EVENT_NAME': 'workflow_dispatch'}
    check(all(os.environ.get(k) == v for k, v in expected.items()), 'Wrong workflow context')


def read_apk(archive):
    check(sha(archive.read_bytes()) == ARCHIVE, 'Wrong retained archive')
    with zipfile.ZipFile(archive) as z:
        return member(z, 'flutter-apk/app-release.apk', APK)


def validate_signed(report):
    text = report.decode()
    check(re.findall(r'^Signer #[0-9]+ certificate SHA-256 digest: ([a-f0-9]+)$', text, re.M)
          == [SIGNER], 'Wrong or multiple APK signers')
    check('Signer #1 certificate DN: CN=DartPDF' in text and 'Android Debug' not in text
          and 'Verified using v2 scheme (APK Signature Scheme v2): true' in text
          and 'Verified using v3 scheme (APK Signature Scheme v3): true' in text,
          'Expected DartPDF production signing schemes')


def recipient():
    raw = json.loads(Path(os.environ['GITHUB_EVENT_PATH']).read_text())['inputs']['recipient_certificate']
    check(isinstance(raw, str) and len(raw) <= 6000 and re.fullmatch(
        r'-----BEGIN CERTIFICATE-----\r?\n[A-Za-z0-9+/=\r\n]+-----END CERTIFICATE-----\s*', raw
    ), 'Supply exactly one recipient certificate')
    return raw


def sign(archive, out, *, test_copy=False):
    sdk = Path(os.environ['ANDROID_HOME']) / 'build-tools/36.1.0'
    aapt, align, signer = (str(sdk / n) for n in ('aapt2', 'zipalign', 'apksigner'))
    cert_text = None if test_copy else recipient()
    with tempfile.TemporaryDirectory(prefix='dartpdf-direct-sign-') as tmp:
        root = Path(tmp)
        original, signed, ks, cert = (root / n for n in ('ci.apk','app-release.apk','upload.jks','recipient.pem'))
        original.write_bytes(read_apk(archive))
        badging = command([aapt, 'dump', 'badging', str(original)])
        check(badging.startswith(IDENTITY + b' '), 'Unexpected app or version')
        command([align, '-c', '-P', '16', '4', str(original)])
        if not test_copy:
            cert.write_text(cert_text)
            check(sha(command(['openssl', 'x509', '-in', str(cert), '-outform', 'DER']))
                  == RECIPIENT_SHA256, 'Wrong exact custodian certificate')
            details = command(['openssl', 'x509', '-in', str(cert), '-noout', '-text'])
            check(b'Public Key Algorithm: rsaEncryption' in details
                  and re.search(rb'Public-Key: \((3072|4096) bit\)', details), 'Use a 3072- or 4096-bit RSA recipient')
        check(all(os.environ.get(k) for k in KEY_NAMES), 'Missing existing signing configuration')
        ks.write_bytes(base64.b64decode(os.environ.pop(KEY_NAMES[0]), validate=True))
        try:
            command([signer, 'sign', '--ks', str(ks), '--ks-key-alias', os.environ[KEY_NAMES[2]],
                     '--ks-pass', 'env:' + KEY_NAMES[1], '--key-pass', 'env:' + KEY_NAMES[3],
                     '--v1-signing-enabled', 'false', '--v2-signing-enabled', 'true',
                     '--v3-signing-enabled', 'true', '--v4-signing-enabled', 'false',
                     '--out', str(signed), str(original)])
        finally:
            ks.unlink()
            for name in KEY_NAMES:
                os.environ.pop(name, None)
        validate_signed(command([signer, 'verify', '--verbose', '--print-certs', str(signed)]))
        command([align, '-c', '-P', '16', '4', str(signed)])
        check(command([aapt, 'dump', 'badging', str(signed)]) == badging
              and apk_payload(signed) == apk_payload(original), 'APK payload changed')
        if test_copy:
            # Fail closed rather than test a merely equivalent signature.
            exact = signed.read_bytes()
            check(sha(exact) == 'f7b6147c44042b86c498259ae0f8706123cdae0cc793afa07ed41113cf92e8f6',
                  'Test copy is not byte-identical to the retained release APK')
            with out.open('xb') as f:
                f.write(exact)
            print('Exact same retained release APK reproduced for the local upgrade test only.')
            return
        out.mkdir(exist_ok=False)
        cipher = out / 'app-release.apk.cms'
        command(['openssl','cms','-encrypt','-aes256','-binary','-in',str(signed),'-outform','DER',
                 '-out',str(cipher),str(cert)])
        receipt = {'source': SOURCE, 'run': RUN, 'artifact': ARTIFACT, 'original_sha256': APK,
                   'signed_sha256': sha(signed.read_bytes()), 'encrypted_sha256': sha(cipher.read_bytes()),
                   'signer_sha256': SIGNER, 'app_id': 'dev.milanko.dartpdf', 'app_version': '16.4.0+59'}
        (out / 'signing-receipt.json').write_text(json.dumps(receipt, indent=2) + '\n')
    print('Verified exact production APK; only encrypted APK and receipt may be retained.')


def main():
    os.umask(0o077)
    check_run()
    archive = Path(os.environ['RUNNER_TEMP']) / 'dartpdf-164-ci.zip'
    if sys.argv[1:] == ['fetch']:
        check(not archive.exists(), 'Refusing archive replacement')
        download(ARTIFACT, RUN, ARCHIVE, archive, {'source': SOURCE})
        read_apk(archive)
    elif sys.argv[1:] == ['sign']:
        sign(archive, Path(os.environ['RUNNER_TEMP']) / 'dartpdf-164-encrypted')
    elif sys.argv[1:] == ['sign-test-copy']:
        check(os.environ.get('GITHUB_WORKFLOW_REF', '').startswith(
            REPO + '/.github/workflows/test-dartpdf-164-direct-upgrade.yml@refs/heads/main'),
              'Plaintext output allowed only for the protected test workflow scratch')
        sign(archive, Path(os.environ['RUNNER_TEMP']) / 'dartpdf-164-upgrade.apk', test_copy=True)
    else:
        raise ValueError('Expected fetch, sign or exact test-copy operation')


if __name__ == '__main__':
    try:
        main()
    except Exception:
        print('Direct APK staging refused. No plaintext output is uploaded.', file=sys.stderr)
        sys.exit(1)
