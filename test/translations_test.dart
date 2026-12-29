import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:si_exporter_os/core/access/app_access.dart';

Map<String, dynamic> _load(String lang) =>
    jsonDecode(File('assets/translations/$lang.json').readAsStringSync())
        as Map<String, dynamic>;

void main() {
  final ar = _load('ar');

  test('the three languages have the same keys and placeholders', () {
    for (final lang in ['en', 'zh']) {
      final other = _load(lang);
      expect(other.keys.toSet(), ar.keys.toSet(), reason: lang);
      for (final key in ar.keys) {
        expect('{}'.allMatches('${other[key]}').length,
            '{}'.allMatches('${ar[key]}').length,
            reason: '$lang $key');
      }
    }
  });

  test('every key used in the code exists', () {
    final use = RegExp(r"""'([a-z][A-Za-z0-9_]*)'\s*\.tr\(""");
    final menu = RegExp(r"""_Menu(?:Item|Group)\(\s*'([a-z_]+)'""");
    final missing = <String>{};
    for (final file in Directory('lib')
        .listSync(recursive: true)
        .whereType<File>()
        .where((f) =>
            f.path.endsWith('.dart') && !f.path.endsWith('side_menu.dart'))) {
      final text = file.readAsStringSync();
      for (final m in [...use.allMatches(text), ...menu.allMatches(text)]) {
        if (!ar.containsKey(m[1])) missing.add('${file.path}: ${m[1]}');
      }
    }
    for (final action in AppAction.values) {
      if (!ar.containsKey('action_${action.name}')) missing.add(action.name);
    }
    expect(missing, isEmpty);
  });
}
