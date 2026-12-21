import 'package:flutter_test/flutter_test.dart';
import 'package:pillnote/data/local_medication_store.dart';
import 'package:pillnote/domain/dose_schedule.dart';
import 'package:pillnote/repositories/medication_repository.dart';
import 'package:shared_preferences/shared_preferences.dart';

class _FailFirstGroupWrite extends LocalMedicationStore {
  _FailFirstGroupWrite(super.prefs);

  var failNext = true;

  @override
  Future<void> saveGroups(List<Map<String, dynamic>> groups) async {
    await super.saveGroups(groups);
    if (failNext) {
      failNext = false;
      throw StateError('Unable to persist group');
    }
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  final now = DateTime(2026, 12, 21, 9);
  late LocalMedicationStore store;
  late MedicationRepository repository;
  var changes = 0;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    changes = 0;
    store = LocalMedicationStore(await SharedPreferences.getInstance());
    repository = MedicationRepository(
      store: store,
      now: () => now,
      onChanged: () => changes++,
    );
  });

  test(
    'persists each medication and a single group before notifying once',
    () async {
      repository = MedicationRepository(
        store: store,
        now: () => now,
        onChanged: () {
          expect(store.readPills(), hasLength(3));
          expect(store.readGroups(), hasLength(1));
          changes++;
        },
      );
      final existingId = '${now.microsecondsSinceEpoch}';
      await store.savePills([
        {'id': existingId, 'ITEM_NAME': '기존 약'},
      ]);
      final result = await repository.addPillsBatch(
        pills: const [
          BatchPillInput(pill: {'ITEM_NAME': '타이레놀정', 'dosage': .5}, stock: 5),
          BatchPillInput(pill: {'ITEM_NAME': '가바펜틴캡슐'}),
        ],
        group: const BatchGroupInput(
          name: '처방약',
          startDate: '2026-12-21',
          endDate: '2026-12-25',
          times: ['8:00', '20:00', '08:00'],
        ),
      );
      expect(changes, 1);
      expect({existingId, ...result.pillIds, result.groupId}, hasLength(4));
      final pills = store.readPills().skip(1).toList();
      expect(pills.first, containsPair('dosage', .5));
      expect(pills.first, containsPair('stock', 5));
      expect(pills.first, containsPair('trackStock', true));
      expect(pills.last, containsPair('trackStock', false));
      expect(pills.last, containsPair('archived', false));
      expect(pills.first, containsPair('createdAt', now.toIso8601String()));
      expect(pills.first['times'], isEmpty);
      final group = store.readGroups().single;
      expect(group['pillIds'], result.pillIds);
      expect(group['times'], ['08:00', '20:00']);
      expect(
        DoseSchedule.forDate(date: now, pills: pills, groups: [group]),
        hasLength(4),
      );
      expect(
        DoseSchedule.forDate(
          date: DateTime(2026, 12, 26),
          pills: pills,
          groups: [group],
        ),
        isEmpty,
      );
    },
  );

  test(
    'concurrent batches under a fixed clock do not overwrite or reuse IDs',
    () async {
      const input = [
        BatchPillInput(pill: {'ITEM_NAME': '테스트정'}),
      ];
      final batches = await Future.wait([
        repository.addPillsBatch(pills: input),
        repository.addPillsBatch(pills: input),
      ]);
      expect(batches[0].pillIds.single, isNot(batches[1].pillIds.single));
      expect(store.readPills(), hasLength(2));
      expect(changes, 2);
    },
  );

  test('an empty batch makes no changes and creates no group', () async {
    final result = await repository.addPillsBatch(
      pills: [],
      group: const BatchGroupInput(name: '빈 묶음'),
    );
    expect(result.pillIds, isEmpty);
    expect(result.groupId, isNull);
    expect(store.readGroups(), isEmpty);
    expect(changes, 0);
  });

  test(
    'failed group write rolls back only its batch and allows retry',
    () async {
      store = _FailFirstGroupWrite(await SharedPreferences.getInstance());
      repository = MedicationRepository(
        store: store,
        now: () => now,
        onChanged: () => changes++,
      );
      await store.savePills([
        {'id': 'existing', 'ITEM_NAME': '기존 약'},
      ]);
      const pills = [
        BatchPillInput(pill: {'ITEM_NAME': '새로 추가하는 약'}),
      ];
      const group = BatchGroupInput(name: '처방약');

      await expectLater(
        repository.addPillsBatch(pills: pills, group: group),
        throwsStateError,
      );
      expect(store.readPills().single['id'], 'existing');
      expect(store.readGroups(), isEmpty);
      expect(changes, 0);

      final saved = await repository.addPillsBatch(pills: pills, group: group);
      expect(store.readPills(), hasLength(2));
      expect(store.readGroups().single['pillIds'], saved.pillIds);
      expect(changes, 1);
    },
  );
}
