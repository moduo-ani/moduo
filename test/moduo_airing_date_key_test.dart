import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/library/mo_library_airing.dart';

void main() {
  test('放送日期的键：「2026-11-21」直接拆成 20261121，不建本地时间；认不出的是 null，带时间的取日期部分', () {
    expect(moAirDateKey('2026-11-21'), 20261121);
    expect(moAirDateKey(' 2026-01-05 '), 20260105);
    expect(moAirDateKey(''), isNull);
    expect(moAirDateKey('2026-13-01'), isNull);
    expect(moAirDateKey('abcd-ef-gh'), isNull);
    expect(moAirDateKey('2026-11-21T23:30:00'), 20261121);
    expect(moAirDateKey('not a date'), isNull);
  });
}
