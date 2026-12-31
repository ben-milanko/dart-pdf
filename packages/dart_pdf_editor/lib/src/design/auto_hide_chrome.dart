// Phone-reader chrome that gets out of the way: on a compact layout the
// header and the docked toolbar slide off while the reader scrolls on
// through the document, and come back on a scroll back or a tap on the page
// - the behaviour readers expect from mobile PDF apps. Under a finger the
// bars move with it, pixel for pixel, and the page never moves by anything
// but the finger. Widgets-layer only.

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/gestures.dart'
    show
        PointerDeviceKind,
        PointerDownEvent,
        PointerEvent,
        PointerMoveEvent,
        PointerScrollEvent,
        PointerSignalEvent,
        PointerUpEvent,
        VelocityTracker;
import 'package:flutter/rendering.dart' show RenderProxyBox, ScrollDirection;
import 'package:flutter/services.dart' show SystemChrome, SystemUiMode;
import 'package:flutter/widgets.dart';

/// How far (logical pixels) a user scroll has to travel in one direction
/// before the chrome slides away or back, where the bars can't follow a
/// finger: a wheel, a mouse drag, pages laid out sideways.
const double pdfChromeAutoHideTravel = 24;

/// How long after the last finger lifts (or a wheel tick) scrolling still
/// counts as the user's: a fling carries on under its own momentum.
const Duration _kAutoHideSettle = Duration(milliseconds: 900);

/// How long after the chrome is unpinned a page tap is taken as the one that
/// dismissed what pinned it (a selection), rather than a request to toggle.
const Duration _kUnpinTapGrace = Duration(milliseconds: 600);

/// The lift-off speed (logical px/s) from which the way the finger was going
/// decides whether the bars finish going or coming. Below it the nearer end
/// wins.
const double _kChromeFlingVelocity = 300;

/// How long the bars keep the system insets they had before full screen once
/// the system bars are asked back, if the platform never reports them again.
const Duration _kInsetHold = Duration(milliseconds: 600);

/// A one-finger touch pan pulled down past the top of the document by
/// [distance] logical pixels. The viewer sends it for the pans it drives
/// itself, which - unlike a list's own drag - report no overscroll, so a
/// hidden header can still be drawn back down from the very first page.
class PdfTopPullNotification extends Notification {
  const PdfTopPullNotification(this.distance);

  final double distance;
}

/// A reading view that can hold its page still while a header above it
/// slides, as the page viewer does (see [PdfChromeAutoHide.onHeaderResized]).
abstract class PdfHeaderShiftBackend {
  void holdPageThroughHeader(double dy);
}

/// The scroll offset that keeps the page where it is on screen when the
/// viewport's top edge has moved down by [dy] pixels (negative: up) at
/// [scale] screen pixels per scroll pixel. At the very top of the document
/// ([atTop]) there is nothing above the page to uncover, so there it stays
/// attached to the header instead and moves with it.
double pdfScrollThroughHeader(
  double pixels,
  double dy, {
  double scale = 1,
  required bool atTop,
  required double maxExtent,
}) {
  if (atTop) {
    // pulled past the top: the header coming in takes up the stretch
    return pixels < 0 && dy > 0 ? math.min(0.0, pixels + dy / scale) : pixels;
  }
  // already stretched past the end: leave the spring to bring it back
  final limit = math.max(math.max(0.0, maxExtent), pixels);
  final target = (pixels + dy / scale).clamp(0.0, limit);
  // land on the top itself, not a rounding error below it: app bars tint
  // themselves for any content scrolled under them
  return target < 0.01 ? 0 : target;
}

/// Whether the shell's chrome (header, docked toolbar) is showing on a
/// compact layout. The shells own one, wrap the viewer in
/// [PdfChromeAutoHideListener] to feed it the user's scrolling, and route
/// plain page taps to [toggle]; [PdfAutoHideBar] animates a bar in and out
/// from it.
///
/// While one finger scrolls the page the bars [follow] it, so a swipe can be
/// slowed, stopped or turned round part way; lifting it finishes the move by
/// speed, else to the nearer end. [onHeaderResized] lets the viewer cancel
/// out the space the header gives up or takes, so the page stays under the
/// finger. Everything else (a wheel, a mouse, sideways pages, a tap) slides
/// the bars after [pdfChromeAutoHideTravel] of travel or at once.
///
/// Only *user* scrolling moves it: a jump from the page field, a search hit
/// or a bookmark scrolls programmatically and leaves the chrome alone. The
/// viewer scrolls two ways - the list's own drag (which reports
/// [UserScrollNotification]s) and, while an editing tool such as Select is
/// armed, its own touch pan and fling - so a scroll also counts as the
/// user's while a finger is down, or for a moment after it lifts.
class PdfChromeAutoHide extends ChangeNotifier {
  PdfChromeAutoHide({this.contentScale, this.onHeaderResized});

