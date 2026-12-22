import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:pillnote/domain/prescription_parser.dart';
import 'package:pillnote/domain/prescription_redactor.dart';
import 'package:pillnote/services/api/prescription_parse.dart';
import 'package:pillnote/services/api_client.dart';

export 'package:pillnote/services/api/prescription_parse.dart'
    show PrescriptionScanItem;

abstract interface class PrescriptionOcrGateway {
  Future<List<OcrTextLine>> recognizeText(String imagePath);
}

class NativePrescriptionOcrGateway implements PrescriptionOcrGateway {
  const NativePrescriptionOcrGateway();

  static const _channel = MethodChannel('pillnote/prescription_ocr');

  @override
  Future<List<OcrTextLine>> recognizeText(String imagePath) async {
    final lines = await _channel.invokeListMethod<Map<Object?, Object?>>(
      'recognizeText',
      {'path': imagePath},
    );
    return (lines ?? const [])
        .map(
          (line) => OcrTextLine(
            text: line['text'] as String,
            left: (line['left'] as num).toDouble(),
            top: (line['top'] as num).toDouble(),
            right: (line['right'] as num).toDouble(),
            bottom: (line['bottom'] as num).toDouble(),
          ),
        )
        .toList();
  }
}

enum PrescriptionImageSource { camera, gallery }

abstract interface class PrescriptionImagePicker {
  Future<String?> pickImage(PrescriptionImageSource source);
}

class ImagePickerAdapter implements PrescriptionImagePicker {
  ImagePickerAdapter({ImagePicker? picker}) : _picker = picker ?? ImagePicker();

  final ImagePicker _picker;

  @override
  Future<String?> pickImage(PrescriptionImageSource source) async {
    final image = await _picker.pickImage(
      source: switch (source) {
        PrescriptionImageSource.camera => ImageSource.camera,
        PrescriptionImageSource.gallery => ImageSource.gallery,
      },
      maxWidth: 2200,
      imageQuality: 92,
      requestFullMetadata: false,
    );
    return image?.path;
  }
}

class PrescriptionScanService {
  PrescriptionScanService({
    required this._api,
    this._gateway = const NativePrescriptionOcrGateway(),
    PrescriptionImagePicker? picker,
    this._parser = const PrescriptionParser(),
  }) : _picker = picker ?? ImagePickerAdapter();

  final ApiClient _api;
  final PrescriptionOcrGateway _gateway;
  final PrescriptionImagePicker _picker;
  final PrescriptionParser _parser;

  ApiClient get apiClient => _api;

  static bool get supportsNativeOcr =>
      !kIsWeb &&
      (defaultTargetPlatform == TargetPlatform.android ||
          defaultTargetPlatform == TargetPlatform.iOS);

  Future<String?> pickImage(PrescriptionImageSource source) =>
      _picker.pickImage(source);

  Future<List<PrescriptionScanItem>> scan(
    String path, {
    bool forceRemoteAi = false,
    void Function(List<PrescriptionScanItem> items)? onPreliminary,
    void Function()? onRemoteAi,
  }) async {
    final lines = await _gateway.recognizeText(path);
    if (lines.isEmpty) return const [];

    final local = _parser.parse(lines);
    if (!forceRemoteAi && local.isHighConfidence) {
      onPreliminary?.call(_preliminaryItems(local.items));
      final matches = await _match(_queriesFor(local.items));
      final allNotFound = matches.every(
        (match) => match.status == DrugMatchStatus.notFound,
      );
      if (allNotFound) {
        final redacted = PrescriptionRedactor.redact(lines);
        if (redacted.isNotEmpty) {
          onRemoteAi?.call();
          final remote = await _parseRemotely(redacted);
          if (remote != null && remote.items.isNotEmpty) {
            unawaited(_prefetchDetails(remote.items));
            return remote.items;
          }
        }
      }
      final results = [
        for (final (index, item) in local.items.indexed)
          PrescriptionScanItem(item, matches[index]),
      ];
      unawaited(_prefetchDetails(results));
      return results;
    }

    final redacted = PrescriptionRedactor.redact(lines);
    if (redacted.isNotEmpty) {
      onRemoteAi?.call();
      final remote = await _parseRemotely(redacted);
      if (remote != null && (remote.items.isNotEmpty || local.items.isEmpty)) {
        unawaited(_prefetchDetails(remote.items));
        return remote.items;
      }
    }

    if (local.items.isEmpty) return const [];
    onPreliminary?.call(_preliminaryItems(local.items));
    final matches = await _match(_queriesFor(local.items));
    final results = [
      for (final (index, item) in local.items.indexed)
        PrescriptionScanItem(item, matches[index]),
    ];
    unawaited(_prefetchDetails(results));
    return results;
  }

  static List<PrescriptionScanItem> _preliminaryItems(
    List<ParsedPrescriptionItem> items,
  ) => [
    for (final item in items)
      PrescriptionScanItem(
        item,
        const DrugMatchResult(status: DrugMatchStatus.notFound),
      ),
  ];

  static List<DrugMatchQuery> _queriesFor(List<ParsedPrescriptionItem> items) =>
      [
        for (final item in items)
          DrugMatchQuery(
            // Only catalog search terms leave the device.
            rawName: _limit(item.normalizedName, 100),
            normalizedName: _limit(item.normalizedName, 100),
            fallbackName: item.fallbackName == null
                ? null
                : _limit(item.fallbackName!, 100),
            strength: item.strength == null ? null : _limit(item.strength!, 40),
            form: item.form,
          ),
      ];

  Future<PrescriptionParseResponse?> _parseRemotely(
    List<OcrTextLine> redacted,
  ) async {
    try {
      return await _api.parsePrescription(redacted);
    } on ApiException {
      return null;
    } on FormatException {
      return null;
    }
  }

  Future<void> _prefetchDetails(List<PrescriptionScanItem> items) async {
    final targets = [
      for (final item in items)
        if (item.match.status == DrugMatchStatus.matched &&
            item.match.bestMatch != null)
          item.match.bestMatch!,
    ];
    if (targets.isEmpty) return;
    await Future.wait([for (final drug in targets) fetchDrugDetail(drug)]);
  }

  Future<Map<String, dynamic>> fetchDrugDetail(
    Map<String, dynamic> drug,
  ) async {
    final itemSeq = '${drug['ITEM_SEQ'] ?? ''}'.trim();
    if (itemSeq.isEmpty) return drug;
    try {
      final detail = await _api.drugDetail(itemSeq);
      return {
        ...drug,
        for (final entry in detail.entries)
          if (entry.value != null) entry.key: entry.value,
        'ITEM_SEQ': itemSeq,
      };
    } catch (_) {
      // Catalog guidance is optional. Keep the recognized drug offline.
      return drug;
    }
  }

  Future<Map<String, dynamic>> enrichDrug(Map<String, dynamic> drug) async {
    final consumerInfo = drug['consumerInfo'];
    return consumerInfo is Map && consumerInfo.isNotEmpty
        ? drug
        : fetchDrugDetail(drug);
  }

  Future<List<DrugMatchResult>> _match(List<DrugMatchQuery> queries) async {
    try {
      return await _api.matchDrugs(queries);
    } on ApiException {
      // Keep locally recognized medication available when the catalog is offline.
      return List.filled(
        queries.length,
        const DrugMatchResult(status: DrugMatchStatus.error),
      );
    }
  }

  Future<List<Map<String, dynamic>>> searchDrugs(String name) =>
      _api.searchDrugs(name);

  static String _limit(String text, int max) =>
      text.length > max ? text.substring(0, max).trimRight() : text;
}
