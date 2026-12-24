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
  double get _centerX => (left + right) / 2;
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

  static String unitFor(String? formOrUnit) =>
      switch (formOrUnit?.toLowerCase()) {
        '캡슐' || '연질캡슐' || '경질캡슐' => '캡슐',
        '포' || '산' => '포',
        'ml' || '시럽' || '현탁액' => 'mL',
        '회' || '점안액' || '패치' || '크림' || '연고' || '겔' => '회',
        _ => '정',
      };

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
    this.hasUnparsedDrugHints = false,
  }) : items = List.unmodifiable(items);

  final List<ParsedPrescriptionItem> items;
  final DateTime? prescribedDate;
  final String documentType;
  final bool hasUnparsedDrugHints;

  /// True when the local parser extracted multiple structured medications with
  /// complete schedules and no obvious unparsed drug clues left behind.
  bool get isHighConfidence {
    if (items.length < 2 || hasUnparsedDrugHints) return false;
    for (final item in items) {
      if (item.dosage == null ||
          item.timesPerDay == null ||
          item.days == null) {
        return false;
      }
    }
    return true;
  }
}

class PrescriptionParser {
  const PrescriptionParser();

  static final _edi = RegExp(r'[[\(]?\b\d{9}\b[\]\)]?');
  // Salt and extended-release suffixes that name a drug without a dosage form.
  static final _nameSuffix = RegExp(r'(?:염산염|염산|이알)(?=$|[\s\d(\[·])');
  static final _trailingSalt = RegExp(r'(?:염산염?|이알)$');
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
  static const _metadataLabels =
      r'^(?:[※*\s]*)(?:처방전|교부번호|교부일자|처방일자|발행일|환자|성명|주민등록|생년월일|'
      r'의료기관|질병분류|조제\s*시\s*참고|사용기간|본인부담|합계|총액|약제비|'
      r'조제일자|영수증|보관방법|주소|전화|팩스|약국명|금액|'
      r'대표자|사업자|보험|건강보험|연락처|약품\s*코드|약봉투|병원정보|환자정보|조제약사)';
  static final _metadata = RegExp(
    '$_metadataLabels'
    r'|(?:병원|의원|약국|보건소)(?:\s|$)|(?:대로|로|길)\s*\d+(?:\s*[-–]\s*\d+)?\s*(?:번지)?(?:\s|$)'
    r'|\d[\d,]*\s*원(?:\s|$)',
  );
  // OCR often inserts spaces inside Korean labels such as "환 자성명".
  static final _compactMetadata = RegExp(_metadataLabels);
  static final _guidanceLabel = RegExp(
    r'^[\s•·※*\-\[(]*(복약\s*안내|복약\s*지도|용법|복용\s*(?:방법|안내|시간|법)|투약\s*안내)'
    r'(?=$|[\s:\]\)\d：])\s*[\]\)]?\s*[:：]?\s*',
  );
  static final _color = RegExp(
    r'흰색|백색|미황색|황색|노란색|노랑|연황색|담황색|주황색|분홍색|연분홍|담홍색|'
    r'적색|빨간색|갈색|적갈색|황갈색|청색|파란색|하늘색|담청색|녹색|연두색|초록색|'
    r'보라색|자주색|회색|검정|흑색|투명|무색|유백색|상부|하부|상반부|하반부',
  );
  static final _shape = RegExp(
    r'원형|타원형|장방형|장타원형|삼각형|사각형|오각형|육각형|팔각형|마름모|반원형|'
    r'방패형|물방울형|볼록|납작|분할선|할선',
  );
  static final _appearanceForm = RegExp(
    r'정제|캡슐|필름코팅정|당의정|나정|알약|서방성|서방정|정(?=$|[\s.,)\]])',
  );
  static final _appearanceLabel = RegExp(
    r'^[\s•·※*\-\[(]*(?:성상|모양|색상|외형|식별|표기|각인|앞면|뒷면|전면|후면|분할선|할선)',
  );
  static final _efficacy = RegExp(
    r'^[\s•·※*\-\[(]*(?:효능|효과)|(?:치료|억제|조절|개선|완화|보호)제(?=$|[\s)\].,:])|'
    r'해열|진해\s*거담제|항생제|소화제|항히스타민제|소염\s*진통제|근이완제|에\s*사용|증상\s*완화|'
    r'진통제|콧물약|감기약|기침약',
  );
  static final _caution = RegExp(r'복용\s*시|주의|졸음|음주|어지러움');
  static final _sentence = RegExp(r'하세요|십시오|있습니다|됩니다|합니다|이란');
  static final _frequency = RegExp(
    r'(?:1\s*일|하루(?:에)?|매일|일)\s*(\d+)\s*(?:회|번)|(\d+)\s*회\s*/\s*일|'
    r'(?<=씩)\s*(\d+)\s*(?:회|번)',
  );
  static final _dose = RegExp(
    r'1\s*회\s*(?:당\s*)?(\d+(?:\.\d+)?)(?![\d./]|\s*일)\s*(캡슐|정|포|ml|회)?(?:\s*씩)?'
    r'|(\d+(?:\.\d+)?)\s*(캡슐|정|포|ml)\s*씩'
    r'|(?:1\s*회\s*(?:당\s*)?|(?<![가-힣a-zA-Z\d]))(?:반|1\s*/\s*2|½)\s*정(?:\s*씩)?',
    caseSensitive: false,
  );
  static final _duration = RegExp(
    r'(?:총\s*|투약\s*일수\s*[:：]?\s*)?(\d+)\s*일\s*(?:분|치|간|복용|투약)'
    r'|총\s*(\d+)\s*일(?!\s*\d)',
  );
  static final _mealAbbreviation = RegExp(r'조\s*[/·,]\s*(중\s*[/·,]\s*)?석');
  static final _direction = RegExp(
    r'취침\s*(?:전|시)|자기\s*전|기상\s*(?:직)?후|아침|점심|저녁|조식|중식|석식|'
    '${_mealAbbreviation.pattern}|'
    r'(?:매\s*)?식(?:\s*사)?\s*(?:직후|전|후)(?:\s*\d+\s*분)?|공복|필요\s*시|증상\s*시',
  );
  static final _regimenStart = RegExp(
    '${_frequency.pattern}|${_dose.pattern}|${_duration.pattern}|${_direction.pattern}',
    caseSensitive: false,
  );
  static final _tableTail = RegExp(
    r'\s+(\d+(?:\.\d+)?)\s*(정|캡슐|포|mL|회)?\s+(\d+)\s*(?:회)?(?:\s+(\d+)\s*(?:일)?)?'
    r'(?:\s+\d+(?:\.\d+)?)?\s*$',
    caseSensitive: false,
  );
  static final _date = RegExp(
    r'(20\d{2})\s*[.년/\-]\s*(\d{1,2})\s*[.월/\-]\s*(\d{1,2})(?:\s*일)?'
    r'(?:\s*(?:복용|투약))?',
  );

