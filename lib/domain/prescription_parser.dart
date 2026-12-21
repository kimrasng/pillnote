import 'dart:math' as math;

class OcrTextLine {
  const OcrTextLine({
    required this.text,
    required this.left,
    required this.top,
    required this.right,
    required this.bottom,
  });

  final String text;
  final double left, top, right, bottom;

  double get _height => bottom - top;
  double get _centerY => (top + bottom) / 2;
}

class ParsedPrescriptionItem {
  ParsedPrescriptionItem({
    required this.rawName,
    required this.normalizedName,
    this.fallbackName,
    this.strength,
    this.form,
    required this.unit,
    this.dosage,
    this.timesPerDay,
    this.days,
    List<String> suggestedTimes = const [],
    this.directions,
  }) : suggestedTimes = List.unmodifiable(suggestedTimes);

  final String rawName, normalizedName, unit;
  final String? fallbackName, strength, form, directions;
  final double? dosage;
  final int? timesPerDay, days;
  final List<String> suggestedTimes;

  double? get suggestedStock {
    final amount = dosage;
    final count = suggestedTimes.isEmpty
        ? (timesPerDay ?? 0)
        : suggestedTimes.length;
    final duration = days;
    if (amount == null || count <= 0 || duration == null) return null;
    return amount * count * duration;
  }
}

class ParsedPrescription {
  ParsedPrescription({
    required List<ParsedPrescriptionItem> items,
    this.prescribedDate,
    this.documentType = 'unknown',
  }) : items = List.unmodifiable(items);

  final List<ParsedPrescriptionItem> items;
  final DateTime? prescribedDate;
  final String documentType;
}

class PrescriptionParser {
  const PrescriptionParser();

  static final _edi = RegExp(r'[[\(]?\b\d{9}\b[\]\)]?');
  static final _strength = RegExp(
    r'(\d+(?:\.\d+)?)\s*(밀리그램|마이크로그램|밀리리터|그램|mcg|μg|µg|㎍|mg|㎎|ml|㎖|g|%)',
    caseSensitive: false,
  );
  static final _form = RegExp(
    r'(필름코팅정|서방정|장용정|연질캡슐|경질캡슐|캡슐|패치|크림|연고|'
    r'현탁액|점안액|시럽|정|액|포|산|겔|환)(?=$|[\s\d(\[·])',
  );
  static final _private = RegExp(
    r'\d{6}\s*-\s*(?:[1-4]\d{6}|[1-4]\*+)|'
    r'\b0\d{1,2}\s*[-.)]\s*\d{3,4}\s*[-.]\s*\d{4}\b|'
    r'\b01[016789]\d{7,8}\b|https?://|www\.|[\w.]+@[\w.-]+\.[a-z]{2,}',
    caseSensitive: false,
  );
  static final _metadata = RegExp(
    r'^(?:[※*\s]*)(?:처방전|교부번호|교부일자|처방일자|발행일|환자|성명|주민등록|생년월일|'
    r'의료기관|질병분류|조제\s*시\s*참고|사용기간|본인부담|합계|총액|약제비|'
    r'조제일자|영수증|복약지도|복약안내|주의사항|효능|보관방법|주소|전화|팩스|약국명|'
    r'대표자|사업자|보험|건강보험|연락처|총\s*투약|약품\s*코드|약봉투)'
    r'|(?:병원|의원|약국|보건소)(?:\s|$)|(?:대로|로|길)\s*\d+(?:\s*[-–]\s*\d+)?\s*(?:번지)?(?:\s|$)'
    r'|\d[\d,]*\s*원(?:\s|$)',
  );
  static final _frequency = RegExp(r'(?:1\s*일|하루)\s*(\d+)\s*(?:회|번)');
  static final _dose = RegExp(
    r'1\s*회\s*(?:당\s*)?(\d+(?:\.\d+)?)\s*(캡슐|정|포|ml|회)?',
    caseSensitive: false,
  );
  static final _duration = RegExp(r'(\d+)\s*일\s*(?:분|치|간)');
  static final _direction = RegExp(
    r'취침\s*전|자기\s*전|아침|점심|저녁|식\s*(?:전|후)(?:\s*\d+\s*분)?|공복',
  );
  static final _regimenStart = RegExp(
    '${_frequency.pattern}|${_dose.pattern}|${_duration.pattern}|${_direction.pattern}',
    caseSensitive: false,
  );
  static final _tableTail = RegExp(
    r'\s+(\d+(?:\.\d+)?)\s*(정|캡슐|포|mL|회)?\s+(\d+)\s*(?:회)?(?:\s+(\d+)\s*(?:일)?)?\s*$',
    caseSensitive: false,
  );
  static final _date = RegExp(
    r'(20\d{2})\s*[.년/\-]\s*(\d{1,2})\s*[.월/\-]\s*(\d{1,2})',
  );

