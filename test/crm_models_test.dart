import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:si_exporter_os/features/crm/models/crm_models.dart';

CrmDeal deal(double value, String currency,
        {String? close, String? closedAt}) =>
    CrmDeal.fromJson({
      'id': 'd$value$currency',
      'title': 'deal',
      'stage_id': 's',
      'value': value,
      'currency': currency,
      'expected_close_date': close,
      'closed_at': closedAt,
      'stage_changed_at': '2026-01-01T00:00:00Z',
    });

CrmTask task(DateTime due) => CrmTask.fromJson({
      'id': 't',
      'title': 'task',
      'due_at': due.toUtc().toIso8601String(),
    });

void main() {
  test('amounts in different currencies are never added together', () {
    final deals = [
      deal(100, 'EGP'),
      deal(50, 'EGP'),
      deal(20, 'USD'),
      deal(0, 'EUR')
    ];
    expect(totalsByCurrency(deals), {'EGP': 150, 'USD': 20});
    expect(totalsByCurrency(deals, weight: (_) => 0.5), {'EGP': 75, 'USD': 10});
  });

  test('a deal is late only after its closing day, and only while open', () {
    final now = DateTime(2026, 3, 10, 15);
    expect(deal(1, 'EGP', close: '2026-03-10').isLate(now), isFalse);
    expect(deal(1, 'EGP', close: '2026-03-09').isLate(now), isTrue);
    expect(deal(1, 'EGP').isLate(now), isFalse);
    expect(
        deal(1, 'EGP', close: '2026-03-01', closedAt: '2026-03-05T00:00:00Z')
            .isLate(now),
        isFalse);
  });

  test('tasks fall into the right group', () {
    final now = DateTime(2026, 12, 31, 15);
    expect(task(DateTime(2026, 12, 31, 14)).bucket(now), TaskBucket.overdue);
    expect(task(DateTime(2026, 12, 31, 23, 59)).bucket(now), TaskBucket.today);
    expect(task(DateTime(2027, 1, 1)).bucket(now), TaskBucket.week);
    expect(task(DateTime(2027, 1, 7, 23)).bucket(now), TaskBucket.week);
    expect(task(DateTime(2027, 1, 8)).bucket(now), TaskBucket.later);
  });

  test('WhatsApp ids become phone numbers, and nameless chats show them', () {
    expect(whatsAppNumber('201012345678@s.whatsapp.net'), '+201012345678');
    expect(whatsAppNumber('+20 101 234 5678'), '+201012345678');
    final lead = CrmLead.fromWhatsApp(
        {'id': 'c', 'customer_phone': '201012345678', 'customer_name': ' '});
    expect(lead.name, '+201012345678');
  });

  test('the three languages have the same keys', () {
    final keys = [
      for (final l in ['ar', 'en', 'zh'])
        (jsonDecode(File('assets/translations/$l.json').readAsStringSync())
                as Map)
            .keys
            .toSet(),
    ];
    expect(keys[1].difference(keys[0]), isEmpty);
    expect(keys[0].difference(keys[1]), isEmpty);
    expect(keys[2].difference(keys[0]), isEmpty);
    expect(keys[0].difference(keys[2]), isEmpty);
  });
}