  ParsedPrescription parse(List<OcrTextLine> lines) {
    final upright = lines.where((line) => !_isRotated(line)).toList();
    final panels = _panels(upright);
    final ParsedPrescription result;
    if (panels.length < 2) {
      result = _parsePanel(upright);
    } else {
      final parsed = [for (final panel in panels) _parsePanel(panel)];
      result = ParsedPrescription(
        items: _mergeItems([for (final panel in parsed) panel.items]),
        prescribedDate: parsed
            .map((panel) => panel.prescribedDate)
            .nonNulls
            .firstOrNull,
        documentType:
            parsed.any((panel) => panel.documentType == 'prescription')
            ? 'prescription'
            : parsed.any((panel) => panel.documentType == 'pharmacy_bag')
            ? 'pharmacy_bag'
            : 'unknown',
      );
    }
    final ediCodes = {
      for (final line in upright)
        for (final match in _edi.allMatches(line.text)) match[0]!,
    };
    return ParsedPrescription(
      items: result.items,
      prescribedDate: result.prescribedDate,
      documentType: result.documentType,
      hasUnparsedDrugHints: ediCodes.length > result.items.length,
    );
  }

  ParsedPrescription _parsePanel(List<OcrTextLine> lines) {
    final rows = _rows(lines);
    // A tick-box summary ("식후30분 / 식전30분 / 식후즉시") closes the bag and
    // everything from its top edge down applies to every drug.
    final boxTop = rows
        .where((row) => _hasMealChoices(row.map((l) => l.text).join(' ')))
        .map((row) => row.map((line) => line.top).reduce(math.min))
        .fold<double?>(null, (a, b) => a == null ? b : math.min(a, b));
    final items = <String, _DrugRow>{};
    _TableColumns? columns;
    _DrugRow? pending;
    final globalDirections = _Regimen();
    var inGlobalGuidance = false;
    var isPrescription = false;
    var isBag = false;
    DateTime? prescribedDate;

    void finishItem() {
      final item = pending;
      pending = null;
      if (item == null) return;
      final key = _cleanName(item.name).toLowerCase().replaceAll(' ', '');
      final prior = items[key];
      if (prior == null || item.regimen.fieldCount > prior.regimen.fieldCount) {
        items[key] = item;
      }
    }

    void addDirections(String text) {
      isBag = true;
      final regimen = inGlobalGuidance ? globalDirections : pending?.regimen;
      (regimen ?? globalDirections).addDirections(text);
    }

    for (var i = 0; i < rows.length; i++) {
      final row = rows[i];
      final rowText = row.map((line) => line.text.trim()).join(' ');
      final compact = rowText.replaceAll(' ', '');
      isPrescription |= compact.contains('처방전') || compact.contains('교부번호');
      isBag |= compact.contains('약봉투') || compact.contains('복약안내');
      if (prescribedDate == null && RegExp(r'교부|처방|발행|조제').hasMatch(rowText)) {
        prescribedDate = _readDate(rowText);
      }
      if (_TableColumns.isHeader(compact)) {
        finishItem();
        columns = _TableColumns.fromHeader(row);
        isPrescription = true;
        continue;
      }
      if (i + 1 < rows.length) {
        final next = rows[i + 1];
        if (next.first._centerY - row.first._centerY <= .06) {
          final combinedRow = [...row, ...next];
          final combinedCompact = combinedRow
              .map((line) => line.text.trim())
              .join('')
              .replaceAll(' ', '');
          if (_TableColumns.isHeader(combinedCompact)) {
            final wrappedColumns = _TableColumns.fromHeader(combinedRow);
            if (wrappedColumns != null) {
              finishItem();
              columns = wrappedColumns;
              isPrescription = true;
              i++;
              continue;
            }
          }
        }
      }
      if (_private.hasMatch(rowText) ||
          _metadata.hasMatch(_descriptionText(rowText)) ||
          _compactMetadata.hasMatch(_descriptionText(compact))) {
        finishItem();
        continue;
      }
      if (boxTop != null && row.first._centerY >= boxTop) {
        finishItem();
        inGlobalGuidance = true;
        final summary = _resolveMealChoice(rowText);
        globalDirections.mealChoice ??= _mealTiming.firstMatch(summary)?[0];
        if (_findRegimen(summary) != null) addDirections(summary);
        continue;
      }

      final tableRow = columns?.read(row);
      if (tableRow != null) {
        finishItem();
        pending = tableRow;
        inGlobalGuidance = false;
        continue;
      }

      final text = row.length == 1
          ? rowText
          : row
                .map((line) => line.text.trim())
                .where((cell) {
                  final description =
                      _isAppearanceDescription(cell) ||
                      _isNonDrugDescription(cell);
                  return !description ||
                      _looksLikeDrug(_stripDrugDescription(cell)) ||
                      _readDirections(cell) != null;
                })
                .join(' ');
      final label = _guidanceLabel.firstMatch(text);
      if (label != null) {
        isBag = true;
        final heading = label[1]!.replaceAll(' ', '');
        if ((heading == '복약안내' || heading == '복약지도') &&
            _guidanceLabel.hasMatch(rowText)) {
          inGlobalGuidance = true;
        }
        final guidance = text.substring(label.end).trim();
        if (guidance.isNotEmpty &&
            !_isAppearanceDescription(guidance) &&
            !_efficacy.hasMatch(guidance) &&
            !_caution.hasMatch(guidance)) {
          addDirections(guidance);
        }
        continue;
      }

      // OCR can wrap a long drug name before its strength, leaving the
      // numeric columns next to the strength on the second line.
      final current = pending;
      final continued =
          current != null &&
          current.regimen.dosage == null &&
          _strength.matchAsPrefix(text) != null;
      final match = _findRegimen(text);
      final prefix = match == null ? text : text.substring(0, match.start);
      final name = _stripDrugDescription(prefix);
      final numericRow = _readTableTail(
        continued ? '${current.name} $prefix' : prefix,
      );
      if (numericRow != null) {
        if (!continued) finishItem();
        pending = numericRow;
        inGlobalGuidance = false;
        isPrescription = true;
        if (match != null) addDirections(text.substring(match.start));
        continue;
      }

      if (_looksLikeDrug(name)) {
        finishItem();
        pending = _DrugRow(name.trim());
        inGlobalGuidance = false;
        if (match != null) addDirections(text.substring(match.start));
        continue;
      }

      final directions = _readDirections(text);
      if (directions != null) {
        addDirections(directions);
      } else if (current != null &&
          !inGlobalGuidance &&
          _isNameContinuation(text)) {
        current.name = '${current.name} $text';
      }
    }
    finishItem();
    return ParsedPrescription(
      items: [for (final item in items.values) item.toItem(globalDirections)],
      prescribedDate: prescribedDate,
      documentType: isPrescription
          ? 'prescription'
          : isBag
          ? 'pharmacy_bag'
          : 'unknown',
    );
  }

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
    if (_isAppearanceDescription(text) || _isNonDrugDescription(text)) {
      return false;
    }
    final name = _cleanName(text);
    return RegExp(r'[가-힣a-zA-Z]{2}').hasMatch(name.replaceAll(_strength, '')) &&
        (_edi.hasMatch(text) ||
            _form.hasMatch(name) ||
            _nameSuffix.hasMatch(name) ||
            _strength.hasMatch(name));
  }

  // Printed vertically along a bag edge; its tall box would merge every row.
  static bool _isRotated(OcrTextLine line) =>
      line.text.trim().length >= 6 &&
      line._height > (line.right - line.left) * 1.5;

  static final _mealTiming = RegExp(
    r'(?:매\s*)?식(?:\s*사)?\s*(?:직후|전|후)(?:\s*\d+\s*분)?|식후\s*즉시',
  );

  static final _mealChoices = RegExp(
    r'(?:[☑☒☐□✓✔]|(?<!\d)[VvDdOo014])?\s*(식후\s*30\s*분|식전\s*30\s*분|식후\s*즉시)',
  );

  /// Keeps the single ticked choice of "식후30분 / 식전30분 / 식후즉시", or none
  /// when the tick cannot be told apart.
  static bool _hasMealChoices(String text) =>
      _mealChoices
          .allMatches(text)
          .map((choice) => choice[1]!.replaceAll(' ', ''))
          .toSet()
          .length >
      1;

  static String _resolveMealChoice(String text) {
    final choices = _mealChoices.allMatches(text).toList();
    if (!_hasMealChoices(text)) return text;
    final ticked = choices
        .where((choice) => RegExp(r'^[☑☒✓✔Vv14]').hasMatch(choice[0]!))
        .toList();
    final rest = text
        .replaceAll(_mealChoices, ' ')
        .replaceAll(RegExp(r'\s+'), ' ');
    return ticked.length == 1
        ? '${rest.trim()} ${ticked.single[1]!.replaceAll(' ', '')}'
        : rest.trim();
  }

  /// Splits side-by-side layouts (receipt beside the drug guide) at the
  /// widest vertical gap that no text crosses.
  static List<List<OcrTextLine>> _panels(List<OcrTextLine> lines) {
    bool substantial(OcrTextLine line) => line.text.trim().length >= 4;
    if (lines.where(substantial).length < 16) return [lines];
    final sorted = [...lines]..sort((a, b) => a.left.compareTo(b.left));
    var edge = sorted.first.right;
    double? gapStart, gapEnd;
    for (final line in sorted.skip(1)) {
      if (line.left > edge &&
          line.left - edge > (gapEnd ?? 0) - (gapStart ?? 0)) {
        final left = lines.where((l) => l.right <= edge).toList();
        final right = lines.where((l) => l.left >= line.left).toList();
        if (left.where(substantial).length >= 8 &&
            right.where(substantial).length >= 8 &&
            line.left - edge >= .015) {
          gapStart = edge;
          gapEnd = line.left;
        }
      }
      edge = math.max(edge, line.right);
    }
    if (gapStart == null || gapEnd == null) return [lines];
    final split = (gapStart + gapEnd) / 2;
    // Never split across a prescription table header whose drug and schedule
    // columns sit on opposite sides of the gap.
    bool headerCrossesSplit(List<OcrTextLine> candidate) {
      final cols = _TableColumns.fromHeader(candidate);
      if (cols == null) return false;
      final xs = cols.positions.values;
      return xs.any((x) => x < split) && xs.any((x) => x >= split);
    }

    final fullRows = _rows(lines);
    for (var i = 0; i < fullRows.length; i++) {
      final row = fullRows[i];
      if (headerCrossesSplit(row)) return [lines];
      if (i + 1 < fullRows.length &&
          fullRows[i + 1].first._centerY - row.first._centerY <= .06 &&
          headerCrossesSplit([...row, ...fullRows[i + 1]])) {
        return [lines];
      }
    }
    final leftPanel = lines.where((line) => line._centerX < split).toList();
    final rightPanel = lines.where((line) => line._centerX >= split).toList();
    // Also refuse splitting a single prescription document whose right side
    // contains only hospital info / numeric columns and no drugs or guidance.
    final fullText = lines.map((l) => l.text.replaceAll(' ', '')).join();
    if ((fullText.contains('처방전') || fullText.contains('교부번호')) &&
        !leftPanel.any(
          (l) => _TableColumns.isHeader(l.text.replaceAll(' ', '')),
        ) &&
        !rightPanel.any((l) => l.text.contains('복약안내'))) {
      return [lines];
    }
    return [leftPanel, rightPanel];
  }

  static bool _sameDrug(ParsedPrescriptionItem a, ParsedPrescriptionItem b) {
    String key(ParsedPrescriptionItem item) =>
        item.normalizedName.toLowerCase().replaceAll(RegExp(r'\s+'), '');
    final x = key(a), y = key(b);
    return x == y ||
        (math.min(x.length, y.length) >= 4 &&
            (x.startsWith(y) || y.startsWith(x)));
  }

  static int _fieldCount(ParsedPrescriptionItem item) =>
      [item.dosage, item.timesPerDay, item.days].nonNulls.length;

  /// Combines the same drug read from several panels. Values come from the
  /// panel that read more fields, and gaps are filled from the others.
  static List<ParsedPrescriptionItem> _mergeItems(
    List<List<ParsedPrescriptionItem>> panels,
  ) {
    final merged = <ParsedPrescriptionItem>[];
    for (final panel in panels) {
      for (final item in panel) {
        final index = merged.indexWhere((other) => _sameDrug(other, item));
        if (index < 0) {
          merged.add(item);
          continue;
        }
        final prior = merged[index];
        final better =
            _fieldCount(item) > _fieldCount(prior) ||
                (_fieldCount(item) == _fieldCount(prior) &&
                    item.directions != null &&
                    prior.directions == null)
            ? item
            : prior;
        final other = identical(better, item) ? prior : item;
        final named = item.normalizedName.length > prior.normalizedName.length
            ? item
            : prior;
        merged[index] = ParsedPrescriptionItem(
          rawName: named.rawName,
          normalizedName: named.normalizedName,
          fallbackName: named.fallbackName,
          strength: named.strength ?? other.strength,
          form: named.form ?? other.form,
          unit: better.dosage != null ? better.unit : other.unit,
          dosage: better.dosage ?? other.dosage,
          timesPerDay: better.timesPerDay ?? other.timesPerDay,
          days: better.days ?? other.days,
          suggestedTimes: better.suggestedTimes.isNotEmpty
              ? better.suggestedTimes
              : other.suggestedTimes,
          directions: better.directions ?? other.directions,
        );
      }
    }
    return merged;
  }

  static String _descriptionText(String text) => text.replaceFirst(
    RegExp(r'^\s*(?:\d{1,2}[.)]|[①-⑳])?\s*[\s•·※*\-\[(]*'),
    '',
  );

  static bool _isAppearanceDescription(String text) =>
      _appearanceLabel.hasMatch(_descriptionText(text)) ||
      (_color.hasMatch(text) &&
          (_shape.hasMatch(text) || _appearanceForm.hasMatch(text))) ||
      (_shape.hasMatch(text) &&
          (_appearanceForm.hasMatch(text) ||
              RegExp(r'의\s|한\s|있는').hasMatch(text)));

  static bool _isNonDrugDescription(String text) =>
      _efficacy.hasMatch(_descriptionText(text)) ||
      _caution.hasMatch(text) ||
      _sentence.hasMatch(text);

  static String _stripDrugDescription(String text) {
    text = text.replaceAll(_date, ' ');
    text = text.replaceAllMapped(RegExp(r'[\[(][^\])]+[\])]'), (match) {
      final wrapped = match[0]!;
      return _isAppearanceDescription(wrapped) || _isNonDrugDescription(wrapped)
          ? ' '
          : wrapped;
    }).trim();
    final appearanceStart = RegExp(
      '^(?:연한|진한|옅은|양면이?)\\s*|^(?:${_color.pattern}|${_shape.pattern})',
    );
    for (final boundary in RegExp(r'[\s\[(|]+').allMatches(text)) {
      final prefix = text.substring(0, boundary.start).trimRight();
      final suffix = text.substring(boundary.start).trimLeft();
      final description = _descriptionText(suffix);
      final appearance =
          _isAppearanceDescription(suffix) &&
          (appearanceStart.hasMatch(description) ||
              _appearanceLabel.hasMatch(description));
      final emptyLabel = _guidanceLabel.stringMatch(suffix) == suffix;
      if ((appearance || emptyLabel) && _looksLikeDrug(prefix)) {
        return prefix;
      }
    }
    return text;
  }

  static String? _readDirections(String text) {
    final match = _findRegimen(text);
    if (match == null || _caution.hasMatch(text) || _efficacy.hasMatch(text)) {
      return null;
    }
    final prefix = text.substring(0, match.start);
    return _isAppearanceDescription(prefix)
        ? text.substring(match.start)
        : text;
  }

  static RegExpMatch? _findRegimen(String text) => _regimenStart.firstMatch(
    text.replaceAllMapped(_date, (date) => ' ' * (date.end - date.start)),
  );

  static bool _isNameContinuation(String text) {
    final strength = text
        .trim()
        .replaceFirst(RegExp(r'^[\[(]\s*'), '')
        .replaceFirst(RegExp(r'\s*[\])]$'), '');
    return _strength.stringMatch(strength) == strength;
  }

  static _DrugRow? _readTableTail(String text) {
    final match = _tableTail.firstMatch(text);
    if (match == null) return null;
    final name = _stripDrugDescription(text.substring(0, match.start));
    if (!_looksLikeDrug(name)) return null;
    return _DrugRow(name)
      ..regimen.dosage = _positiveDouble(match[1])
      ..regimen.unit = match[2]
      ..regimen.timesPerDay = _positiveInt(match[3])
      ..regimen.days = _positiveInt(match[4]);
  }

  static final _ocrUnitTypo = RegExp(
    r'(\d+(?:\.\d+)?)\s*(?:rng|mq|m9)(?=$|[\s\d(\[·])',
    caseSensitive: false,
  );
  // Common Vision OCR confusion of "정" as "점" (only with strength or long drug stems).
  static final _ocrTabletTypo = RegExp(
    r'([가-힣]{2,})(?<!주의|유의|참고|문제|특이|공통|차이|판매|가맹|지정|전문)점(?=\s*\d+(?:\.\d+)?\s*(?:mg|㎎|mcg|g|ml|%))'
    r'|([가-힣]{3,})(?<!주의|유의|참고|문제|특이|공통|차이|판매|가맹|지정|전문)점(?=$|[\s\d(\[·])',
    caseSensitive: false,
  );
  static final _ocrCapsuleTypo = RegExp(r'([가-힣]{2,})캡[슬술](?=$|[\s\d(\[·])');

  static String _cleanName(String text) => text
      .replaceFirst(RegExp(r'^\s*(?:\d{1,2}[.)]|[①-⑳•·+\-])\s*'), '')
      .replaceAll(_edi, ' ')
      .replaceAllMapped(_ocrUnitTypo, (match) => '${match[1]}mg')
      .replaceAllMapped(_ocrTabletTypo, (match) => '${match[1] ?? match[2]}정')
      .replaceAllMapped(_ocrCapsuleTypo, (match) => '${match[1]}캡슐')
      .replaceAllMapped(
        RegExp(r'[\[(]([^\])]+)[\])]'),
        (match) => _strength.stringMatch(match[1]!) ?? '',
      )
      .replaceAll(RegExp(r'^[\s:;,|.·\-]+|[\s:;,|.·\-]+$'), '')
      .replaceAll(RegExp(r'\s+'), ' ')
      .replaceAllMapped(_strength, (match) => '${match[1]}${match[2]}')
      .trim();

  /// Expands common Korean pharmacy-bag column truncations for catalog lookup.
  static String? _expandedFallbackName(String normalized) {
    if (normalized.endsWith('이알')) return '$normalized서방정';
    if (normalized.endsWith('서방')) return '$normalized정';
    if (normalized.endsWith('염산')) return '$normalized염';
    return null;
  }

  static List<String> _explicitTimes(String directions) {
    final meals = _mealAbbreviation.firstMatch(directions);
    final morning = meals != null || RegExp(r'아침|조식').hasMatch(directions);
    final noon = meals?[1] != null || RegExp(r'점심|중식').hasMatch(directions);
    final evening = meals != null || RegExp(r'저녁|석식').hasMatch(directions);
    return [
      if (RegExp(r'기상\s*(?:직)?후').hasMatch(directions)) '07:00',
      if (morning) '08:00',
      if (noon) '13:00',
      if (evening) morning && !noon ? '20:00' : '19:00',
      if (RegExp(r'취침\s*(?:전|시)|자기\s*전').hasMatch(directions)) '22:00',
    ];
  }

  static List<String> _defaultTimes(int? count) {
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
  const _TableColumns(this.positions);

  final Map<String, double> positions;

  static final _headers = {
    'drug': RegExp(r'의약품명|약품의?명칭|처방의약품|의약품의|약품명|약품이름|약제명'),
    'dose': RegExp(r'1회투약량|투약량|1회량|복용량'),
    'frequency': RegExp(r'1일투여횟수|1일횟수|횟수'),
    'duration': RegExp(r'총투약일수|투약일수|총일수|일수'),
    'total': RegExp(r'총투약량|총투량|총투|총량'),
    'directions': RegExp(r'용법|복약안내|복약지도|복용법|복용방법'),
    'appearance': RegExp(r'성상|모양'),
    'efficacy': RegExp(r'효능|효과'),
  };
  static final _number = RegExp(
    r'^(\d+(?:\.\d+)?)\s*(정|캡슐|포|mL|회|일)?$',
    caseSensitive: false,
  );

  static bool isHeader(String row) =>
      _headers.values.take(4).every((pattern) => pattern.hasMatch(row));

  static _TableColumns? fromHeader(List<OcrTextLine> row) {
    final positions = <String, double>{};
    for (final line in row) {
      final text = line.text.replaceAll(' ', '');
      for (final header in _headers.entries) {
        if (header.value.hasMatch(text)) {
          positions.putIfAbsent(header.key, () => line._centerX);
        }
      }
    }
    final required = _headers.keys
        .take(4)
        .map((key) => positions[key])
        .toList();
    if (required.any((x) => x == null) || required.toSet().length != 4) {
      return null;
    }
    return _TableColumns(positions);
  }

  String _columnAt(double x) {
    return positions.entries.reduce((nearest, column) {
      return (column.value - x).abs() < (nearest.value - x).abs()
          ? column
          : nearest;
    }).key;
  }

  _DrugRow? read(List<OcrTextLine> row) {
    if (row.length < 2) return null;
    final name = <String>[];
    final directions = <String>[];
    final values = <String, RegExpMatch>{};
    for (final line in row) {
      final text = line.text.trim();
      final x = line._centerX;
      final column = _columnAt(x);
      final numeric = _number.firstMatch(text);
      if (column == 'appearance' || column == 'efficacy' || column == 'total') {
        continue;
      }
      if (column == 'directions' ||
          (numeric == null && x > positions['duration']! + .03)) {
        if (!PrescriptionParser._isAppearanceDescription(text) &&
            !PrescriptionParser._efficacy.hasMatch(text) &&
            !PrescriptionParser._caution.hasMatch(text)) {
          directions.add(text);
        }
      } else if (numeric != null &&
          column != 'drug' &&
          numeric[1]!.length != 9) {
        // Fall back to reading the combined row when two values overlap a column.
        if (values.containsKey(column)) return null;
        values[column] = numeric;
      } else {
        final cleaned = PrescriptionParser._stripDrugDescription(text);
        if (!PrescriptionParser._isAppearanceDescription(cleaned) &&
            !PrescriptionParser._isNonDrugDescription(cleaned)) {
          name.add(cleaned);
        }
      }
    }
    final rawName = PrescriptionParser._stripDrugDescription(name.join(' '));
    final cleanedName = PrescriptionParser._cleanName(rawName);
    final looksLikeTableDrug =
        PrescriptionParser._looksLikeDrug(rawName) ||
        (values.length >= 2 &&
            !PrescriptionParser._isAppearanceDescription(rawName) &&
            !PrescriptionParser._isNonDrugDescription(rawName) &&
            !PrescriptionParser._metadata.hasMatch(rawName) &&
            RegExp(r'[가-힣a-zA-Z]{2}').hasMatch(cleanedName));
    if (!looksLikeTableDrug) return null;
    return _DrugRow(rawName)
      ..regimen.dosage = _positiveDouble(values['dose']?[1])
      ..regimen.unit = values['dose']?[2]
      ..regimen.timesPerDay = _positiveInt(values['frequency']?[1])
      ..regimen.days = _positiveInt(values['duration']?[1])
      ..regimen.addDirections(directions.join(' '));
  }
}

