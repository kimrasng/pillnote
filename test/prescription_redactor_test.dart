import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/domain/prescription_parser.dart';
import 'package:pillnote/domain/prescription_redactor.dart';

OcrTextLine _line(
  String text,
  double top, {
  double left = .1,
  double right = .9,
}) => OcrTextLine(
  text: text,
  left: left,
  top: top,
  right: right,
  bottom: top + .02,
);

void main() {
  test('drops empty rows and rows containing only sensitive fields', () {
    final result = PrescriptionRedactor.redact([
      _line(' ', .01),
      _line('921203-1234567', .04),
      _line('주민등록번호 921203-1******', .07),
      _line('전화 (02) 123-4567 / 팩스 031.1234.5678', .1),
      _line('01012345678', .13),
      _line('전화 +82 (2) 123-4567 / 1588-1234', .14),
      _line('이메일: hong+rx @ example . com', .16),
      _line('홈페이지: www.example.com/patient?id=1', .19),
      _line('성명 홍길동', .22),
      _line('수진자: 김민수', .25),
      _line('질병분류기호 J06.9, K29.7', .28),
      _line('타이레놀정500mg', .31),
      _line('복약안내: 1일 3회 식후 30분', .34),
    ]);

    expect(result.map((line) => line.text), [
      '타이레놀정500mg',
      '복약안내: 1일 3회 식후 30분',
    ]);
  });

  test('masks sensitive values while retaining nearby medication guidance', () {
    final result = PrescriptionRedactor.redact([
      _line('환자명: 홍길동 타이레놀정500mg 1정', .1),
      _line('1일 3회 주민번호 921203-1****** TEL 010-1234-5678', .2),
      _line('식후 30분 상병코드 k29.7 / J06.9', .3),
      _line('식후 30분 https://example.com/rx/1 hong@example.com', .4),
      _line('아침에는 1정 환자성명：김민수', .5),
    ]);

    expect(result.map((line) => line.text), [
      '환자명: [환자] 타이레놀정500mg 1정',
      '1일 3회 주민번호 [주민번호] TEL [연락처]',
      '식후 30분 상병코드 [질병코드]',
      '식후 30분 [링크] [링크]',
      '아침에는 1정 환자성명：[환자]',
    ]);
  });

  test('masks the name with its birth digits, age and sex', () {
    final result = PrescriptionRedactor.redact([
      _line('환 자성명 홍길동(010101-3)', .1),
      _line('• 환자정보 : 홍길동(만17세/남)', .2),
      _line('환자명: 홍길동 타이레놀정500mg(1정)', .3),
    ]);

    // Rows left with only a label are dropped, so the name never leaves.
    expect(result.map((line) => line.text), ['환자명: [환자] 타이레놀정500mg(1정)']);
  });

  test(
    'masks values recognized in a separate cell to the right of a label',
    () {
      final result = PrescriptionRedactor.redact([
        _line('홍길동 타이레놀정500mg', .09, left: .3),
        _line('환자:', .1, right: .2),
        _line('질병분류기호', .2, right: .2),
        _line('J06.9, K29.7', .2, left: .3),
        _line('아침 식후 1정', .3),
      ]);

      expect(result.map((line) => line.text), ['[환자] 타이레놀정500mg', '아침 식후 1정']);
    },
  );

  test('sorts by position, truncates text and caps the sanitized payload', () {
    final result = PrescriptionRedactor.redact([
      for (var index = 150; index >= 1; index--)
        _line('약품 $index', index / 200),
      const OcrTextLine(
        text: '약품',
        left: -1,
        top: -.1,
        right: 2,
        bottom: double.nan,
      ),
      _line('  약${'💊' * 180} hong@example.com', .002),
    ]);

    expect(result, hasLength(150));
    expect(result.first.text, '약품');
    expect(result.first.left, 0);
    expect(result.first.top, 0);
    expect(result.first.right, 1);
    expect(result.first.bottom, 0);
    expect(result[1].text, '약${'💊' * 89}');
    expect(result.last.text, '약품 148');
  });
}