  /// Screen pixels per scroll pixel of the content (the viewer's zoom
  /// window). Null means 1.
  final double Function()? contentScale;

  /// Told, during layout, how many pixels taller (negative: shorter) the
  /// header has just become because it is sliding.
  final ValueChanged<double>? onHeaderResized;

  /// The mounted bars, which hold where the chrome is right now.
  final List<_PdfAutoHideBarState> _bars = [];

  /// Tells the bars to re-read [follow]. Separate from the controller's own
  /// listeners, which only hear [visible] change.
  final _BarMotion _motion = _BarMotion();

  double? _follow;
  bool _followed = false;
  double _releaseSpeed = 0;
  bool _touch = false;
  VelocityTracker? _velocity;

  EdgeInsets? _heldInsets;
  Size? _heldInsetsSize;
  bool _systemBarsHidden = false;
  Timer? _insetHold;

  bool _shown = true;
  bool _pinned = false;
  bool _userScrolling = false;
  double _travel = 0;

  int _pointers = 0;
  bool _pinch = false;
  bool _settling = false;
  Timer? _settle;
  bool _swallowToggle = false;
  Timer? _swallowTimer;

  /// Whether the chrome should be on screen.
  bool get visible => _shown || _pinned;

  /// How much of the bars a finger is holding on screen, 1 (all) to 0
  /// (none). Null when no finger is moving them.
  double? get follow => _follow;

  /// The bar whose height the finger is measured against: the header, or a
  /// toolbar with no header above it.
  _PdfAutoHideBarState? get _lead {
    _PdfAutoHideBarState? lead;
    for (final bar in _bars) {
      if (!bar.widget.enabled) continue;
      if (bar.widget.edge == AxisDirection.up) return bar;
      lead ??= bar;
    }
    return lead;
  }

  /// Holds the chrome on screen - while a tool is armed, something is
  /// selected, a sheet is open: anything the chrome is needed for. Unpinning
  /// leaves it showing. Set during the owner's build (the bars read it in
  /// the same build), so it does not notify.
  bool get pinned => _pinned;
  set pinned(bool value) {
    if (value == _pinned) return;
    _pinned = value;
    if (value) {
      _shown = true;
      _travel = 0;
      _follow = null;
      _releaseSpeed = 0;
    } else {
      // the tap that just cleared a selection must not also hide the chrome
      _swallowToggle = true;
      _swallowTimer?.cancel();
      _swallowTimer = Timer(_kUnpinTapGrace, () => _swallowToggle = false);
    }
  }

  /// Brings the chrome back.
  void show() => _slide(true);

  /// Slides the chrome away, unless it is [pinned].
  void hide() => _slide(false);

  /// What a tap on the page does: hides the chrome when it shows and brings
  /// it back when it doesn't.
  void toggle() {
    if (_swallowToggle) {
      _swallowToggle = false;
      return;
    }
    _slide(!visible);
  }

  /// A move no finger threw: it goes at the bars' own pace.
  void _slide(bool shown) {
    _releaseSpeed = 0;
    _set(shown);
  }

  void _set(bool shown) {
    _travel = 0;
    if (_pinned) shown = true;
    final held = _follow != null;
    _follow = null;
    if (shown != _shown) {
      _shown = shown;
      notifyListeners();
    } else if (held) {
      _motion.changed();
    }
  }

