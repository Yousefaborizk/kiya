import 'package:flutter_test/flutter_test.dart';
import 'package:si_exporter_os/features/ai_business_hunter/models/hunter_models.dart';
import 'package:si_exporter_os/features/ai_business_hunter/widgets/hunter_lead_card.dart';

HunterLead _lead(Map<String, dynamic> fields) => HunterLead.fromJson({
      'id': '1',
      'company_name': 'A',
      'source_url': 'https://a.com',
      'score': 70,
      ...fields,
    });

void main() {
  test('lists are split at English, Arabic and Chinese commas', () {
    expect(splitList('شاشات LED، ترس , beam،،'), ['شاشات LED', 'ترس', 'beam']);
    expect(splitList('汽车配件、电池，灯'), ['汽车配件', '电池', '灯']);
    expect(splitList(' ، '), isEmpty);
  });

  test('WhatsApp is offered for mobiles only, unless the site names it', () {
    expect(_lead({'phone': '+201012345678'}).whatsappNumber, '+201012345678');
    expect(_lead({'phone': '+966112345678'}).whatsappNumber, isNull);
    expect(
        _lead({'phone': '+966112345678', 'whatsapp': '+966501234567'})
            .whatsappNumber,
        '+966501234567');
  });

  test('filters', () {
    final hidden = _lead({'status': 'ignored', 'email': 'a@a.com'});
    expect(
        LeadFilter.values.where((f) => f.accepts(hidden)), [LeadFilter.hidden]);
    final contacted = _lead({'status': 'contacted', 'email': 'a@a.com'});
    expect(LeadFilter.values.where((f) => f.accepts(contacted)), [
      LeadFilter.all,
      LeadFilter.strong,
      LeadFilter.contact,
      LeadFilter.saved,
    ]);
  });

  test('messages survive the trip into WhatsApp and email links', () {
    const message = 'أهلاً & سلام + 50%\nسطر تاني؟';
    final wa = whatsAppLink('+20 101-234', message);
    expect(wa.host + wa.path, 'wa.me/20101234');
    expect(wa.queryParameters['text'], message);
    final mail = emailLink('a@b.com', message);
    expect(mail.toString(), isNot(contains('+')));
    expect(Uri.decodeComponent(mail.query.substring(5)), message);
  });

  test('rows written before the upgrade still load', () {
    final job = HunterJob.fromJson({
      'id': '1',
      'status': 'failed',
      'created_at': '2026-12-08T10:00:00Z',
    });
    expect([job.stateCode, job.isWaiting, job.knownSkipped], [null, false, 0]);
    expect(_lead({}).isScored, isFalse);
  });
}
