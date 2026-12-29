/// Builds an "any of these columns contains [query]" filter for `.or()`.
///
/// The text is escaped and quoted, so commas, brackets and wildcards typed in a
/// search box are searched for as they are and cannot change the filter itself.
String containsAnyFilter(List<String> columns, String query) {
  final like = query
      .trim()
      .replaceAll(r'\', r'\\')
      .replaceAll('%', r'\%')
      .replaceAll('_', r'\_');
  final quoted = like.replaceAll(r'\', r'\\').replaceAll('"', r'\"');
  return columns.map((c) => '$c.ilike."%$quoted%"').join(',');
}

/// Reads every row of a query, page by page.
///
/// The API returns 1000 rows at most per request, so a report that asks only
/// once silently leaves the rest out. The query must have a stable order.
Future<List<Map<String, dynamic>>> fetchAllRows(
  Future<List<dynamic>> Function(int from, int to) page, {
  int pageSize = 1000,
}) async {
  final rows = <Map<String, dynamic>>[];
  while (true) {
    final part = await page(rows.length, rows.length + pageSize - 1);
    rows.addAll(part.cast<Map<String, dynamic>>());
    if (part.length < pageSize) return rows;
  }
}