  /// Moves the bars with a finger that has scrolled the page [delta] screen
  /// pixels on (negative: back). [room] is how far the page can still scroll
  /// on. Returns false when the bars can't follow just now.
  bool _followBy(double delta, {double room = double.infinity}) {
    final lead = _lead;
    if (lead == null ||
        lead.fullHeight <= 0 ||
        _pinned ||
        _bars.any((bar) => bar._focused)) {
      return false;
    }
    final from = _follow ?? lead.shownNow;
    var to = (from - delta / lead.fullHeight).clamp(0.0, 1.0);
    if (to < from) {
      // The bottom toolbar's space is taken from the end of the document.
      // With no scroll left to give up, hiding it would drag the page back
      // down against the finger - so the bars stay where they are.
      final toolbar = _bars
          .where((bar) =>
              bar.widget.enabled && bar.widget.edge == AxisDirection.down)
          .fold<double>(0, (sum, bar) => sum + bar.fullHeight);
      if (toolbar > 0) {
        to = math.max(to, from - math.max(0, room) / toolbar);
      }
    }
    _followed = true;
    _releaseSpeed = 0;
    if (to == _follow) return true;
    _follow = to;
    // reaching either end is the change of state; part way is neither
    final shown = to == 0
        ? false
        : to == 1
            ? true
            : _shown;
    if (shown != _shown) {
      _shown = shown;
      notifyListeners();
    } else {
      _motion.changed();
    }
    return true;
  }

  /// The finger is off (or a second one is on): finish the move.
  void _release([double velocity = 0]) {
    final follow = _follow;
    if (follow == null) return;
    final fling = velocity.abs() >= _kChromeFlingVelocity;
    _releaseSpeed = fling ? velocity.abs() : 0;
    // velocity is the finger's: up the screen (negative) reads on
    _set(follow == 0 || follow == 1
        ? follow == 1
        : fling
            ? velocity > 0
            : follow >= 0.5);
  }

  /// The system insets the bars lay out with. Hiding the system bars takes
  /// their insets away, and asking them back returns those a few frames
  /// late; a header that changed height with them would jolt the page. So
  /// from full screen until they are back the bars keep the ones they had.
  EdgeInsets _insetsFor(MediaQueryData media) {
    final held = _heldInsets;
    if (held == null) return media.padding;
    final back = !_systemBarsHidden &&
        media.padding.top >= held.top &&
        media.padding.bottom >= held.bottom;
    if (back || media.size != _heldInsetsSize) {
      _dropHeldInsets();
      return media.padding;
    }
    return media.padding.copyWith(
      top: math.max(media.padding.top, held.top),
      bottom: math.max(media.padding.bottom, held.bottom),
    );
  }

  void _dropHeldInsets() {
    _insetHold?.cancel();
    _insetHold = null;
    _heldInsets = null;
  }

  void _setSystemBarsHidden(bool hidden, MediaQueryData media) {
    _systemBarsHidden = hidden;
    _insetHold?.cancel();
    _insetHold = null;
    if (hidden) {
      _heldInsets ??= media.padding;
      _heldInsetsSize = media.size;
    } else {
      _insetHold = Timer(_kInsetHold, () {
        _dropHeldInsets();
        for (final bar in _bars) {
          bar._insetsChanged();
        }
      });
    }
  }

  /// A finger (or pen, or mouse button) went down on the viewer.
  void handlePointerDown(PointerDownEvent event) {
    if (_pointers == 0) {
      _pinch = false;
      _travel = 0;
      _followed = false;
      _touch = event.kind == PointerDeviceKind.touch ||
          event.kind == PointerDeviceKind.stylus ||
          event.kind == PointerDeviceKind.invertedStylus;
      _velocity = _touch ? VelocityTracker.withKind(event.kind) : null;
      _velocity?.addPosition(event.timeStamp, event.position);
    }
    _pointers++;
    // a second finger is a pinch: zooming moves the scroll offset too
    if (_pointers > 1) {
      _pinch = true;
      _release();
    }
    _settle?.cancel();
    _settling = false;
  }

  /// The finger moved: its speed at lift-off decides where the bars go.
  void handlePointerMove(PointerMoveEvent event) =>
      _velocity?.addPosition(event.timeStamp, event.position);

  /// A pointer on the viewer lifted or was cancelled.
  void handlePointerUp(PointerEvent event) {
    if (_pointers == 0) return;
    _pointers--;
    if (_pointers > 0) return;
    _release(event is PointerUpEvent
        ? _velocity?.getVelocity().pixelsPerSecond.dy ?? 0
        : 0);
    _velocity = null;
    _settleFor(_kAutoHideSettle);
  }

  /// A wheel or trackpad scroll over the viewer.
  void handlePointerSignal(PointerSignalEvent event) {
    if (event is PointerScrollEvent && _pointers == 0) {
      _pinch = false;
      _followed = false;
      _settleFor(_kAutoHideSettle);
    }
  }

  void _settleFor(Duration duration) {
    _settling = true;
    _settle?.cancel();
    _settle = Timer(duration, () => _settling = false);
  }