class _Regimen {
  double? dosage;
  String? unit;
  int? timesPerDay, days;
  String? mealChoice;
  final _directions = <String>[];

  String get directions => _directions.join(' ');
  List<String> get explicitTimes =>
      PrescriptionParser._explicitTimes(directions);
  int get fieldCount =>
      [dosage, timesPerDay, days].nonNulls.length +
      (_directions.isEmpty ? 0 : 1);

  void addDirections(String text) {
    final cleaned = text
        .replaceFirst(PrescriptionParser._guidanceLabel, '')
        .replaceFirst(RegExp(r'^[\s•※*\-]+'), '')
        .replaceAll(RegExp(r'\s+'), ' ')
        // Icon captions beside a guidance cell are sometimes read as numbers.
        .replaceFirst(RegExp(r'\s\d{3,}$'), '')
        .trim();
    if (cleaned.isEmpty) return;
    final frequency = PrescriptionParser._frequency.firstMatch(cleaned);
    final dose = PrescriptionParser._dose.firstMatch(
      cleaned.replaceAll(PrescriptionParser._frequency, ' '),
    );
    if (dose != null && dosage == null) {
      final halfTablet = dose[1] == null && dose[3] == null;
      dosage = halfTablet ? .5 : _positiveDouble(dose[1] ?? dose[3]);
      unit = halfTablet ? '정' : dose[2] ?? dose[4];
    }
    timesPerDay ??= _positiveInt(
      frequency?[1] ?? frequency?[2] ?? frequency?[3],
    );
    final duration = PrescriptionParser._duration.firstMatch(
      cleaned.replaceAll(PrescriptionParser._date, ' '),
    );
    days ??= _positiveInt(duration?[1] ?? duration?[2]);
    if (_directions.any((line) => ' $line '.contains(' $cleaned '))) return;
    _directions.removeWhere((line) => ' $cleaned '.contains(' $line '));
    _directions.add(cleaned);
  }
}