  ParsedPrescription parse(List<OcrTextLine> lines) {
    final rows = _rows(lines);
    final items = <String, ParsedPrescriptionItem>{};
    _TableColumns? columns;
    _DrugRow? pending;
    String? leadingDirections;
    var isPrescription = false;
    var isBag = false;
    DateTime? prescribedDate;

    void finishItem() {
      final item = pending?.toItem();
      pending = null;
      if (item == null) return;
      final key = item.normalizedName.toLowerCase().replaceAll(' ', '');
      final prior = items[key];
      if (prior == null || _regimenFields(item) > _regimenFields(prior)) {
        items[key] = item;
      }
    }

    for (final row in rows) {
      final text = row.map((line) => line.text.trim()).join(' ');
      final compact = text.replaceAll(' ', '');
      isPrescription |= compact.contains('처방전') || compact.contains('교부번호');
      isBag |= compact.contains('약봉투') || compact.contains('복약안내');
      if (prescribedDate == null && RegExp(r'교부|처방|발행|조제').hasMatch(text)) {
        prescribedDate = _readDate(text);
      }
      if (_TableColumns.isHeader(compact)) {
        finishItem();
        columns = _TableColumns.fromHeader(row);
        isPrescription = true;
        continue;
      }
      if (_private.hasMatch(text) || _metadata.hasMatch(text)) {
        finishItem();
        leadingDirections = null;
        continue;
      }

      // OCR can wrap a long drug name before its strength, leaving the
      // numeric columns next to the strength on the second line.
      final continued =
          pending != null &&
              pending!.dosage == null &&
              _strength.matchAsPrefix(text) != null
          ? _readTableTail('${pending!.name} $text')
          : null;
      if (continued != null) {
        pending = continued;
        isPrescription = true;
        continue;
      }
      final tableRow = columns?.read(row) ?? _readTableTail(text);
      if (tableRow != null) {
        finishItem();
        pending = tableRow;
        isPrescription = true;
        continue;
      }

      final regimen = _regimenStart.firstMatch(text);
      final name = regimen == null ? text : text.substring(0, regimen.start);
      final directions = regimen == null ? null : text.substring(regimen.start);
      if (_looksLikeDrug(name)) {
        finishItem();
        pending = _DrugRow(name.trim());
        if (items.isEmpty && leadingDirections != null) {
          pending!.addDirections(leadingDirections);
        }
        if (directions != null) {
          pending!.addDirections(directions);
          isBag = true;
        }
        leadingDirections = null;
        continue;
      }
      if (directions != null &&
          RegExp(r'^[\s•·※\-]*(?:용법|복용법|복용시간)?[\s:]*$').hasMatch(name)) {
        isBag = true;
        if (pending == null && items.isEmpty) {
          leadingDirections = [?leadingDirections, directions].join(' ');
        } else {
          pending?.addDirections(directions);
        }
      } else if (pending != null && _isNameContinuation(text)) {
        pending!.name = '${pending!.name} $text';
      } else {
        finishItem();
        leadingDirections = null;
      }
    }
    finishItem();
    return ParsedPrescription(
      items: items.values.toList(),
      prescribedDate: prescribedDate,
      documentType: isPrescription
          ? 'prescription'
          : isBag
          ? 'pharmacy_bag'
          : 'unknown',
    );
  }

  static int _regimenFields(ParsedPrescriptionItem item) => [
    item.dosage,
    item.days,
    item.timesPerDay,
    item.directions,
  ].nonNulls.length;

