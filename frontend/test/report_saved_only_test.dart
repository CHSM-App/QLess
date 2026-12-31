import 'package:flutter_test/flutter_test.dart';
import 'package:qless/data/api/reports_api.dart';

void main() {
  test('a report that was only saved has no summary yet; one with an AI summary has', () {
    final saved = MedicalReport.fromJson({'report_id': 1, 'files': ['pdf'], 'summary': {}});
    expect(saved.hasSummary, isFalse);
    final done = MedicalReport.fromJson({'report_id': 2, 'files': ['pdf'], 'summary': {'overview': 'ok', 'key_findings': [], 'notes': []}});
    expect(done.hasSummary, isTrue);
  });
}
