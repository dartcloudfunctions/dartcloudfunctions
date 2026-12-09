import 'package:dartcloudfunctions_api/modules/function/runtime_version_service.dart';
import 'package:dartcloudfunctions_core/entities/dart_runtime_version.dart';
import 'package:dartcloudfunctions_core/repository.dart';
import 'package:test/test.dart';

void main() {
  group('RuntimeVersionService', () {
    test('returns two supported runtimes and separates deprecated lifecycle data', () async {
      final service = RuntimeVersionService(
        _FakeRuntimeRepository([
          _runtime(
            1,
            '3.10.0',
            status: 'deprecating',
            isSelectable: false,
            deprecationAnnouncedAt: DateTime.utc(2026, 4, 1),
            blockNewDeploysAfter: DateTime.utc(2026, 5, 31),
            disableExecutionAfter: DateTime.utc(2026, 6, 30),
          ),
          _runtime(2, '3.11.0'),
          _runtime(3, '3.12.0', isDefault: true),
          _runtime(
            4,
            '3.9.0',
            status: 'disabled',
            isSelectable: false,
            deprecationAnnouncedAt: DateTime.utc(2026, 1, 1),
            blockNewDeploysAfter: DateTime.utc(2026, 3, 2),
            disableExecutionAfter: DateTime.utc(2026, 4, 1),
          ),
        ]),
        now: () => DateTime.utc(2026, 4, 18),
      );

      final catalog = await service.getCatalog();

      expect(catalog.defaultVersion, '3.12.0');
      expect(catalog.supported.map((option) => option.version).toList(), [
        '3.12.0',
        '3.11.0',
      ]);
      expect(catalog.deprecating.single.version, '3.10.0');
      expect(catalog.deprecating.single.isDeployable, isTrue);
      expect(catalog.deprecating.single.isExecutable, isTrue);
      expect(catalog.disabled.single.version, '3.9.0');
      expect(catalog.disabled.single.isExecutable, isFalse);
    });

    test('resolves a blank runtime to the default supported runtime', () async {
      final service = RuntimeVersionService(
        _FakeRuntimeRepository([
          _runtime(1, '3.11.0'),
          _runtime(2, '3.12.0', isDefault: true),
        ]),
        now: () => DateTime.utc(2026, 4, 18),
      );

      expect(await service.resolveRuntimeSelection(null), '3.12.0');
      expect(await service.resolveRuntimeSelection(''), '3.12.0');
      expect(await service.resolveRuntimeSelection('3.11.0'), '3.11.0');
    });

    test('rejects deprecated runtimes for new selections but allows stored ones', () async {
      final service = RuntimeVersionService(
        _FakeRuntimeRepository([
          _runtime(
            1,
            '3.10.0',
            status: 'deprecating',
            isSelectable: false,
            deprecationAnnouncedAt: DateTime.utc(2026, 4, 1),
            blockNewDeploysAfter: DateTime.utc(2026, 5, 31),
            disableExecutionAfter: DateTime.utc(2026, 6, 30),
          ),
          _runtime(2, '3.11.0'),
          _runtime(3, '3.12.0', isDefault: true),
        ]),
        now: () => DateTime.utc(2026, 4, 18),
      );

      await expectLater(
        () => service.resolveRuntimeSelection('3.10.0'),
        throwsA(isA<ArgumentError>()),
      );
      expect(await service.resolveStoredRuntime('3.10.0'), '3.10.0');
    });

    test('blocks deploys once the deprecation deploy window closes', () async {
      final service = RuntimeVersionService(
        _FakeRuntimeRepository([
          _runtime(
            1,
            '3.10.0',
            status: 'deprecating',
            isSelectable: false,
            deprecationAnnouncedAt: DateTime.utc(2026, 4, 1),
            blockNewDeploysAfter: DateTime.utc(2026, 6, 1),
            disableExecutionAfter: DateTime.utc(2026, 6, 30),
          ),
          _runtime(2, '3.11.0'),
          _runtime(3, '3.12.0', isDefault: true),
        ]),
        now: () => DateTime.utc(2026, 6, 15),
      );

      await expectLater(
        () => service.resolveRuntimeForDeployment('3.10.0'),
        throwsA(
          isA<ArgumentError>().having(
            (error) => error.message?.toString(),
            'message',
            contains('no longer deployable'),
          ),
        ),
      );
    });

    test('falls back to the seeded policy when the repository throws', () async {
      final service = RuntimeVersionService(
        _ThrowingRuntimeRepository(),
        now: () => DateTime.utc(2026, 4, 18),
      );

      final catalog = await service.getCatalog();

      expect(catalog.defaultVersion, '3.12.2');
      expect(catalog.supported.map((option) => option.version).toList(), [
        '3.12.2',
        '3.11.0',
      ]);
      expect(catalog.disabled.map((option) => option.version), contains('3.9.0'));
    });
  });
}

class _FakeRuntimeRepository implements DartRuntimeRepository {
  final List<DartRuntimeVersion> runtimes;

  _FakeRuntimeRepository(this.runtimes);

  @override
  Future<List<DartRuntimeVersion>> getAll() async => runtimes;
}

class _ThrowingRuntimeRepository implements DartRuntimeRepository {
  @override
  Future<List<DartRuntimeVersion>> getAll() async {
    throw StateError('runtime table missing');
  }
}

DartRuntimeVersion _runtime(
  int id,
  String version, {
  String status = 'active',
  bool isDefault = false,
  bool isSelectable = true,
  String notes = '',
  DateTime? releasedAt,
  DateTime? deprecationAnnouncedAt,
  DateTime? blockNewDeploysAfter,
  DateTime? disableExecutionAfter,
}) {
  return DartRuntimeVersion(
    id: id,
    version: version,
    status: status,
    isDefault: isDefault,
    isSelectable: isSelectable,
    notes: notes,
    releasedAt: releasedAt,
    deprecationAnnouncedAt: deprecationAnnouncedAt,
    blockNewDeploysAfter: blockNewDeploysAfter,
    disableExecutionAfter: disableExecutionAfter,
  );
}
