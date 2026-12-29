import 'package:flutter_riverpod/flutter_riverpod.dart';

const int listPageSize = 50;

/// A list that loads page by page.
///
/// A subclass watches its filters in [setup] and returns the function that reads
/// one page. A changed filter starts the list again from the first page.
abstract class PagedNotifier<T> extends AutoDisposeAsyncNotifier<List<T>> {
  Future<List<T>> Function(int from, int to)? _fetch;
  int _generation = 0;
  bool _hasMore = false;
  bool _loadingMore = false;

  bool get hasMore => _hasMore;

  Future<List<T>> Function(int from, int to) setup();

  /// True while someone is typing a search, so not every letter is a request.
  bool get debounce => false;

  @override
  Future<List<T>> build() async {
    final generation = ++_generation;
    _hasMore = false;
    _loadingMore = false;
    final fetch = _fetch = setup();
    if (debounce) {
      await Future<void>.delayed(const Duration(milliseconds: 300));
      if (generation != _generation) return const [];
    }
    final page = await fetch(0, listPageSize - 1);
    if (generation == _generation) _hasMore = page.length == listPageSize;
    return page;
  }

  Future<void> loadMore() async {
    final current = state.valueOrNull;
    if (!_hasMore || _loadingMore || state.isLoading || current == null) return;
    _loadingMore = true;
    final generation = _generation;
    try {
      final page =
          await _fetch!(current.length, current.length + listPageSize - 1);
      if (generation != _generation) return;
      _hasMore = page.length == listPageSize;
      state = AsyncData([...current, ...page]);
    } catch (_) {
      // The rows already shown stay; scrolling again retries.
    } finally {
      if (generation == _generation) _loadingMore = false;
    }
  }
}
