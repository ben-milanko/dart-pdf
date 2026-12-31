# Choosing fixed or floating toolbars on upgrade

The floating toolbar keeps the edge written by 16.7.1 under
`dart_pdf_editor.editing.toolbarDock`. Fixed bands use `fixedToolbarDock`.
A lone legacy edge cannot identify which version wrote it. Treat it as
floating and reserve `toolbarFloating` for an explicit mode choice.
`toolbarDockFor` reads either edge for the illustration without notifying
listeners or changing the active layout.

The deferred entry point awaits `LayoutChoice.read` before building the
process-wide app. Session persistence and even crash recording can create
keys on a first launch. Mark an empty installation immediately, before
those writes can make it look like an upgrade. A stored mode, including
false, also settles the decision. A button saves even the default mode,
then writes the completion marker. On failure, remove the partial choice
so the mode alone cannot suppress a retry.

Every editor window registers with the same coordinator. After recovery,
the first eligible window reserves the prompt across the asynchronous
store reload. Recheck width, routes, focus, pointers and live edit state
after that await. A post-frame callback waits for natural frames while
compact or busy. It does not run a timer, switch tools or flush drafts.
The crash prompt waits through the dialog's exit transition when a wide
window is available. On compact screens it can proceed independently.

The preview mirrors horizontal tool order for RTL. Side docks use physical
coordinates, just like the editor. The widget tests set the view's physical
size and pixel ratio so MediaQuery and the actual layout resize together.

Short windows put the illustration beside the caption and the button
under both. At normal text size English and German fit at 844 × 390 and
667 × 375. The scroll view stays in place for larger type. Keyboard focus
draws an external ring so the two actions keep the same fill. Both drawings
show Shapes, with the rectangle highlighted and the floating strip showing
only shape tools.

The floating main bar keeps its leading move grip outside customization,
as in 16.7.1. The same drag targets and placement menu handle it. Fixed
bands, floating group and style bars still expose their grips only during
customization. The compact bar has no grip.