  static DateTime? _readDate(String text) {
    final match = _date.firstMatch(text);
    if (match == null) return null;
    final year = int.parse(match[1]!);
    final month = int.parse(match[2]!);
    final day = int.parse(match[3]!);
    final date = DateTime(year, month, day);
    return date.month == month && date.day == day ? date : null;
  }

  static bool _looksLikeDrug(String text) {
    final name = _cleanName(text);
    return RegExp(r'[가-힣a-zA-Z]{2}').hasMatch(name.replaceAll(_strength, '')) &&
        (_edi.hasMatch(text) ||
            _form.hasMatch(name) ||
            _strength.hasMatch(name));
  }

  static bool _isNameContinuation(String text) =>
      text.startsWith('(') ||
      text.startsWith('[') ||
      _strength.stringMatch(text) == text;

  static _DrugRow? _readTableTail(String text) {
    final match = _tableTail.firstMatch(text);
    if (match == null) return null;
    final name = text.substring(0, match.start);
    if (!_looksLikeDrug(name)) return null;
    return _DrugRow(
      name,
      dosage: _positiveDouble(match[1]),
      unit: match[2],
      timesPerDay: _positiveInt(match[3]),
      days: _positiveInt(match[4]),
    );
  }

  static String _cleanName(String text) => text
      .replaceFirst(RegExp(r'^\s*(?:\d{1,2}[.)]|[①-⑳•·\-])\s*'), '')
      .replaceAll(_edi, ' ')
      .replaceAllMapped(
        RegExp(r'[\[(]([^\])]+)[\])]'),
        (match) => _strength.stringMatch(match[1]!) ?? '',
      )
      .replaceAll(RegExp(r'^[\s:;,|.·\-]+|[\s:;,|.·\-]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(_strength, (match) => '${match[1]}${match[2]}')
      .trim();

  static List<String> _times(int? count, String directions) {
    final explicit = <String>[
      if (directions.contains('아침')) '08:00',
      if (directions.contains('점심')) '13:00',
      if (directions.contains('저녁'))
        directions.contains('아침') && !directions.contains('점심')
            ? '20:00'
            : '19:00',
      if (RegExp(r'(?:취침|자기)\s*전').hasMatch(directions)) '22:00',
    ];
    if (explicit.isNotEmpty) return explicit;
    return switch (count) {
      1 => const ['08:00'],
      2 => const ['08:00', '20:00'],
      3 => const ['08:00', '13:00', '19:00'],
      4 => const ['08:00', '12:00', '18:00', '22:00'],
      _ => const [],
    };
  }

  static List<List<OcrTextLine>> _rows(List<OcrTextLine> lines) {
    final sorted = lines.where((line) => line.text.trim().isNotEmpty).toList()
      ..sort((a, b) => a._centerY.compareTo(b._centerY));
    final rows = <List<OcrTextLine>>[];
    for (final line in sorted) {
      List<OcrTextLine>? nearest;
      var distance = double.infinity;
      for (final row in rows.reversed) {
        // Distinct cells in a tilted row need some extra tolerance across columns.
        if (row.any(
          (cell) =>
              math.min(cell.right, line.right) > math.max(cell.left, line.left),
        )) {
          continue;
        }
        for (final cell in row) {
          final vertical = (cell._centerY - line._centerY).abs();
          final height = math.max(cell._height, line._height);
          final gap = math.max(
            0.0,
            math.max(cell.left, line.left) - math.min(cell.right, line.right),
          );
          if (vertical <= height * .55 + math.min(height * .5, gap * .045) &&
              vertical < distance) {
            nearest = row;
            distance = vertical;
          }
        }
      }
      if (nearest == null) {
        rows.add([line]);
      } else {
        nearest.add(line);
      }
    }
    for (final row in rows) {
      row.sort((a, b) => a.left.compareTo(b.left));
    }
    return rows..sort((a, b) => a.first._centerY.compareTo(b.first._centerY));
  }
}

double? _positiveDouble(String? text) {
  final value = double.tryParse(text ?? '');
  return value != null && value.isFinite && value > 0 ? value : null;
}

int? _positiveInt(String? text) {
  final value = int.tryParse(text ?? '');
  return value != null && value > 0 ? value : null;
}

class _TableColumns {
  const _TableColumns(this.dose, this.frequency, this.duration);

  final double dose, frequency, duration;

  static bool isHeader(String row) =>
      RegExp(r'약품명|약품의?명칭|약품이름|약제명').hasMatch(row) &&
      row.contains('투약량') &&
      row.contains('횟수') &&
      row.contains('일수');

  static _TableColumns? fromHeader(List<OcrTextLine> row) {
    double? leftOf(String word) => row
        .where((line) => line.text.replaceAll(' ', '').contains(word))
        .firstOrNull
        ?.left;
    final dose = leftOf('투약량');
    final frequency = leftOf('횟수');
    final duration = leftOf('일수');
    if (dose == null ||
        frequency == null ||
        duration == null ||
        dose <= row.first.left ||
        frequency <= dose ||
        duration <= frequency) {
      return null;
    }
    return _TableColumns(dose, frequency, duration);
  }

  _DrugRow? read(List<OcrTextLine> row) {
    final name = <String>[];
    final values = <int, RegExpMatch>{};
    final number = RegExp(
      r'^(\d+(?:\.\d+)?)\s*(정|캡슐|포|mL|회|일)?$',
      caseSensitive: false,
    );
    for (final line in row) {
      final text = line.text.trim();
      final match = number.firstMatch(text);
      final x = (line.left + line.right) / 2;
      if (match == null || (match[1]?.length ?? 0) == 9 || x < dose - .025) {
        name.add(text);
      } else {
        final column = x < frequency - .025
            ? 0
            : x < duration - .025
            ? 1
            : 2;
        // Fall back to the row's text if multiple numeric cells land in a column.
        if (values.containsKey(column)) return null;
        values[column] = match;
      }
    }
    final rawName = name.join(' ');
    final amount = _positiveDouble(values[0]?[1]);
    final count = _positiveInt(values[1]?[1]);
    final days = _positiveInt(values[2]?[1]);
    if (amount == null ||
        (count == null && days == null) ||
        !PrescriptionParser._looksLikeDrug(rawName)) {
      return null;
    }
    return _DrugRow(
      rawName,
      dosage: amount,
      unit: values[0]?[2],
      timesPerDay: count,
      days: days,
    );
  }
}

class _DrugRow {
  _DrugRow(this.name, {this.dosage, this.unit, this.timesPerDay, this.days});

  String name;
  double? dosage;
  String? unit;
  int? timesPerDay, days;
  final _directions = <String>[];

  void addDirections(String text) {
    final dose = PrescriptionParser._dose.firstMatch(
      text.replaceAll(PrescriptionParser._frequency, ' '),
    );
    dosage ??= _positiveDouble(dose?[1]);
    unit ??= dose?[2];
    timesPerDay ??= _positiveInt(
      PrescriptionParser._frequency.firstMatch(text)?[1],
    );
    days ??= _positiveInt(PrescriptionParser._duration.firstMatch(text)?[1]);
    _directions.add(text);
  }

  ParsedPrescriptionItem? toItem() {
    final normalized = PrescriptionParser._cleanName(name);
    if (!RegExp(r'[가-힣a-zA-Z]{2}').hasMatch(normalized)) return null;
    final strength = PrescriptionParser._strength.stringMatch(normalized);
    final fallback = normalized
        .replaceAll(PrescriptionParser._strength, '')
        .trim();
    final form = PrescriptionParser._form.allMatches(normalized).lastOrNull?[1];
    final directions = _directions.join(' ');
    return ParsedPrescriptionItem(
      rawName: name,
      normalizedName: normalized,
      fallbackName: fallback == normalized || fallback.isEmpty
          ? null
          : fallback,
      strength: strength,
      form: form,
      unit: switch (unit?.toLowerCase() ?? form) {
        '캡슐' || '연질캡슐' || '경질캡슐' => '캡슐',
        '포' || '산' => '포',
        'ml' || '시럽' || '현탁액' => 'mL',
        '회' || '점안액' || '패치' || '크림' || '연고' || '겔' => '회',
        _ => '정',
      },
      dosage: dosage,
      timesPerDay: timesPerDay,
      days: days,
      suggestedTimes: PrescriptionParser._times(timesPerDay, directions),
      directions: directions.isEmpty ? null : directions,
    );
  }
}
