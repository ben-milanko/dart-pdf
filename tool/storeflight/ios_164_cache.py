"""Offline custody and restore of the exact published ONNX pod inputs only."""
import hashlib, os, re, tarfile, tempfile, urllib.parse, urllib.request
from pathlib import Path, PurePosixPath
PIN='4553bf2bbdf6f9f9e72169d2154345a4d1ccda620f8923658f6cc99681e6a0fd'
FORMS=(
  'Release/onnxruntime-c/1.15.1-ebdcf/',
  'Release/onnxruntime-objc/1.15.1-ae7ac/',
)
SPECS={
  'Specs/Release/onnxruntime-c/1.15.1-ebdcf.podspec.json',
  'Specs/Release/onnxruntime-objc/1.15.1-ae7ac.podspec.json'
}
VERSION=b'1.17.0'
def require(s,msg):
    if not s: raise ValueError(msg)
def digest(b):return hashlib.sha256(b).hexdigest()
def manifest(raw,pin):
    require(digest(raw)==pin,'manifest digest mismatch')
    got={}
    for line in raw.decode('ascii').splitlines():
       h, p=line.split('  ',1)
       q=PurePosixPath(p)
       require(re.fullmatch(r'[0-9a-f]{64}',h) and p and q.as_posix()==p and not q.is_absolute() and '..' not in q.parts,'unsafe manifest entry')
       require(p in SPECS or p.startswith(FORMS),'unapproved cache entry')
       require(p not in got,'duplicate manifest entry')
       got[p]=h
    require(len(got)==51 and SPECS<=got.keys() and all(any(p.startswith(f) for p in got) for f in FORMS),'wrong manifest inventory')
    return got
def restore(archive,raw,dest,expected_archive,pin=PIN):
    entries={'Pods/'+p:h for p,h in manifest(raw,pin).items()}
    entries['Pods/VERSION']=digest(VERSION)
    require(not dest.exists() and not dest.is_symlink(),'cache destination must not exist')
    require(archive.stat().st_size<250_000_000,'archive too large')
    with archive.open('rb') as f:
        require(hashlib.file_digest(f,'sha256').hexdigest()==expected_archive,'archive digest mismatch')
        f.seek(0)
        with tempfile.TemporaryDirectory(prefix='.cp-cache-',dir=dest.parent) as scratch, tarfile.open(fileobj=f,mode='r|gz') as t:
            stage=Path(scratch)/'cache';stage.mkdir(mode=0o700)
            checked=set();total=0
            for m in t:
               require(m.isreg() and m.name in entries and m.name not in checked and 0<=m.size<200_000_000,'unexpected archive entry')
               total+=m.size;require(total<250_000_000,'restored inventory too large')
               stream=t.extractfile(m); target=stage/m.name;target.parent.mkdir(mode=0o700,parents=True,exist_ok=True)
               d=hashlib.sha256()
               with target.open('xb') as out:
                 for b in iter(lambda:stream.read(1<<20),b''):
                    d.update(b);out.write(b)
               require(d.hexdigest()==entries[m.name],'mismatched cache file')
               checked.add(m.name)
            require(checked==entries.keys(),'incomplete cache: missing VERSION or payload/spec pair')
            require(not dest.exists() and not dest.is_symlink(),'destination appeared during restore')
            stage.rename(dest)

ARCHIVE = '8e02d138b0dcce670e687937ae3ec6db9f323735b57285345d5de12d234d066a'
SIZE = 52_666_124

class NoRedirect(urllib.request.HTTPRedirectHandler):
    def redirect_request(self, *args, **kwargs):
        return None

def main():
    url = os.environ.pop('DARTPDF_IOS164_DEPENDENCY_URL', '')
    parsed = urllib.parse.urlsplit(url)
    host = parsed.hostname or ''
    require(parsed.scheme == 'https' and host.endswith('.storage.googleapis.com')
            and not parsed.username and not parsed.password and not parsed.port
            and not parsed.fragment, 'expected a signed Cloud Storage URL')
    require(parsed.path == '/ios-dependencies/onnx-ios58-' + ARCHIVE + '.tar.gz',
            'wrong release archive')
    query = {key.lower(): values for key, values in
             urllib.parse.parse_qs(parsed.query).items()}
    require('x-goog-signature' in query and 1 <= int(query['x-goog-expires'][0]) <= 3600,
            'expected a short-lived URL')
    lock = Path('app/ios/Podfile.lock').read_text()
    require('COCOAPODS: 1.17.0' in lock and
            'onnxruntime-c: ebdcfd8650bcbd10121c125262f99dea681b92a3' in lock and
            'onnxruntime-objc: ae7acec7a3d03eaf072d340afed7a35635c1c2a6' in lock,
            'native lock does not match the archive')
    parent = Path.home() / 'Library/Caches'
    parent.mkdir(exist_ok=True, parents=True)
    with tempfile.TemporaryDirectory(prefix='dartpdf-ios163-') as temp:
        archive = Path(temp) / 'cache.tar.gz'
        opener = urllib.request.build_opener(NoRedirect)
        with opener.open(url, timeout=90) as src, archive.open('xb') as out:
            remaining = SIZE
            while remaining:
                part = src.read(min(remaining, 1024 * 1024))
                require(bool(part), 'dependency archive truncated')
                out.write(part)
                remaining -= len(part)
            require(not src.read(1), 'dependency archive oversized')
        restore(archive, Path(__file__).with_suffix('.sha256').read_bytes(),
                parent / 'CocoaPods', ARCHIVE)
    print('Restored 51 verified CocoaPods files and the pinned cache version.')

if __name__ == '__main__':
    os.umask(0o077)
    try:
        main()
    except Exception as error:
        # Network errors may include the URL. Never emit URLs or exception values.
        raise SystemExit('DartPDF dependency restore failed (' + type(error).__name__ + ')') from None
