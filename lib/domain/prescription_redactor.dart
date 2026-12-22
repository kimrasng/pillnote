import 'package:pillnote/domain/prescription_parser.dart';

/// Removes known sensitive fields from OCR text before remote parsing.
abstract final class PrescriptionRedactor {
  static final _residentNumber = RegExp(
    r'\d{6}\s*[-–]\s*(?:[1-4]\d{6}|[1-4]\*+)(?![\d*])|'
    // Birth date and the first digit alone, as printed beside a patient name.
    r'(?<!\d)\d{6}\s*[-–]\s*[1-4](?![\d*])',
  );
  static final _phone = RegExp(
    r'(?<!\d)(?:\+?82[\s.-]*\(?0?\d{1,2}\)?[\s.-]*|\(?0\d{1,2}[\s.)-]+)'
    r'\d{3,4}[\s.-]+\d{4}(?!\d)|\b01[016789]\d{7,8}\b|\b1\d{3}[\s.-]+\d{4}\b',
  );
  static final _link = RegExp(
    r'\b(?:https?://|www\.)[^\s<>\]\)]+|'
    r'[\w.!#$%&\x27*+/=?^`{|}~-]+\s*@\s*(?:[\w-]+\s*\.\s*)+[a-z]{2,}\b',
    caseSensitive: false,
  );
  static const _patientLabel =
      r'(?:환\s*자\s*성\s*명|환\s*자\s*명|환\s*자\s*정\s*보|성\s*명|수진자|환\s*자)';
  static const _diseaseLabel = r'(?:질병\s*분류\s*기호|상병\s*코드)';
  static const _labelSeparator = r'(?:\s*[:：]\s*|\s+)';
  static const _name =
      r'[가-힣\u3400-\u9fff]{2,}|[a-zA-Z]+(?:[\x27-][a-zA-Z]+|\s+[a-zA-Z]+)*';
  static const _code = r'[A-Z]\d{2}[A-Z]?(?:\.\d{1,4})?\b';
  static const _codes = '$_code(?:\\s*(?:[,/·]\\s*)?$_code)*';
  // Age, sex or birth digits printed in brackets right after the name.
  static const _patientDetail = r'(?:\s*[(（][\d\s\-–/*세만남여성]{1,30}[)）])';
  static final _patient = RegExp(
    '(?<![가-힣])($_patientLabel$_labelSeparator)(?:$_name)$_patientDetail?',
  );
  static final _disease = RegExp(
    '(?<![가-힣])($_diseaseLabel$_labelSeparator)$_codes',
    caseSensitive: false,
  );
  static final _labelAtEnd = RegExp(
    '(?<![가-힣])($_patientLabel|$_diseaseLabel)\\s*[:：]?\\s*\$',
  );
  static final _diseaseLabelOnly = RegExp('^$_diseaseLabel\$');
  static final _leadingName = RegExp('^(?:[:：]\\s*)?(?:$_name)');
  static final _leadingCodes = RegExp(
    '^(?:[:：]\\s*)?$_codes',
    caseSensitive: false,
  );
  static final _privateContent = RegExp(
    r'\[(?:주민번호|연락처|링크|환자|질병코드)\]'
    r'|주민\s*등록\s*번호|주민\s*번호|전화(?:\s*번호)?|팩스(?:\s*번호)?'
    r'|연락처|이메일|홈페이지|TEL|FAX|EMAIL|URL'
    '|$_patientLabel|$_diseaseLabel',
    caseSensitive: false,
  );
  static final _blank = RegExp(r'^[\s\p{P}\p{S}]*$', unicode: true);

  static List<OcrTextLine> redact(List<OcrTextLine> lines) {
    final sorted =
        [
          for (final line in lines)
            OcrTextLine(
              text: line.text.trim(),
              left: _coordinate(line.left),
              top: _coordinate(line.top),
              right: _coordinate(line.right),
              bottom: _coordinate(line.bottom),
            ),
        ]..sort((a, b) {
          final vertical = a.top.compareTo(b.top);
          return vertical == 0 ? a.left.compareTo(b.left) : vertical;
        });

    // OCR can emit the field label and its value as separate cells on one row.
    final splitFields = <int, (RegExp, String)>{};
    for (final (index, line) in sorted.indexed) {
      final label = _labelAtEnd.firstMatch(line.text);
      if (label == null) continue;
      final neighbor = _rightNeighbor(sorted, index);
      if (neighbor == null) continue;
      splitFields[neighbor] = _diseaseLabelOnly.hasMatch(label[1]!)
          ? (_leadingCodes, '[질병코드]')
          : (_leadingName, '[환자]');
    }

    final redacted = <OcrTextLine>[];
    for (final (index, line) in sorted.indexed) {
      var text = line.text
          .replaceAll(_residentNumber, '[주민번호]')
          .replaceAll(_phone, '[연락처]')
          .replaceAll(_link, '[링크]')
          .replaceAllMapped(_patient, (match) => '${match[1]}[환자]')
          .replaceAllMapped(_disease, (match) => '${match[1]}[질병코드]');
      if (splitFields[index] case (final pattern, final token)) {
        text = text.replaceFirst(pattern, token);
      }
      if (_blank.hasMatch(text.replaceAll(_privateContent, ''))) continue;
      redacted.add(
        OcrTextLine(
          text: _limitText(text),
          left: line.left,
          top: line.top,
          right: line.right,
          bottom: line.bottom,
        ),
      );
      if (redacted.length == 150) break;
    }
    return redacted;
  }

  static int? _rightNeighbor(List<OcrTextLine> lines, int index) {
    final label = lines[index];
    var right = double.infinity;
    int? nearest;
    for (final (candidateIndex, candidate) in lines.indexed) {
      if (candidate.top > label.bottom) break;
      if (candidateIndex != index &&
          candidate.bottom >= label.top &&
          candidate.left >= label.right &&
          candidate.left < right &&
          candidate.text.isNotEmpty) {
        nearest = candidateIndex;
        right = candidate.left;
      }
    }
    return nearest;
  }

  static double _coordinate(double value) =>
      value.isNaN ? 0 : value.clamp(0.0, 1.0);

  static String _limitText(String text) {
    const maxLength = 180;
    if (text.length <= maxLength) return text;
    final lastUnit = text.codeUnitAt(maxLength - 1);
    final endsInSurrogate = lastUnit >= 0xd800 && lastUnit <= 0xdbff;
    return text
        .substring(0, endsInSurrogate ? maxLength - 1 : maxLength)
        .trimRight();
  }
}
