# Zoom bounds, scan storage and opening pictures

## Zoom bounds

A scroll position reports zero travel for a short list. Adding the viewport
length back overstates the paper length. Use the cached slot prefix sum and
the trailing inset for main-axis travel. The union of all shown pages supplies the
cross-axis edges, including each page's centring inset. This takes constant
time once the existing layout cache is built. Both scrollbar thumbs and the
public indicator use list-space measurements. Transform changes also cover
animated zoom and restored viewports that bypass pointer handlers.

A 200 × 600 viewport at twice fit previously reported 300 list pixels of
travel for one letter sheet. The regression also checks the first real
overflow, a restored viewport and a narrow filtered sheet in horizontal mode.
