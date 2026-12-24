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

class PrescriptionAiFailure implements Exception {
  const PrescriptionAiFailure(this.message, {this.retryable = true});

  final String message;
  final bool retryable;

  @override
  String toString() => message;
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

  static String _aiFailureMessage(Object error) {
    if (error is ApiException) {
      return switch (error.code) {
        'RATE_LIMITED' => 'AI 분석 요청이 많아요. 잠시 후 다시 시도해 주세요.',
        'NETWORK_TIMEOUT' ||
        'PRESCRIPTION_AI_TIMEOUT' => 'AI 분석 응답이 지연되고 있어요. 잠시 후 다시 시도해 주세요.',
        'NETWORK_UNAVAILABLE' => '인터넷에 연결되지 않아 AI 분석을 완료하지 못했어요.',
        'PRESCRIPTION_AI_UNAVAILABLE' => '현재 AI 분석 기능을 사용할 수 없어요.',
        _ => 'AI 정밀 분석에 실패했어요. 잠시 후 다시 시도해 주세요.',
      };
    }
    return 'AI 분석 결과를 확인하지 못했어요. 잠시 후 다시 시도해 주세요.';
  }

  Future<List<PrescriptionScanItem>> scan(
    String path, {
    bool forceRemoteAi = false,
    void Function(List<PrescriptionScanItem> items)? onPreliminary,
    void Function()? onRemoteAi,
    void Function(String message)? onRemoteAiFallback,
    void Function(bool available)? onRemoteAiAvailable,
  }) async {
    final lines = await _gateway.recognizeText(path);
    if (lines.isEmpty) {
      onRemoteAiAvailable?.call(false);
      if (forceRemoteAi) {
        throw const PrescriptionAiFailure(
          '분석할 처방전 문구를 찾지 못해 AI 분석을 진행하지 못했어요.',
          retryable: false,
        );
      }
      return const [];
    }

    if (forceRemoteAi) {
      final redacted = PrescriptionRedactor.redact(lines);
      if (redacted.isEmpty) {
        onRemoteAiAvailable?.call(false);
        throw const PrescriptionAiFailure(
          '분석할 처방전 문구를 찾지 못해 AI 분석을 진행하지 못했어요.',
          retryable: false,
        );
      }
      onRemoteAi?.call();
      try {
        final remote = await _api.parsePrescription(redacted);
        onRemoteAiAvailable?.call(false);
        unawaited(_prefetchDetails(remote.items));
        return remote.items;
      } on ApiException catch (error) {
        onRemoteAiAvailable?.call(true);
        throw PrescriptionAiFailure(_aiFailureMessage(error));
      } on FormatException catch (error) {
        onRemoteAiAvailable?.call(true);
        throw PrescriptionAiFailure(_aiFailureMessage(error));
      }
    }

    final local = _parser.parse(lines);
    final redacted = PrescriptionRedactor.redact(lines);
    if (local.isHighConfidence) {
      onRemoteAiAvailable?.call(redacted.isNotEmpty);
      onPreliminary?.call(_preliminaryItems(local.items));
      final matches = await _match(_queriesFor(local.items));
      final allNotFound = matches.every(
        (match) => match.status == DrugMatchStatus.notFound,
      );
      if (allNotFound && redacted.isNotEmpty) {
        onRemoteAi?.call();
        var remoteFailed = false;
        final remote = await _parseRemotely(
          redacted,
          onFailure: (message) {
            remoteFailed = true;
            onRemoteAiFallback?.call(message);
          },
        );
        onRemoteAiAvailable?.call(remoteFailed);
        if (remote != null && remote.items.isNotEmpty) {
          unawaited(_prefetchDetails(remote.items));
          return remote.items;
        }
      }
      final results = [
        for (final (index, item) in local.items.indexed)
          PrescriptionScanItem(item, matches[index]),
      ];
      unawaited(_prefetchDetails(results));
      return results;
    }

    if (redacted.isNotEmpty) {
      onRemoteAi?.call();
      var remoteFailed = false;
      final remote = await _parseRemotely(
        redacted,
        onFailure: (message) {
          remoteFailed = true;
          onRemoteAiFallback?.call(message);
        },
      );
      onRemoteAiAvailable?.call(remoteFailed);
      if (remote != null && (remote.items.isNotEmpty || local.items.isEmpty)) {
        unawaited(_prefetchDetails(remote.items));
        return remote.items;
      }
    } else {
      onRemoteAiAvailable?.call(false);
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
    List<OcrTextLine> redacted, {
    void Function(String message)? onFailure,
  }) async {
    try {
      return await _api.parsePrescription(redacted);
    } on ApiException catch (error) {
      onFailure?.call(_aiFailureMessage(error));
      return null;
    } on FormatException catch (error) {
      onFailure?.call(_aiFailureMessage(error));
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
