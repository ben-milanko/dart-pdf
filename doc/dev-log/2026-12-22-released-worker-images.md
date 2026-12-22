# Released worker images were decoded again on the UI thread

`raster-underlay-1p` (two 27.6 MP scans under linework) froze for about 1.9 s,
often followed by another 0.9 s, when a zoom landed while the page was still
loading. The trace showed the final render served from the record cache in 3 ms
and then `image pure ... decode=1870ms` on the UI thread, with the worker idle.

Command buffers share their image requests with the record cache. After a scene
uploads worker pixels it releases them from the request, which is right: the
engine image is the live copy. A later replay of that cached buffer is supposed
to find that image in `PdfImageCache`. It looked under the size this isolate
would have decoded at (2800x1978). The worker caps by its own budget and had
sent 1980x1399, so the lookup missed and the source was inflated again.

`_releasedWorkerSize` now asks for the size the request says the worker used
(`decodedWidth`/`decodedHeight` outlive the release). If the image has been
evicted since, the local decode aims for that same size, so the record keeps
drawing the same pixels.

Chrome profile build, `zoom-hatch` params, three runs each, order swapped:

| | first full build | page ready | UI thread busy |
|---|---|---|---|
| before | 971-1,986 ms | 7.7-9.2 s | 4.3-4.8 s |
| after | 62-84 ms | 4.5-5.6 s | 2.2-2.3 s |

Only pages whose worker images are capped below the local target, and that are
rendered again from a cached record, were affected.
