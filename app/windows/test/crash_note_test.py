"""Exercise actual unhandled faults in a disposable Windows process."""
import getpass
import re
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from pathlib import Path

GRAMMAR = re.compile(
    rb"DartPDF crash note 1\nApp: 16\.7\.1 \(65\), Direct download\n"
    rb"System: Windows \d{1,3}(?:\.\d{1,6}){3}, x64\n"
    rb"Graphics: (?:unknown|(?:NVIDIA|AMD|Intel|Microsoft|Qualcomm|Other) "
    rb"[0-9a-f]{4}:[0-9a-f]{4}, driver \d{1,5}(?:\.\d{1,5}){3})\n"
    rb"Stopped: ([0-9a-f]{8})\nWhere:"
    rb"(?:\n(?:other|[a-z0-9_.-]{1,36}\.(?:dll|exe|drv))\+0x(?:0|[1-9a-f][0-9a-f]{0,7})){1,32}"
)


def query(*args):
    return subprocess.check_output([EXE, *args], timeout=10).replace(b"\r\n", b"\n")


def from_event(args):
    return subprocess.check_output(
        ["dart", "crash_note_event.dart", *args], timeout=30
    ).replace(b"\r\n", b"\n").rstrip(b"\n")


def sample():
    # Event 1000 layout from https://learn.microsoft.com/answers/questions/3840211
    # with synthetic values in place of all machine/application details.
    xml = r"""<Event><System><Provider Name="Application Error"/>
    <EventID>1000</EventID></System><EventData>
    <Data Name="AppName">dart_pdf_editor_app.exe</Data>
    <Data Name="AppVersion">16.7.1.65</Data>
    <Data Name="AppTimeStamp">00000000</Data>
    <Data Name="ModuleName">KERNELBASE.dll</Data>
    <Data Name="ModuleVersion">10.0.26100.1</Data>
    <Data Name="ModuleTimeStamp">00000000</Data>
    <Data Name="ExceptionCode">c0000409</Data>
    <Data Name="FaultingOffset">000000000001ABCD</Data>
    <Data Name="ProcessId">0x10</Data>
    <Data Name="ProcessCreationTime">0x123</Data>
    <Data Name="AppPath">C:\Users\ExampleUser\app.exe</Data>
    <Data Name="ModulePath">C:\Windows\System32\KERNELBASE.dll</Data>
    </EventData></Event>"""
    fields = ET.fromstring(xml).findall("EventData/Data")
    args = [fields[i - 1].text for i in (1, 2, 4, 7, 8)]
    body = from_event(args)
    assert GRAMMAR.fullmatch(body)
    assert body.endswith(b"Stopped: c0000409\nWhere:\nkernelbase.dll+0x1abcd")
    assert not from_event(["another.exe", *args[1:]])


def verify_absent(start):
    # Independent service-side match. Never format the message or read paths.
    command = """
    $ErrorActionPreference = 'Stop'
    $filter = @{LogName='Application'; ProviderName='Application Error';
                Id=1000; Data='dart_pdf_editor_app.exe';
                StartTime=[DateTimeOffset]::FromUnixTimeMilliseconds(START).LocalDateTime}
    try {
      $found = Get-WinEvent -FilterHashtable $filter -MaxEvents 1
      if ($found) { throw 'Event 1000 present but native lookup failed' }
    } catch {
      if ($_.FullyQualifiedErrorId -notlike 'NoMatchingEventsFound*') { throw }
    }
    """
    subprocess.run(["pwsh", "-NoProfile", "-Command", command.replace("START", str(start))],
                   check=True, timeout=30)


def now():
    return time.time_ns() // 1_000_000


def run(root, mode, codes):
    pdf = root / "confidential-draft.pdf"
    # x64: xor eax,eax / mov [rax],eax
    pdf.write_bytes(b"%PDF-1.7\nprivate-document-marker".ljust(64) + b"\x31\xc0\x89\x00\n%%EOF")
    note = root / (mode + ".txt")
    start = now()
    child = subprocess.run([EXE, mode, note, pdf], timeout=60)
    code = child.returncode & 0xFFFFFFFF
    assert code in codes, (mode, hex(code))
    if note.exists():
        body = note.read_bytes()
        via = "filter"
    else:
        assert mode in ("abort", "fastfail", "destroy"), mode
        for _ in range(20):
            fields = query("event", str(start), str(now()))
            if fields:
                break
            time.sleep(0.5)
        if not fields and mode != "destroy":
            verify_absent(start)
            print(mode, "no event 1000 returned, using XML sample")
            sample()
            return
        assert fields, "DestroyWindow produced neither filter note nor event 1000"
        body = from_event(fields.decode("ascii").splitlines())
        via = "event 1000"
    match = GRAMMAR.fullmatch(body)
    assert match and len(body) <= 4096, mode
    stopped = int(match[1], 16)
    assert stopped == code or (mode == "destroy" and stopped in codes), (mode, hex(stopped))
    if mode == "mapped":
        assert b"Where:\nother+0x42" in body
    for secret in (str(pdf), pdf.name, getpass.getuser(), "ExampleUser",
                   "private-document-marker", "private-heap-marker", "private-stack-marker"):
        for encoding in ("utf-8", "utf-16le", "utf-16be"):
            assert secret.encode(encoding) not in body, (mode, encoding)
    print(mode, "via", via, "exit", hex(code), "stopped", hex(stopped), flush=True)


if __name__ == "__main__":
    EXE = Path(sys.argv[1]).resolve()
    with tempfile.TemporaryDirectory(prefix="ExampleUser-") as folder:
        # Run first so no earlier access violation can satisfy the fallback.
        run(Path(folder), "destroy", {0xC000041D, 0xC0000005})
        for case in ("access", "thread", "mapped"):
            run(Path(folder), case, {0xC0000005})
        run(Path(folder), "overflow", {0xC00000FD})
        run(Path(folder), "fastfail", {0xC0000409})
        run(Path(folder), "abort", {3, 0x40000015, 0xC0000409})