  bool get _userDriven =>
      _userScrolling || ((_pointers > 0 || _settling) && !_pinch);

  /// Whether one finger is on the page.
  bool get _oneFinger => _touch && _pointers == 1 && !_pinch;

  /// The page is at the very top and the finger pulls on down: there is
  /// nothing left to scroll, only the bars to draw back in.
  bool handleTopPull(double distance) {
    if (_oneFinger && distance > 0) _followBy(-distance);
    return false;
  }

  /// Feed the viewer's scroll notifications through here: a user scroll
  /// forward through the document hides the chrome, one back brings it
  /// back. Always returns false so the notification keeps bubbling.
  bool handleScrollNotification(ScrollNotification notification) {
    if (notification is UserScrollNotification) {
      _userScrolling = notification.direction != ScrollDirection.idle;
      if (!_userScrolling) _travel = 0;
    } else if (notification is OverscrollNotification) {
      if (notification.metrics.axis == Axis.vertical) {
        handleTopPull(-notification.overscroll);
      }
    } else if (notification is ScrollUpdateNotification && _userDriven) {
      final metrics = notification.metrics;
      if (_oneFinger &&
          metrics.axis == Axis.vertical &&
          _handleFingerScroll(notification)) {
        return false;
      }
      // the finger that moved the bars settled them when it lifted: what
      // its momentum does next is not a second opinion
      if (_followed) return false;
      // iOS reports the elastic stretch and its spring-back as scroll
      // updates too. That return is not a reverse reading gesture: showing
      // the bars would shrink the viewport again while the spring settles,
      // making the page and chrome bounce together at the document's ends.
      if (notification.metrics.outOfRange) {
        _travel = 0;
        return false;
      }
      final delta = notification.scrollDelta ?? 0;
      // no finger moves half a screen in one frame: that is a jump (a link
      // followed mid-gesture), not reading
      if (delta == 0 ||
          delta.abs() > notification.metrics.viewportDimension / 2) {
        return false;
      }
      // a change of direction starts the count again
      if (delta.sign != _travel.sign) _travel = 0;
      _travel += delta;
      if (_travel > pdfChromeAutoHideTravel) {
        hide();
      } else if (_travel < -pdfChromeAutoHideTravel) {
        show();
      }
    }
    return false;
  }

  /// One step of a finger's scroll. Returns false when the bars can't follow
  /// it, which leaves it to the travel count.
  bool _handleFingerScroll(ScrollUpdateNotification notification) {
    final metrics = notification.metrics;
    final delta = notification.scrollDelta ?? 0;
    if (delta.abs() > metrics.viewportDimension / 2) return false;
    if (metrics.outOfRange) {
      // The elastic stretch is not reading. The one exception: bars that are
      // away come back as the finger pulls the first page down.
      if (metrics.pixels >= metrics.minScrollExtent ||
          delta >= 0 ||
          (_follow ?? _lead?.shownNow ?? 1) == 1) {
        return _lead != null;
      }
    }
    final scale = contentScale?.call() ?? 1;
    return _followBy(delta * scale, room: metrics.extentAfter * scale);
  }

  @override
  void dispose() {
    _settle?.cancel();
    _swallowTimer?.cancel();
    _insetHold?.cancel();
    _motion.dispose();
    super.dispose();
  }
}

class _BarMotion extends ChangeNotifier {
  void changed() => notifyListeners();
}

/// Wraps the viewer slot so [controller] sees the user's scrolling: the
/// viewer's scroll notifications plus the pointers that drive them. Always
/// in the tree (a wrapper that came and went would remount the viewer).
class PdfChromeAutoHideListener extends StatelessWidget {
  const PdfChromeAutoHideListener({
    super.key,
    required this.controller,
    required this.child,
  });

  final PdfChromeAutoHide controller;
  final Widget child;

  @override
  Widget build(BuildContext context) => Listener(
        onPointerDown: controller.handlePointerDown,
        onPointerMove: controller.handlePointerMove,
        onPointerUp: controller.handlePointerUp,
        onPointerCancel: controller.handlePointerUp,
        onPointerSignal: controller.handlePointerSignal,
        child: NotificationListener<PdfTopPullNotification>(
          onNotification: (pull) => controller.handleTopPull(pull.distance),
          child: NotificationListener<ScrollNotification>(
            onNotification: controller.handleScrollNotification,
            child: child,
          ),
        ),
      );
}

