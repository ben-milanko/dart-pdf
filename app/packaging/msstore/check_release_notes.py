"""Validate the exact app-version notes before staging a Windows Store draft."""
import argparse
import json
from pathlib import Path
import re

APP = Path(__file__).resolve().parents[2]


def checked_notes(app: Path, requested: str | None = None) -> tuple[str, str]:
    versions = re.findall(r'^version:\s*(\d+\.\d+\.\d+)\+\d+\s*$',
                          (app / 'pubspec.yaml').read_text(encoding='utf-8'), re.M)
    if len(versions) != 1 or (requested and requested != versions[0]):
        raise ValueError('Windows package version must match app/pubspec.yaml')
    version = versions[0]
    notes = (app / f'release-notes/{version}-stores.txt').read_text(encoding='utf-8').strip()
    listing = json.loads((app / 'packaging/msstore/listing/en-US.json').read_text(encoding='utf-8'))
    expected_title = f'DartPDF {version}\n\n'
    if (not notes.startswith(expected_title) or not notes[len(expected_title):].strip()
            or listing.get('releaseNotes', '').strip() != notes):
        raise ValueError(f'Update Microsoft Store What\'s New to the exact notes for {version}')
    return version, notes


if __name__ == '__main__':
    parser = argparse.ArgumentParser()
    parser.add_argument('--version')
    args = parser.parse_args()
    try:
        version, notes = checked_notes(APP, args.version)
    except (ValueError, OSError, AttributeError) as error:
        parser.exit(1, f'{error}\n')
    print(f"Microsoft Store What's New for {version}:\n\n{notes}\n")
    print('Set this text on the matching production draft and reopen it to verify before certification.')
