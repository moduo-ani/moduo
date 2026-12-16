import 'package:flutter_test/flutter_test.dart';
import 'package:nipaplay/moduo/player/mo_resume_position.dart';

void main() {
  group('moResumePosition', () {
    test('a saved position inside the file is kept', () {
      expect(moResumePosition(120000, 1440000), 120000);
      expect(moResumePosition(296365, 300021), 296365);   // 3.6 s before the end: still worth playing
    });
    test('past the end (the file was replaced by a shorter one): from the start', () {
      expect(moResumePosition(200000, 20021), 0);         // used to be kept, so the episode showed as watched (progress 9.99)
    });
    test('within the last 3 s: from the start', () {
      expect(moResumePosition(18000, 20021), 0);
      expect(moResumePosition(17000, 20021), 17000);
    });
    test('nothing saved, or the duration not known yet', () {
      expect(moResumePosition(0, 20021), 0);
      expect(moResumePosition(-5, 20021), 0);
      expect(moResumePosition(200000, 0), 200000);
    });
  });
}
