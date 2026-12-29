import 'package:flutter_test/flutter_test.dart';
import 'package:si_exporter_os/core/access/app_access.dart';
import 'package:si_exporter_os/widgets/shared/app_shell.dart';

void main() {
  test('the general manager may do and open everything', () {
    expect(AppAction.values.every((a) => canDo('super_admin', a)), isTrue);
    expect(canOpen('super_admin', '/users'), isTrue);
  });

  test('an account without a role only reaches its own pages', () {
    expect(AppAction.values.any((a) => canDo(null, a)), isFalse);
    expect(canOpen(null, '/dashboard'), isFalse);
    expect(canOpen(null, '/sales'), isFalse);
    expect(canOpen(null, '/profile'), isTrue);
    expect(canOpen(null, '/settings'), isTrue);
  });

  test('longer paths are checked before the path they start with', () {
    expect(canOpen('manager', '/employees'), isTrue);
    expect(canOpen('manager', '/employees/new'), isFalse);
    expect(canOpen('manager', '/accounting/journal'), isTrue);
    expect(canOpen('manager', '/accounting/journal/new'), isFalse);
  });

  test('admin pages and money stay closed to an employee', () {
    for (final path in [
      '/users',
      '/users/1/edit',
      '/audit-logs',
      '/expenses'
    ]) {
      expect(canOpen('employee', path), isFalse, reason: path);
    }
    expect(canDo('employee', AppAction.viewSalaries), isFalse);
    expect(canDo('viewer', AppAction.editProducts), isFalse);
  });

  test('the menu marks the longest matching entry', () {
    expect(activeMenuRoute('/sales/customers/12'), '/sales/customers');
    expect(activeMenuRoute('/sales/12'), '/sales');
    expect(activeMenuRoute('/products/categories'), '/products/categories');
    expect(activeMenuRoute('/salesman'), isNull);
  });
}
