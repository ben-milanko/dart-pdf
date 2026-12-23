"""Synthetic store answers. No network or credentials."""
import contextlib
import io
import json
import time
import unittest
from unittest.mock import patch
from urllib.error import HTTPError

import store_reviews as reviews

NAME = 'Jane Reviewer'
SINCE = '2026-12-01'


class StoreReviewsTest(unittest.TestCase):
    def answers(self, *pages):
        mocked = patch.object(reviews, 'fetch', side_effect=pages)
        self.addCleanup(mocked.stop)
        return mocked.start()

    def test_apple_never_asks_for_the_nickname(self):
        fetch = self.answers({'data': [
            {'id': 'a', 'attributes': {'createdDate': '2026-12-02T01:02:03-08:00', 'rating': 2,
                                       'title': 'Crash', 'body': 'Text', 'territory': 'HKG'}},
            {'id': 'b', 'attributes': {'createdDate': '2026-11-02T01:02:03-08:00', 'rating': 5}}]})
        with patch('asc_inventory.token', return_value='t'):
            found = reviews.apple(SINCE)
        self.assertEqual([(r['date'], r['country']) for r in found], [('2026-12-02', 'HKG')])
        self.assertNotIn('ickname', fetch.call_args.args[0])

    def test_play_follows_pages_and_splits_the_title(self):
        def row(key, text, seconds):
            return {'reviewId': key, 'authorName': NAME, 'comments': [
                {'userComment': {'text': text, 'starRating': 3, 'appVersionName': '16.5.2',
                                 'lastModified': {'seconds': str(seconds)},
                                 'deviceMetadata': {'productName': 'Tab', 'ramMb': 2048}}},
                {'developerComment': {'text': 'reply'}}]}
        fetch = self.answers(
            {'reviews': [row('a', 'Title\tBody', 1796500000)],
             'tokenPagination': {'nextPageToken': 'next'}},
            {'reviews': [row('a', 'Edited', 1796600000)]})
        with patch.object(reviews, 'play_token', return_value='t'):
            found = reviews.play(SINCE)
        self.assertEqual([(r['title'], r['text']) for r in found],
                         [('Title', 'Body'), ('', 'Edited')])
        self.assertNotEqual(found[0]['id'], found[1]['id'])
        self.assertIn('token=next', fetch.call_args.args[0])
        self.assertNotIn(NAME, json.dumps(found))

    def test_play_with_no_reviews(self):
        self.answers({})
        with patch.object(reviews, 'play_token', return_value='t'):
            self.assertEqual(reviews.play(SINCE), [])

    def test_microsoft_and_linux_leave_names_out(self):
        self.answers({'Value': [{'id': 'g', 'date': '3/5/2026', 'rating': 4,
                                 'reviewerName': NAME, 'reviewText': 'Fine'}]})
        import sys
        sys.modules.setdefault('read_evidence', type(sys)('read_evidence'))
        with patch('read_evidence.token_for_store', return_value='t', create=True):
            found = reviews.microsoft(SINCE)
        self.answers([{'review_id': 1, 'date_created': 1796500000.0, 'rating': 20,
                       'user_display': NAME, 'summary': 'Bad', 'description': 'Broken'}])
        found += reviews.linux(SINCE)
        self.assertEqual([r['rating'] for r in found], [4, 1])
        self.assertNotIn(NAME, json.dumps(found))

    def test_masks_contact_details_but_keeps_versions(self):
        self.assertEqual(reviews.clean('me@example.com or +61 400 123 456, on 16.5.2, 2026-12-05', 99),
                         '[email] or [number], on 16.5.2, 2026-12-05')

    def test_only_fixed_addresses_and_one_token_post(self):
        for url, form in [('https://example.com', None), (reviews.PLAY + '/1:reply', None),
                          (reviews.APPLE, {}), (reviews.PLAY + '/1:reply', {})]:
            with patch.object(reviews, 'build_opener') as opener, self.assertRaises(ValueError):
                reviews.fetch(url, form=form)
            opener.assert_not_called()

    def run_main(self, store):
        output = io.StringIO()
        with contextlib.redirect_stdout(output), patch.dict(reviews.STORES, {'linux': store}):
            reviews.main('linux')
        return output.getvalue().splitlines()

    def test_no_field_can_carry_a_workflow_command(self):
        for attack in ['##[add-mask]crash', 'Crash ##[error]x', '#\u200b#[add-matcher]x',
                       '::add-mask::x', 'a\n::error::x', 'a\r##[group]b', 'a\u2028::error::b',
                       '\\##[error]x', '\x1b[2J##[error]x']:
            item = reviews.review('linux', attack, attack, 1, attack, attack, version=attack,
                                  language=attack, os=attack, device=attack, country=attack)
            lines = self.run_main(lambda since: [item])
            self.assertEqual(len(lines), 2)
            # What the runner looks for: "::" first, or "##[" anywhere.
            self.assertTrue(lines[0].startswith('{'))
            self.assertNotIn('#', lines[0])
            self.assertTrue(lines[0].isascii() and lines[0].isprintable())
            self.assertEqual(json.loads(lines[0]), item)
            self.assertIn('checked, 1 since', lines[1])

    def test_every_field_is_cleaned_masked_and_short(self):
        long = 'me\u200b@example.com ' + 'x' * 100_000
        item = reviews.review('linux', 1, long, 99, long, long, version=long, os={'a': long},
                              device='\U000e0041\u202eTab', ram_mb=2048)
        self.assertNotIn('example', json.dumps(item))
        self.assertEqual((item['rating'], item['device'], item['ram_mb']), (5, 'Tab', '2048'))
        for name, value in item.items():
            limit = reviews.TEXT if name in ('title', 'text') else reviews.FIELD
            self.assertLessEqual(len(str(value)), limit + len(' [cut]'), name)

    def test_windows_versions_are_not_phone_numbers(self):
        item = reviews.review('microsoft', 1, '', 1, '', '', os='10.0.26100.4652')
        self.assertEqual(item['os'], '10.0.26100.4652')

    def test_a_huge_review_is_quick(self):
        started = time.monotonic()
        for text in ['a' * 2_000_000, 'a@' * 1_000_000, '1' * 2_000_000, '12345678 x' * 200_000]:
            reviews.clean(text, reviews.TEXT)
        self.assertLess(time.monotonic() - started, 20)

    def test_a_flood_shows_the_newest_and_fails(self):
        items = [reviews.review('linux', i, f'2026-12-{i % 28 + 1:02}', 1, '', '')
                 for i in range(reviews.SHOWN + 5)]
        output = io.StringIO()
        with contextlib.redirect_stdout(output), self.assertRaises(SystemExit) as stop, \
                patch.dict(reviews.STORES, {'linux': lambda since: items}):
            reviews.main('linux')
        self.assertEqual(stop.exception.code, 'linux: NOT CHECKED (5 more reviews not shown)')
        lines = output.getvalue().splitlines()
        self.assertEqual(len(lines), reviews.SHOWN)
        self.assertEqual(json.loads(lines[0])['date'], '2026-12-28')

    def test_a_failure_is_not_an_empty_answer_and_leaks_nothing(self):
        def denied(since):
            raise HTTPError('https://secret', 403, 'secret', {}, io.BytesIO(b'secret'))

        def broken(since):
            raise KeyError('secret')
        for store, reason in [(denied, 'HTTP 403'), (broken, 'KeyError')]:
            with self.assertRaises(SystemExit) as stop:
                self.run_main(store)
            self.assertEqual(stop.exception.code, f'linux: NOT CHECKED ({reason})')


if __name__ == '__main__':
    unittest.main()