class _DrugRow {
  _DrugRow(this.name);

  String name;
  final regimen = _Regimen();

  ParsedPrescriptionItem toItem(_Regimen global) {
    final normalized = PrescriptionParser._cleanName(name);
    final strength = PrescriptionParser._strength.stringMatch(normalized);
    final fallback = normalized
        .replaceAll(PrescriptionParser._strength, '')
        .trim();
    final effectiveFallback = fallback == normalized || fallback.isEmpty
        ? PrescriptionParser._expandedFallbackName(normalized)
        : fallback;
    // A trailing salt such as "염산" is not the powder form "산".
    final form = PrescriptionParser._trailingSalt.hasMatch(normalized)
        ? null
        : PrescriptionParser._form.allMatches(normalized).lastOrNull?[1];
    final localTimes = regimen.explicitTimes;
    final globalTimes = global.explicitTimes;
    final localCount =
        regimen.timesPerDay ?? (localTimes.isEmpty ? null : localTimes.length);
    final count =
        localCount ??
        global.timesPerDay ??
        (globalTimes.isEmpty ? null : globalTimes.length);
    final times = localTimes.isNotEmpty
        ? localTimes
        : globalTimes.isNotEmpty &&
              (localCount == null || globalTimes.length == localCount)
        ? globalTimes
        : PrescriptionParser._defaultTimes(count);
    final meal = global.mealChoice;
    final directions = regimen.directions.isEmpty
        ? global.directions
        : meal == null ||
              PrescriptionParser._mealTiming.hasMatch(regimen.directions)
        ? regimen.directions
        : '${regimen.directions} $meal';
    final unit = regimen.unit ?? (regimen.dosage == null ? global.unit : null);
    return ParsedPrescriptionItem(
      rawName: name,
      normalizedName: normalized,
      fallbackName: effectiveFallback,
      strength: strength,
      form: form,
      unit: ParsedPrescriptionItem.unitFor(unit ?? form),
      dosage: regimen.dosage ?? global.dosage,
      timesPerDay: count,
      days: regimen.days ?? global.days,
      suggestedTimes: times,
      directions: directions.isEmpty ? null : directions,
    );
  }
}
