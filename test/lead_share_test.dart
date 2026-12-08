import 'package:auto_lead_pro/features/lead_detail/lead_share.dart';
import 'package:auto_lead_pro/models/lead.dart';
import 'package:flutter_test/flutter_test.dart';

Lead lead({bool phoneVisible = true, Map<String, dynamic> extra = const {}}) => Lead.fromJson({
      'id': 'L',
      'client_id': 'c',
      'branch_id': 'b',
      'name': 'Test Customer',
      'phone': '9000000102',
      'phone_visible': phoneVisible,
      'email': 'customer@example.test',
      'status': 'Contacted',
      'temperature': 'Hot',
      'source': 'Walk-In',
      'model': 'Test Model',
      'created_at': '2026-11-01T00:00:00Z',
      'call_attempts': 2,
      ...extra,
    });

void main() {
  test('shares the summary someone needs to follow up', () {
    final text = leadShareText(lead());
    expect(text, contains('Test Customer'));
    expect(text, contains('9000000102'));
    expect(text, contains('Test Model'));
    expect(text, contains('Contacted'));
    expect(text, contains('Hot'));
    expect(text, contains('Walk-In'));
  });

  test('never shares a phone number the user cannot see', () {
    final text = leadShareText(lead(phoneVisible: false));
    expect(text, isNot(contains('9000000102')));
    expect(text, isNot(contains('0102')), reason: 'not even the masked last digits');
    expect(text, isNot(contains('Phone')));
  });

  test('leaves out email, remarks and call history', () {
    final text = leadShareText(lead(extra: {'final_remark': 'private note', 'lost_reason': 'price'}));
    expect(text, isNot(contains('customer@example.test')));
    expect(text, isNot(contains('private note')));
    expect(text, isNot(contains('price')));
    expect(text, isNot(contains('attempt')));
  });

  test('skips empty fields instead of printing blanks', () {
    final text = leadShareText(lead(extra: {'model': null, 'temperature': null}));
    expect(text, isNot(contains('Model')));
    expect(text, isNot(contains('null')));
    expect(text, contains('Status: Contacted\n'));
  });

  test('includes the next follow-up when there is one', () {
    final text = leadShareText(lead(extra: {'next_followup': '2026-12-09T04:30:00Z'}));
    expect(text, contains('Next follow-up:'));
    expect(text, contains('9 Dec'));
  });
}
