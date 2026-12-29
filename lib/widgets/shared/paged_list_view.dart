import 'package:flutter/material.dart';

/// A list that asks for the next page before its end is reached.
class PagedListView extends StatelessWidget {
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;
  final bool hasMore;
  final Future<void> Function() onLoadMore;
  final EdgeInsetsGeometry padding;

  const PagedListView({
    super.key,
    required this.itemCount,
    required this.itemBuilder,
    required this.hasMore,
    required this.onLoadMore,
    this.padding = const EdgeInsets.only(bottom: 88),
  });

  @override
  Widget build(BuildContext context) {
    return NotificationListener<ScrollNotification>(
      onNotification: (n) {
        if (hasMore && n.metrics.extentAfter < 600) onLoadMore();
        return false;
      },
      child: ListView.builder(
        physics: const AlwaysScrollableScrollPhysics(),
        padding: padding,
        itemCount: itemCount + (hasMore ? 1 : 0),
        itemBuilder: (context, index) => index < itemCount
            ? itemBuilder(context, index)
            : const Padding(
                padding: EdgeInsets.all(16),
                child: Center(child: CircularProgressIndicator()),
              ),
      ),
    );
  }
}