/// A bar that slides off its [edge] when [controller] hides the chrome.
/// With [enabled] false (a wide layout, or the feature off) it is just
/// [child].
///
/// The bar collapses rather than floating over the content, so the viewer
/// grows into the space it gives up and nothing is ever hidden behind it.
/// The viewer scrolls by the same amount as a header changes height (see
/// [PdfChromeAutoHide.onHeaderResized]), so the page itself holds still. A
/// top bar that reaches the top of the screen (a status-bar inset in
/// [MediaQuery.paddingOf]) takes the system status bar with it, so the
/// hidden chrome is a true full screen - the page runs to the top edge
/// rather than stopping under an empty band - and brings it back when the
/// chrome returns.
class PdfAutoHideBar extends StatefulWidget {
  const PdfAutoHideBar({
    super.key,
    required this.controller,
    required this.edge,
    required this.child,
    this.enabled = true,
  });

  final PdfChromeAutoHide controller;

  /// [AxisDirection.up] for a header, [AxisDirection.down] for a bottom
  /// toolbar.
  final AxisDirection edge;

  final bool enabled;

  final Widget child;

  /// A whole slide at rest speed. A shorter way to go, or a flick, takes less.
  static const duration = Duration(milliseconds: 220);

  @override
  State<PdfAutoHideBar> createState() => _PdfAutoHideBarState();
}

class _PdfAutoHideBarState extends State<PdfAutoHideBar>
    with SingleTickerProviderStateMixin {
  late final AnimationController _shown = AnimationController(
    vsync: this,
    value: _target ? 1 : 0,
  )..addListener(_syncStatusBar);

  /// Where the running slide is heading; null when none is running.
  double? _heading;

  /// The bar's height when it is all there, as last laid out.
  double fullHeight = 0;

  /// How much of the bar is on screen this instant, 0 to 1.
  double get shownNow => _shown.value;

  /// Whether focus is inside the bar - the search field or the page number
  /// being typed into. A bar never slides away from under the keyboard.
  bool _focused = false;

  bool get _target => !widget.enabled || widget.controller.visible || _focused;

  /// Whether this bar sits under the status bar, as of the last build that
  /// saw it showing (hiding the status bar can zero the inset).
  bool _underStatusBar = false;

  /// Whether this bar hid the system status bar, so it is the one to restore
  /// it.
  bool _hidStatusBar = false;

  /// The clock and battery stand still while the header slides up behind
  /// them, so they go before its title gets there and return once it is
  /// clear again. The gap between the two keeps a wobble from blinking them.
  bool get _wantsFullScreen =>
      widget.enabled &&
      widget.edge == AxisDirection.up &&
      _underStatusBar &&
      _shown.value < (_hidStatusBar ? 0.9 : 0.8);

  void _syncStatusBar() {
    final hide = _wantsFullScreen;
    if (hide == _hidStatusBar) return;
    _hidStatusBar = hide;
    widget.controller._setSystemBarsHidden(hide, MediaQuery.of(context));
    SystemChrome.setEnabledSystemUIMode(
        hide ? SystemUiMode.immersiveSticky : SystemUiMode.edgeToEdge);
  }

  void _insetsChanged() {
    if (mounted) setState(() {});
  }

  void _join(PdfChromeAutoHide controller) {
    controller.addListener(_sync);
    controller._motion.addListener(_sync);
    controller._bars.add(this);
  }

  void _leave(PdfChromeAutoHide controller) {
    controller.removeListener(_sync);
    controller._motion.removeListener(_sync);
    controller._bars.remove(this);
  }

  @override
  void initState() {
    super.initState();
    _join(widget.controller);
  }

  @override
  void didUpdateWidget(PdfAutoHideBar oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!identical(oldWidget.controller, widget.controller)) {
      _leave(oldWidget.controller);
      _join(widget.controller);
    }
    // the owner may have pinned the chrome (or left compact) in this build
    _sync();
  }

  void _sync() {
    final follow = widget.controller.follow;
    if (!widget.enabled) {
      // a wide layout has no animation to wait for
      _heading = null;
      _shown.value = 1;
    } else if (follow != null && !_focused) {
      _heading = null;
      _shown.value = follow;
    } else {
      _slideTo(_target ? 1 : 0);
    }
  }

  void _slideTo(double end) {
    if (_heading == end) return;
    final distance = (end - _shown.value).abs();
    if (distance == 0) {
      _heading = null;
      _shown.value = end;
      return;
    }
    if (MediaQuery.disableAnimationsOf(context) ||
        // iOS's Reduce Motion; not in MediaQuery on Flutter 3.47, the floor
        View.of(context)
            .platformDispatcher
            .accessibilityFeatures
            .reduceMotion) {
      _heading = null;
      _shown.value = end;
      return;
    }
    // easeOutCubic sets off at three times its average speed, so a flick
    // that takes this long carries straight on at the finger's own pace
    final speed = widget.controller._releaseSpeed;
    final full = PdfAutoHideBar.duration.inMicroseconds;
    final micros = speed > 0
        ? (3e6 * distance * fullHeight / speed).clamp(full * 0.4, full)
        : full * math.max(distance, 0.6);
    _heading = end;
    _shown
        .animateTo(end,
            duration: Duration(microseconds: micros.round()),
            curve: Curves.easeOutCubic)
        .whenCompleteOrCancel(() {
      if (_heading == end && !_shown.isAnimating) _heading = null;
    });
  }

  void _onFocusChange(bool focused) {
    if (focused == _focused) return;
    _focused = focused;
    _sync();
  }

  void _onHeight(double full, double shift) {
    fullHeight = full;
    if (widget.edge == AxisDirection.up && shift != 0) {
      widget.controller.onHeaderResized?.call(shift);
    }
  }

  @override
  void dispose() {
    _leave(widget.controller);
    if (_hidStatusBar) {
      widget.controller
        .._systemBarsHidden = false
        .._dropHeldInsets();
      SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    }
    _shown.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    // A wide layout's bar is just its child: the shells rebuild their header
    // on every preference tick, and nothing here would ever move. (Crossing
    // the compact breakpoint remounts the bar's subtree; the search text and
    // page field live in shell-owned controllers, so nothing is lost.)
    if (!widget.enabled) return widget.child;
    final top = widget.edge == AxisDirection.up;
    final media = MediaQuery.of(context);
    final insets = widget.controller._insetsFor(media);
    if (top && !_hidStatusBar) _underStatusBar = insets.top > 0;
    final child = MediaQuery(
      data: media.copyWith(padding: insets),
      child: Focus(
        canRequestFocus: false,
        skipTraversal: true,
        onFocusChange: _onFocusChange,
        child: widget.child,
      ),
    );
    // One tree shape at every value: a wrapper that came and went would
    // remount the bar, dropping the search field's text and focus.
    return AnimatedBuilder(
      animation: _shown,
      builder: (context, child) {
        final t = _shown.value;
        return Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            _BarHeight(
              shown: t,
              onHeight: _onHeight,
              child: ClipRect(
                child: Align(
                  // the bar keeps whatever is left of its far edge: a header
                  // slides up and out, a bottom toolbar down and out
                  alignment: top ? Alignment.bottomCenter : Alignment.topCenter,
                  heightFactor: t,
                  // a bar on its way out takes no taps, and a hidden one no
                  // focus traversal
                  child: IgnorePointer(
                    ignoring: t < 1 && !_target,
                    child: ExcludeFocus(excluding: t == 0, child: child!),
                  ),
                ),
              ),
            ),
          ],
        );
      },
      child: child,
    );
  }
}

