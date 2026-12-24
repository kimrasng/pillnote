import 'package:pillnote/domain/prescription_parser.dart';
import 'package:pillnote/services/api/drug_match.dart';

class PrescriptionScanItem {
  const PrescriptionScanItem(this.parsed, this.match);

  final ParsedPrescriptionItem parsed;
  final DrugMatchResult match;
}

class PrescriptionParseResponse {
  PrescriptionParseResponse({
    required this.documentType,
    required this.prescribedDate,
    required List<PrescriptionScanItem> items,
  }) : items = List.unmodifiable(items);

  final String documentType;
  final DateTime? prescribedDate;
  final List<PrescriptionScanItem> items;
}
