import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/domain/prescription_parser.dart';

OcrTextLine line(
  String text,
  double top, {
  double left = .05,
  double right = .9,
}) => OcrTextLine(
  text: text,
  left: left,
  top: top,
  right: right,
  bottom: top + .025,
);

void main() {
  const parser = PrescriptionParser();

  test(
    'reads tilted prescription cells and strips codes and ingredient names',
    () {
      final parsed = parser.parse(
        [
          line('처방전', .02),
          line('교부일자 2026년 12월 21일', .07),
          line('주민등록번호 921203-1******', .11),
          line('서울내과의원 02-123-4567', .15),
          line('처방 의약품의 명칭', .21, right: .49),
          line('1회 투약량', .22, left: .55, right: .66),
          line('1일 투여횟수', .225, left: .69, right: .8),
          line('총 투약일수', .23, left: .84, right: .95),
          line('① [641602040] 타이레놀정500mg', .28, right: .5),
          line('1', .291, left: .57, right: .59),
          line('3', .294, left: .73, right: .75),
          line('5', .30, left: .87, right: .89),
          line('(아세트아미노펜)', .315, left: .12, right: .4),
          line('② 한미아목시실린캡슐', .36, right: .5),
          line('0.5', .369, left: .57, right: .61),
          line('2', .375, left: .75, right: .77),
          line('7', .378, left: .88, right: .9),
          line('본인부담금 12,500원', .46),
          line('서울 종로구 사직로 15', .50),
          line('http://hospital.example/예약', .54),
        ].reversed.toList(),
      );
      expect(parsed.documentType, 'prescription');
      expect(parsed.prescribedDate, DateTime(2026, 12, 21));
      expect(parsed.items.map((item) => item.normalizedName), [
        '타이레놀정500mg',
        '한미아목시실린캡슐',
      ]);
      final tablet = parsed.items.first;
      expect(tablet.fallbackName, '타이레놀정');
      expect(tablet.strength, '500mg');
      expect(tablet.dosage, 1);
      expect(tablet.suggestedTimes, ['08:00', '13:00', '19:00']);
      expect(tablet.suggestedStock, 15);
      final capsule = parsed.items.last;
      expect(capsule.unit, '캡슐');
      expect(capsule.dosage, .5);
      expect(capsule.timesPerDay, 2);
      expect(capsule.days, 7);
      expect(capsule.suggestedStock, 7);
    },
  );

  test('supports headerless rows, merged OCR cells and duplicate products', () {
    final parsed = parser.parse([
      line('1. (641602040) 타이레놀정 650밀리그램(아세트아미노펜) 0.5 2 7', .1),
      line('타이레놀정 650밀리그램 0.5 2 7', .2),
      line('• 암브록솔시럽 2.5mL 4 3', .3),
      line('아스피린장용정100mg 1 1', .4),
      line('90 0 10', .5),
    ]);
    expect(parsed.items.length, 3);
    expect(parsed.items.first.fallbackName, '타이레놀정');
    expect(parsed.items.first.suggestedTimes, ['08:00', '20:00']);
    expect(parsed.items[1].unit, 'mL');
    expect(parsed.items[1].dosage, 2.5);
    expect(parsed.items[1].suggestedTimes, [
      '08:00',
      '12:00',
      '18:00',
      '22:00',
    ]);
    expect(parsed.items.last.days, isNull);
    expect(parsed.items.last.suggestedTimes, ['08:00']);
  });

  test('reads inline and adjacent bag dosing with explicit timing', () {
    final parsed = parser.parse([
      line('약봉투', .01),
      line('조제일자 2026.12.20', .06),
      line('타이레놀정 500 mg', .11),
      line('1일 3회 1회 1정 3일분', .16),
      line('식후 30분', .21),
      line('가바펜틴캡슐 1회 0.5캡슐 하루 2번 5일치', .26),
      line('아침/저녁 식전', .31),
      line('졸피뎀정 10mcg', .36),
      line('• 복용시간: 취침전 1회 1정 3일분', .41),
    ]);
    expect(parsed.documentType, 'pharmacy_bag');
    expect(parsed.prescribedDate, DateTime(2026, 12, 20));
    expect(parsed.items.map((item) => item.suggestedStock), [9, 5, 3]);
    expect(parsed.items[0].directions, contains('식후 30분'));
    expect(parsed.items[1].suggestedTimes, ['08:00', '20:00']);
    expect(parsed.items[2].suggestedTimes, ['22:00']);
  });

  test('filters personal details, medical site metadata, and prices', () {
    final parsed = parser.parse([
      line('처방일자 2026-02-31', .01),
      line('921203 - 1234567 서울아산병원', .07),
      line('서울연세의원', .13),
      line('약제비 5,000원 11 2 3', .19),
      line('주의사항 취침전', .25),
      line('성명 이수정', .31),
      line('총액 1,000원', .37),
      line('팩스 02-1234-5678', .43),
      line('약 봉투 www.example.kr', .49),
      line('복약안내 아침/점심/저녁', .55),
      line('500mg', .61),
    ]);
    expect(parsed.prescribedDate, isNull);
    expect(parsed.items, isEmpty);
  });

  test('does not read a duration as a dosage after a once-daily frequency', () {
    final item = parser.parse([line('졸피뎀정 1일 1회 3일분 자기전', .1)]).items.single;
    expect(item.dosage, isNull);
    expect(item.days, 3);
    expect(item.suggestedTimes, ['22:00']);
    expect(item.suggestedStock, isNull);
  });

  test('joins a wrapped name with the strength and numeric columns', () {
    final item = parser
        .parse([line('글루코파지서방정', .1), line('0.5g  0.5 2 7', .14)])
        .items
        .single;
    expect(item.normalizedName, '글루코파지서방정 0.5g');
    expect(item.form, '서방정');
    expect(item.unit, '정');
    expect(item.suggestedStock, 7);
  });

  test(
    'skips appearance and efficacy descriptions without ending the drug',
    () {
      final parsed = parser.parse([
        line('타이레놀정500mg 흰색의 장방형 필름코팅정', .05),
        line('흰색의 장방형 필름코팅정', .09),
        line('(흰색 원형 정제)', .13),
        line('앞면: TY / 뒷면: 500', .17),
        line('[해열·진통·소염제]', .21),
        line('복용 시 졸음이 올 수 있습니다', .25),
        line('백색 원형 정제', .29, right: .42),
        line('매 식후 30분 1일 3회 3일분', .29, left: .5),
        line('무코스타정 (백색의 원형 필름코팅정)', .33),
        line('성상: 분홍색 타원형 필름코팅정', .37),
        line('위산 분비 억제제', .41, right: .42),
        line('복약안내: 조/석 식전', .41, left: .5),
        line('한미아목시실린캡슐', .45, right: .42),
        line('상부 청색, 하부 백색의 경질캡슐제', .45, left: .5),
        line('식사 후 30분에 복용하세요', .49),
        line('음주를 피하세요', .53),
        line('분할선 있음', .57),
      ]);
      expect(parsed.items.map((item) => item.normalizedName), [
        '타이레놀정500mg',
        '무코스타정',
        '한미아목시실린캡슐',
      ]);
      expect(parsed.items.first.directions, '매 식후 30분 1일 3회 3일분');
      expect(parsed.items.first.days, 3);
      expect(parsed.items.first.suggestedTimes, ['08:00', '13:00', '19:00']);
      expect(parsed.items[1].directions, '조/석 식전');
      expect(parsed.items[1].suggestedTimes, ['08:00', '20:00']);
      expect(parsed.items.last.directions, '식사 후 30분에 복용하세요');
    },
  );

  test('applies top guidance to all drugs across metadata and duplicates', () {
    const guidance = '1일 3회 1회 1포씩 매 식후 30분 3일분';
    final parsed = parser.parse([
      line('복약안내: $guidance', .01),
      line('매 식후 30분', .05),
      line('성명: 김OO', .09),
      line('OO약국', .13),
      line('전화번호 02-123-4567', .17),
      line('조제일자 2026년 12월 21일', .21),
      line('금액 1,000원', .25),
      line('무코스타정', .29),
      line('타이레놀정500mg', .33),
      line('한미아목시실린캡슐', .37),
      line('타이레놀정500mg', .41),
    ]);
    expect(parsed.documentType, 'pharmacy_bag');
    expect(parsed.prescribedDate, DateTime(2026, 12, 21));
    expect(parsed.items, hasLength(3));
    for (final item in parsed.items) {
      expect(item.dosage, 1);
      expect(item.unit, '포');
      expect(item.timesPerDay, 3);
      expect(item.days, 3);
      expect(item.suggestedTimes, ['08:00', '13:00', '19:00']);
      expect(item.directions, guidance);
    }
  });

  test(
    'bottom guidance fills missing fields and preserves individual regimens',
    () {
      final parsed = parser.parse([
        line('타이레놀정500mg', .05),
        line('용법: 반정씩 취침시 총 5일 복용', .10),
        line('무코스타정', .15),
        line('가바펜틴캡슐', .20),
        line('용법: 식사 후 30분', .25),
        line('[복약지도]', .30),
        line('• 1정씩 조/중/석 식후 총 3일', .35),
      ]);
      final individual = parsed.items.first;
      expect(individual.dosage, .5);
      expect(individual.timesPerDay, 1);
      expect(individual.days, 5);
      expect(individual.suggestedTimes, ['22:00']);
      expect(individual.directions, '반정씩 취침시 총 5일 복용');
      for (final item in parsed.items.skip(1)) {
        expect(item.dosage, 1);
        expect(item.days, 3);
        expect(item.timesPerDay, 3);
        expect(item.suggestedTimes, ['08:00', '13:00', '19:00']);
      }
      expect(parsed.items[1].directions, '1정씩 조/중/석 식후 총 3일');
      expect(parsed.items.last.directions, '식사 후 30분');
    },
  );

  for (final header in ['용법', '복약안내', '']) {
    test('routes table guidance to directions with header "$header"', () {
      final parsed = parser.parse([
        line('약제명', .1, right: .24),
        line('모양', .1, left: .24, right: .26),
        line('효과', .1, left: .26, right: .40),
        line('1회량', .1, left: .43, right: .50),
        line('1일횟수', .1, left: .53, right: .63),
        line('총 투약일수', .1, left: .67, right: .77),
        if (header.isNotEmpty) line(header, .1, left: .82, right: .97),
        line('타이레놀정500mg', .2, right: .24),
        line('장방형', .2, left: .24, right: .26),
        line('감기약', .2, left: .26, right: .40),
        line('1', .2, left: .45, right: .48),
        line('3', .2, left: .56, right: .59),
        line('5', .2, left: .70, right: .73),
        line('식후 30분', .2, left: .82, right: .97),
        line('졸피뎀정10mg', .3, right: .24),
        line('백색 원형 정제', .3, left: .26, right: .40),
        line('0.5', .3, left: .45, right: .48),
        line('1', .3, left: .56, right: .59),
        line('7', .3, left: .70, right: .73),
        line('취침전', .3, left: .82, right: .97),
      ]);
      expect(parsed.documentType, 'prescription');
      expect(parsed.items.map((item) => item.normalizedName), [
        '타이레놀정500mg',
        '졸피뎀정10mg',
      ]);
      expect(parsed.items.map((item) => item.directions), ['식후 30분', '취침전']);
      expect(parsed.items.map((item) => item.days), [5, 7]);
      expect(parsed.items.last.suggestedStock, 3.5);
    });
  }

  test('reads Korean dose, frequency, and timing variants', () {
    final parsed = parser.parse([
      line('타이레놀정', .10),
      line('※ 복용방법: 하루에 3번 0.5정씩 2026년 12월 21일 복용', .15),
      line('가바펜틴캡슐', .20),
      line('- 복용안내: 2회/일 기상 직후·자기 전 투약 일수: 7일간', .25),
      line('아스피린장용정', .30),
      line('(100mg)', .35),
      line('매일 3회 조식, 중식, 석식 식사 직후', .40),
      line('센스일반정 2026년 12월 21일 복용', .45),
      line('1회당 반정 취침시', .50),
    ]);
    expect(parsed.items.first.timesPerDay, 3);
    expect(parsed.items.first.dosage, .5);
    expect(parsed.items.first.days, isNull);
    expect(parsed.items[1].timesPerDay, 2);
    expect(parsed.items[1].suggestedTimes, ['07:00', '22:00']);
    expect(parsed.items[1].days, 7);
    expect(parsed.items[2].normalizedName, '아스피린장용정 100mg');
    expect(parsed.items[2].suggestedTimes, ['08:00', '13:00', '19:00']);
    expect(parsed.items.last.normalizedName, '센스일반정');
    expect(parsed.items.last.dosage, .5);
    expect(parsed.items.last.days, isNull);
  });
}
