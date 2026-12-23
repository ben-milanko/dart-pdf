# Reading store reviews every day

`store-reviews.yml` runs daily and prints the last 30 days of reviews, one JSON
object a line, through `tool/storeflight/store_reviews.py <store>`. It exists so
bug reports left in reviews get looked at. It only reads: apart from the token
exchanges, `fetch` allows a GET to one fixed address per store.

| Store | Source | Limits |
| --- | --- | --- |
| App Store (iOS, macOS) | `customerReviews`, App Store Connect API | No app version or platform |
| Google Play | Reply to Reviews API | Last week only, no star-only ratings, service account needs the reviews permission |
| Microsoft Store | Store analytics API | Uses the existing certificate |
| Ubuntu and GNOME software centres | GNOME's public review service (ODRS) | No credentials |

The Snap Store itself collects votes, not written reviews. pub.dev and direct
downloads have none.

- The log is public. Names are never printed, and emails and long numbers in the
  text are masked. Failures print a status code or an exception type only.
- `NOT CHECKED` means unknown, not "no reviews", and turns the run red.
- A review's `id` is a hash that stays the same between runs. An edited Play
  review gets a new one.
- It has its own concurrency group. In the storeflight group, a queued run could
  replace a waiting release.