/// Reports, as a bar lays out, its full height and how many pixels the
/// change in [shown] alone has just added to it. The bars lay out before the
/// viewer beside them, so the viewer can answer in the same frame.
class _BarHeight extends SingleChildRenderObjectWidget {
  const _BarHeight({
    required this.shown,
    required this.onHeight,
    required super.child,
  });

  final double shown;
  final void Function(double full, double shift) onHeight;

  @override
  _RenderBarHeight createRenderObject(BuildContext context) =>
      _RenderBarHeight(shown, onHeight);

  @override
  void updateRenderObject(BuildContext context, _RenderBarHeight renderObject) {
    renderObject.onHeight = onHeight;
    if (renderObject.shown != shown) {
      renderObject.shown = shown;
      renderObject.markNeedsLayout();
    }
  }
}

class _RenderBarHeight extends RenderProxyBox {
  _RenderBarHeight(this.shown, this.onHeight);

  double shown;
  void Function(double full, double shift) onHeight;

  double _full = 0;
  double? _laidOutShown;

  @override
  void performLayout() {
    super.performLayout();
    if (shown > 0) _full = size.height / shown;
    // a bar that grew a row of its own is not sliding: only the slide counts
    final shift = _full * (shown - (_laidOutShown ?? shown));
    _laidOutShown = shown;
    onHeight(_full, shift);
  }
}
