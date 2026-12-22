import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/domain/prescription_parser.dart';
import 'package:pillnote/domain/prescription_redactor.dart';

// Vision OCR output of two scanned pharmacy bags (receipt beside the drug
// guide). Personal details were replaced with made-up values.
List<OcrTextLine> _load(String name) {
  final lines = jsonDecode(File('test/fixtures/$name').readAsStringSync());
  return [
    for (final line in lines as List)
      OcrTextLine(
        text: line['text'] as String,
        left: (line['left'] as num).toDouble(),
        top: (line['top'] as num).toDouble(),
        right: (line['right'] as num).toDouble(),
        bottom: (line['bottom'] as num).toDouble(),
      ),
  ];
}

void main() {
  const parser = PrescriptionParser();

  test('reads a five-drug bag from the guide and the receipt table', () {
    final parsed = parser.parse(_load('pharmacy_bag_1.json'));

    expect(parsed.prescribedDate, DateTime(2026, 12, 21));
    expect(parsed.items.map((item) => item.normalizedName), [
      '알리코프정',
      '렘피드캡슐',
      '슈다페드정',
      '팜젠암브록솔염산염',
      '유니레바정',
    ]);
    expect(parsed.items.map((item) => item.dosage), [1, 1, .5, 1, 1]);
    expect(parsed.items.map((item) => item.unit), ['정', '캡슐', '정', '정', '정']);
    for (final item in parsed.items) {
      expect(item.timesPerDay, 3);
      expect(item.days, 3);
      expect(item.suggestedTimes, ['08:00', '13:00', '19:00']);
      expect(item.directions, endsWith('식후30분'));
    }
  });

  test('keeps drugs without a dosage form and ignores the ticked options', () {
    final parsed = parser.parse(_load('pharmacy_bag_2.json'));

    expect(parsed.isHighConfidence, isTrue);
    expect(parsed.items.map((item) => item.normalizedName), [
      '룩펠정',
      '미오페닐정',
      '타이레놀8시간이알',
    ]);
    expect(parsed.items.last.fallbackName, '타이레놀8시간이알서방정');
    for (final item in parsed.items) {
      expect(item.dosage, 1);
      expect(item.timesPerDay, 2);
      expect(item.days, 3);
      expect(item.suggestedTimes, ['08:00', '20:00']);
      expect(item.directions, '1정씩2회3일분 식후30분');
    }
  });

  test(
    'normalizes common OCR typos, fractions, and total-quantity columns',
    () {
      final parsed = parser.parse([
        OcrTextLine(text: '약품명', left: .05, top: .1, right: .3, bottom: .12),
        OcrTextLine(text: '투약량', left: .4, top: .1, right: .5, bottom: .12),
        OcrTextLine(text: '횟수', left: .55, top: .1, right: .65, bottom: .12),
        OcrTextLine(text: '일수', left: .7, top: .1, right: .78, bottom: .12),
        OcrTextLine(text: '총투', left: .82, top: .1, right: .92, bottom: .12),
        OcrTextLine(
          text: '타이레놀점500rng',
          left: .05,
          top: .16,
          right: .35,
          bottom: .18,
        ),
        OcrTextLine(text: '1', left: .42, top: .16, right: .46, bottom: .18),
        OcrTextLine(text: '3', left: .58, top: .16, right: .62, bottom: .18),
        OcrTextLine(text: '3', left: .72, top: .16, right: .76, bottom: .18),
        OcrTextLine(text: '9', left: .85, top: .16, right: .89, bottom: .18),
        OcrTextLine(
          text: '아목시실린캡슬 1회 1/2정씩 1일 2회 5일분',
          left: .05,
          top: .22,
          right: .85,
          bottom: .24,
        ),
        OcrTextLine(text: '강남점', left: .05, top: .28, right: .2, bottom: .3),
      ]);

      expect(parsed.isHighConfidence, isTrue);
      expect(parsed.items.map((item) => item.normalizedName), [
        '타이레놀정500mg',
        '아목시실린캡슐',
      ]);
      expect(parsed.items[0].dosage, 1);
      expect(parsed.items[0].timesPerDay, 3);
      expect(parsed.items[0].days, 3);
      expect(parsed.items[1].dosage, .5);
      expect(parsed.items[1].timesPerDay, 2);
      expect(parsed.items[1].days, 5);
    },
  );

  test('marks schedule-less parses as low confidence for AI fallback', () {
    final parsed = parser.parse([
      OcrTextLine(
        text: '타이레놀정500mg',
        left: .1,
        top: .2,
        right: .5,
        bottom: .23,
      ),
    ]);

    expect(parsed.items, hasLength(1));
    expect(parsed.isHighConfidence, isFalse);
  });

  test(
    'does not split a standard Korean prescription with wrapped headers',
    () {
      final parsed = parser.parse([
        OcrTextLine(
          text: '처방전 (환자보관용)',
          left: .05,
          top: .04,
          right: .42,
          bottom: .07,
        ),
        OcrTextLine(
          text: '교부번호 제00123호',
          left: .05,
          top: .09,
          right: .42,
          bottom: .11,
        ),
        OcrTextLine(
          text: '환자성명 홍길동',
          left: .05,
          top: .13,
          right: .42,
          bottom: .15,
        ),
        OcrTextLine(
          text: '주민등록번호 900101-1******',
          left: .05,
          top: .17,
          right: .42,
          bottom: .19,
        ),
        OcrTextLine(
          text: '질병분류기호 J069',
          left: .05,
          top: .21,
          right: .42,
          bottom: .23,
        ),
        OcrTextLine(
          text: '의료기관명칭 가나다내과',
          left: .50,
          top: .09,
          right: .92,
          bottom: .11,
        ),
        OcrTextLine(
          text: '전화번호 032-000-0000',
          left: .50,
          top: .13,
          right: .92,
          bottom: .15,
        ),
        OcrTextLine(
          text: '팩스번호 032-000-0001',
          left: .50,
          top: .17,
          right: .92,
          bottom: .19,
        ),
        OcrTextLine(
          text: '처방의료인 성명 김의사',
          left: .50,
          top: .21,
          right: .92,
          bottom: .23,
        ),
        OcrTextLine(
          text: '면허종별 의사 면허번호',
          left: .50,
          top: .25,
          right: .92,
          bottom: .27,
        ),
        // Wrapped two-line table header spanning both sides of x = 0.46
        OcrTextLine(
          text: '처방 의약품의',
          left: .06,
          top: .31,
          right: .42,
          bottom: .33,
        ),
        OcrTextLine(text: '1회', left: .50, top: .31, right: .58, bottom: .33),
        OcrTextLine(text: '1일', left: .61, top: .31, right: .69, bottom: .33),
        OcrTextLine(text: '총', left: .72, top: .31, right: .79, bottom: .33),
        OcrTextLine(text: '용법', left: .82, top: .31, right: .94, bottom: .33),
        OcrTextLine(text: '명칭', left: .06, top: .34, right: .42, bottom: .36),
        OcrTextLine(text: '투약량', left: .50, top: .34, right: .58, bottom: .36),
        OcrTextLine(text: '투여횟수', left: .61, top: .34, right: .69, bottom: .36),
        OcrTextLine(text: '투약일수', left: .72, top: .34, right: .79, bottom: .36),
        OcrTextLine(
          text: '643301230 룩펠정',
          left: .06,
          top: .40,
          right: .42,
          bottom: .42,
        ),
        OcrTextLine(text: '1', left: .52, top: .40, right: .56, bottom: .42),
        OcrTextLine(text: '3', left: .63, top: .40, right: .67, bottom: .42),
        OcrTextLine(text: '3', left: .74, top: .40, right: .78, bottom: .42),
        OcrTextLine(
          text: '식후 30분',
          left: .82,
          top: .40,
          right: .94,
          bottom: .42,
        ),
        OcrTextLine(
          text: '654001120 미오페닐정',
          left: .06,
          top: .46,
          right: .42,
          bottom: .48,
        ),
        OcrTextLine(text: '1', left: .52, top: .46, right: .56, bottom: .48),
        OcrTextLine(text: '3', left: .63, top: .46, right: .67, bottom: .48),
        OcrTextLine(text: '3', left: .74, top: .46, right: .78, bottom: .48),
        // Drug without a Korean form suffix inside the table
        OcrTextLine(text: '뮤코스타', left: .06, top: .52, right: .42, bottom: .54),
        OcrTextLine(text: '1', left: .52, top: .52, right: .56, bottom: .54),
        OcrTextLine(text: '3', left: .63, top: .52, right: .67, bottom: .54),
        OcrTextLine(text: '3', left: .74, top: .52, right: .78, bottom: .54),
        OcrTextLine(
          text: '조제 시 참고사항',
          left: .50,
          top: .65,
          right: .92,
          bottom: .67,
        ),
        OcrTextLine(
          text: '사용기간 교부일부터 3일',
          left: .50,
          top: .70,
          right: .92,
          bottom: .72,
        ),
      ]);

      expect(parsed.documentType, 'prescription');
      expect(parsed.isHighConfidence, isTrue);
      expect(parsed.items.map((item) => item.normalizedName), [
        '룩펠정',
        '미오페닐정',
        '뮤코스타',
      ]);
      for (final item in parsed.items) {
        expect(item.dosage, 1);
        expect(item.timesPerDay, 3);
        expect(item.days, 3);
      }
    },
  );

  test('reads dose and frequency written without a leading "1일"', () {
    final parsed = parser.parse([
      OcrTextLine(text: '알리코프정', left: .5, top: .1, right: .6, bottom: .12),
      OcrTextLine(
        text: '1정씩3회3일분',
        left: .78,
        top: .1,
        right: .88,
        bottom: .12,
      ),
    ]);

    final item = parsed.items.single;
    expect(item.dosage, 1);
    expect(item.timesPerDay, 3);
    expect(item.days, 3);
  });

  test('redacts the patient line and birth digits of a pharmacy bag', () {
    final texts = PrescriptionRedactor.redact(
      _load('pharmacy_bag_1.json'),
    ).map((line) => line.text).join('\n');

    expect(texts, isNot(contains('홍길동')));
    expect(texts, isNot(contains('010101-3')));
    expect(texts, isNot(contains('만17세')));
    expect(texts, contains('알리코프정'));
  });
}
