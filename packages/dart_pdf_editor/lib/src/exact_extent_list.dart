import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// A [ListView] whose scroll metrics are exact, not estimated.
///
/// Stock [ListView] with an [ListView.itemExtentBuilder] lays children out
/// at exact offsets, but the sliver's *total* scroll extent still comes
/// from [RenderSliverBoxChildManager.estimateMaxScrollOffset], which
/// extrapolates the average extent of the currently built children over
/// the rest of the list. On long documents with mixed page sizes the
/// average swings as pages enter and leave the build window, so
/// `maxScrollExtent` oscillates by tens of thousands of pixels while
/// scrolling - and anything derived from it (the scrollbar thumb, end
/// clamping) leaps around. This subclass reports the exact sum of every
/// item's extent instead, so the metrics are constant.
class ExactExtentListView extends ListView {
  ExactExtentListView.builder({
    super.key,
    super.scrollDirection,
    super.controller,
    super.physics,
    super.padding,
    required ItemExtentBuilder super.itemExtentBuilder,
    required super.itemBuilder,
    required int super.itemCount,
    super.findChildIndexCallback,
    this.totalExtent,
  }) : super.builder();

  /// Optional precomputed sum of all item extents. When provided,
  /// [RenderSliverVariedExtentList.estimateMaxScrollOffset] returns it in O(1)
  /// instead of summing [itemExtentBuilder] over every item on every layout.
  final double? totalExtent;

  @override
  Widget buildChildLayout(BuildContext context) => _ExactVariedExtentList(
        delegate: childrenDelegate,
        itemExtentBuilder: itemExtentBuilder!,
        totalExtent: totalExtent,
      );
}

class _ExactVariedExtentList extends SliverVariedExtentList {
  const _ExactVariedExtentList({
    required super.delegate,
    required super.itemExtentBuilder,
    this.totalExtent,
  });

  final double? totalExtent;

  @override
  RenderSliverVariedExtentList createRenderObject(BuildContext context) =>
      _ExactRenderSliverVariedExtentList(
        childManager: context as SliverMultiBoxAdaptorElement,
        itemExtentBuilder: itemExtentBuilder,
        totalExtent: totalExtent,
      );

  @override
  void updateRenderObject(
      BuildContext context, RenderSliverVariedExtentList renderObject) {
    super.updateRenderObject(context, renderObject);
    (renderObject as _ExactRenderSliverVariedExtentList).totalExtent =
        totalExtent;
  }
}

class _ExactRenderSliverVariedExtentList extends RenderSliverVariedExtentList {
  _ExactRenderSliverVariedExtentList({
    required super.childManager,
    required super.itemExtentBuilder,
    this.totalExtent,
  });

  double? totalExtent;

  @override
  double estimateMaxScrollOffset(
    SliverConstraints constraints, {
    int? firstIndex,
    int? lastIndex,
    double? leadingScrollOffset,
    double? trailingScrollOffset,
  }) {
    final exact = totalExtent;
    if (exact != null) return exact;
    // computeMaxScrollOffset sums itemExtentBuilder over the full child
    // count - the precise value the framework only consults when layout
    // runs past the end of the list. The -1 argument is the deprecated
    // itemExtent placeholder performLayout itself passes.
    // ignore: invalid_use_of_visible_for_testing_member
    return computeMaxScrollOffset(constraints, -1);
  }
}
