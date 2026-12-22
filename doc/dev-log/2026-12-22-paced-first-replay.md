# Dense sheets no longer freeze while their picture is recorded

The worker hands back a dense sheet as thousands of commands, and the UI
thread replayed all of them into the page picture in one synchronous call:
13,000 commands and 1,300 labels held a frame for 0.7 s, during which nothing
scrolls, no button reacts and no progress shows.

`PdfRetainedScene.replayPaced` cuts that replay into 40 ms slices and lets the
event loop run between them. The recorder, canvas and device stay the same
throughout, so the picture is the one `replay` records (byte-for-byte in
`test/paced_replay_test.dart`, with slices ending inside a clipped, saved
group). A page that has gone, or a render that has been superseded, stops at
the next pause instead of finishing work nobody will see. Scenes under 2,000
commands replay in one go as before. `PdfRetainedScene.pacedReplay = false` is
the A/B baseline.

Chrome profile build, software GL, scenario `zoom-hatch`, two runs each with
the order swapped (longest frame = build + raster, whole run):

| | longest frame | longest frame after the page is up | page 1 ready |
| --- | --- | --- | --- |
| diagram-dense-3p | 1138, 1020 -> 216, 228 ms | 926, 905 -> 206, 207 ms | 2346, 2147 -> 2126, 2204 ms |
| plan-set-16p | 778, 700 -> 327, 267 ms | 256, 323 -> 327, 267 ms | 1724, 1565 -> 2065, 1704 ms |

The slice length is the trade-off. At 12 ms the freeze was gone too, but every
pause let a whole frame redraw in between, and the dense page came up as much
as 0.7 s later in one pair of runs. At 40 ms it does not come up measurably
later; `plan-set-16p` did in this pair (140-340 ms), which is about its spread
between runs. Frames of 100-300 ms remain: those are tiles and base rasters
being painted and read back, not replay.

The pause runs in the root zone. As an ordinary timer it was left pending when
a widget test closed the page mid-replay, which failed seven existing tests and
would have done the same to a host app's.
