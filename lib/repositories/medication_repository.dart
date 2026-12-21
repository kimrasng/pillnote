import 'dart:async';

import 'package:pillnote/data/medication_store.dart';
import 'package:pillnote/models/medication.dart';

class BatchPillInput {
  const BatchPillInput({required this.pill, this.stock});

  final Map<String, dynamic> pill;
  final num? stock;
}

class BatchGroupInput {
  const BatchGroupInput({
    required this.name,
    this.startDate,
    this.endDate,
    this.times = const [],
  });

  final String name;
  final String? startDate, endDate;
  final List<String> times;
}

class BatchAddResult {
  BatchAddResult(List<String> pillIds, {this.groupId})
    : pillIds = List.unmodifiable(pillIds);

  final List<String> pillIds;
  final String? groupId;
}

/// Medication and group edits are persisted locally before notifying sync.
class MedicationRepository {
  MedicationRepository({
    required this._store,
    required this._onChanged,
    DateTime Function()? now,
  }) : _now = now ?? DateTime.now;

  final MedicationStore _store;
  final FutureOr<void> Function() _onChanged;
  final DateTime Function() _now;
  Future<void> _pendingBatchWrites = Future.value();

  int get dataGeneration => _store.dataGeneration;

  List<Map<String, dynamic>> getPills() => _store.readPills();

  List<Map<String, dynamic>> getGroups() =>
      _store.readGroups().where((group) => group['deleted'] != true).toList();

  Future<String> addPill(Map<String, dynamic> pill, num? stock) async {
    final pills = getPills();
    final now = _now();
    final ids = pills.map((pill) => '${pill['id']}').toSet();
    final id = _nextId(now.microsecondsSinceEpoch, ids);
    pills.add(_newPill(pill, id, now.toIso8601String(), stock));
    await _savePills(pills);
    return id;
  }

  Future<BatchAddResult> addPillsBatch({
    required List<BatchPillInput> pills,
    BatchGroupInput? group,
  }) async {
    if (pills.isEmpty) return BatchAddResult([]);
    final generation = _store.dataGeneration;
    final write = _pendingBatchWrites.then((_) async {
      if (generation != _store.dataGeneration) return BatchAddResult([]);
      final existingPills = getPills();
      final usedIds = {for (final pill in existingPills) '${pill['id']}'};
      final now = _now();
      final timestamp = now.toIso8601String();
      var nextId = now.microsecondsSinceEpoch;
      final additions = [
        for (final input in pills)
          _newPill(
            input.pill,
            _nextId(nextId++, usedIds),
            timestamp,
            input.stock,
          ),
      ];
      final ids = [for (final pill in additions) pill['id'] as String];
      String? groupId;
      try {
        await _store.savePills([...existingPills, ...additions]);
        if (generation != _store.dataGeneration) return BatchAddResult([]);
        if (group != null) {
          final groups = _store.readGroups();
          usedIds.addAll(groups.map((item) => '${item['id']}'));
          groupId = _nextId(nextId, usedIds);
          await _store.saveGroups([
            ...groups,
            {
              'id': groupId,
              'name': group.name,
              'startDate': group.startDate,
              'endDate': group.endDate,
              'times': Medication.times(group.times),
              'pillIds': ids,
              'updatedAt': timestamp,
              'deleted': false,
            },
          ]);
        }
      } catch (_) {
        if (generation == _store.dataGeneration) {
          // Remove this batch only, preserving edits made while the write ran.
          await Future.wait([
            _store.savePills(
              getPills()..removeWhere((pill) => ids.contains(pill['id'])),
            ),
            if (groupId != null)
              _store.saveGroups(
                _store.readGroups()
                  ..removeWhere((item) => item['id'] == groupId),
              ),
          ]);
        }
        rethrow;
      }
      if (generation != _store.dataGeneration) return BatchAddResult([]);
      return BatchAddResult(ids, groupId: groupId);
    });
    _pendingBatchWrites = write.then<void>(
      (_) {},
      onError: (Object _, StackTrace _) {},
    );
    final result = await write;
    if (generation == _store.dataGeneration && result.pillIds.isNotEmpty) {
      await _onChanged();
    }
    return result;
  }

  static String _nextId(int candidate, Set<String> usedIds) {
    while (!usedIds.add('$candidate')) {
      candidate++;
    }
    return '$candidate';
  }

  static Map<String, dynamic> _newPill(
    Map<String, dynamic> pill,
    String id,
    String timestamp,
    num? stock,
  ) => {
    ...pill,
    'id': id,
    'createdAt': timestamp,
    'updatedAt': timestamp,
    'startDate': pill['startDate'],
    'endDate': pill['endDate'],
    'times': Medication.times(pill['times']),
    'stock': stock,
    'trackStock': stock != null,
    'dosage': pill['dosage'] ?? 1.0,
    'archived': false,
  };

  Future<void> updatePill(String id, Map<String, dynamic> changes) async {
    final pills = getPills();
    final index = pills.indexWhere((pill) => pill['id'].toString() == id);
    if (index == -1) return;
    pills[index] = {
      ...pills[index],
      ...changes,
      'id': id,
      'updatedAt': _now().toIso8601String(),
    };
    await _savePills(pills);
  }

  Future<void> archivePill(String id, bool archived) => updatePill(id, {
    'archived': archived,
    'archivedAt': archived ? _now().toIso8601String() : null,
  });

  Future<void> updatePillSchedule(
    String pillId,
    String? startDate,
    String? endDate,
    List<String> times,
    double dosage,
  ) => updatePill(pillId, {
    'startDate': startDate,
    'endDate': endDate,
    'times': times,
    'dosage': dosage,
  });

  Future<void> removePill(String pillId) async {
    final pills = getPills()..removeWhere((pill) => pill['id'] == pillId);
    await _savePills(pills);
  }

  Future<void> removePillFromGroups(String pillId) async {
    final groups = _store.readGroups();
    for (final group in groups) {
      final ids = List<dynamic>.from(group['pillIds'] as List? ?? const []);
      ids.removeWhere((id) => id.toString() == pillId);
      group['pillIds'] = ids;
    }
    groups.removeWhere((group) => (group['pillIds'] as List).isEmpty);
    await _saveGroups(groups);
  }

  Future<void> saveGroup(Map<String, dynamic> group) async {
    final groups = _store.readGroups();
    final now = _now();
    final saved = {
      ...group,
      'id': group['id'] ?? now.microsecondsSinceEpoch.toString(),
      'updatedAt': now.toIso8601String(),
      'deleted': false,
    };
    final index = groups.indexWhere((item) => item['id'] == saved['id']);
    if (index == -1) {
      groups.add(saved);
    } else {
      groups[index] = saved;
    }
    await _saveGroups(groups);
  }

  Future<void> removeGroup(String groupId) async {
    final groups = _store.readGroups();
    for (final group in groups.where((g) => g['id'] == groupId)) {
      group['deleted'] = true;
      group['updatedAt'] = _now().toIso8601String();
    }
    await _saveGroups(groups);
  }

  Future<void> _savePills(List<Map<String, dynamic>> pills) async {
    final generation = _store.dataGeneration;
    await _store.savePills(pills);
    if (generation != _store.dataGeneration) return;
    await _onChanged();
  }

  Future<void> _saveGroups(List<Map<String, dynamic>> groups) async {
    final generation = _store.dataGeneration;
    await _store.saveGroups(groups);
    if (generation != _store.dataGeneration) return;
    await _onChanged();
  }
}
