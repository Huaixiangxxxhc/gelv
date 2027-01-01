import 'package:flutter_test/flutter_test.dart';
import 'package:gelv_mobile/features/packages/package_manager.dart';
import 'package:gelv_mobile/features/packages/package_models.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('catalog contains four packages with two versions each', () async {
    final manager = PackageManager();
    final catalog = await manager.load();

    expect(catalog.packages, hasLength(4));
    expect(catalog.packages.every((item) => item.versions.length == 2), isTrue);
    final states = {for (final view in manager.views) view.info.id: view.state};
    expect(states['poetry-core'], PackageState.updateAvailable);
    expect(states['chars-core'], PackageState.updateAvailable);
    expect(states['lexicon-core'], PackageState.notInstalled);
    expect(states['spectrum-core'], PackageState.updateAvailable);
  });

  test(
    'supports install, update, rollback, delete, and stores history',
    () async {
      final manager = PackageManager();
      await manager.load();

      await manager.install('lexicon-core');
      expect(manager.viewOf('lexicon-core').currentVersion?.version, '1.1.0');
      expect(manager.viewOf('lexicon-core').state, PackageState.installed);

      await manager.update('poetry-core');
      expect(manager.viewOf('poetry-core').currentVersion?.version, '2.0.0');
      expect(manager.viewOf('poetry-core').previousVersion?.version, '1.0.0');
      expect(manager.viewOf('poetry-core').canRollback, isTrue);

      await manager.rollback('poetry-core');
      expect(manager.viewOf('poetry-core').currentVersion?.version, '1.0.0');
      expect(manager.viewOf('poetry-core').previousVersion?.version, '2.0.0');
      expect(manager.historyFor('poetry-core').first.action, 'rollback');

      await manager.delete('chars-core');
      expect(manager.viewOf('chars-core').state, PackageState.notInstalled);
      await expectLater(
        manager.delete('poetry-core'),
        throwsA(isA<PackageManagerException>()),
      );
    },
  );

  test('rejects bad checksum and preserves the installed version', () async {
    final manager = PackageManager();
    await manager.load();

    await expectLater(
      manager.update('spectrum-core'),
      throwsA(isA<PackageChecksumException>()),
    );

    final view = manager.viewOf('spectrum-core');
    expect(view.currentVersion?.version, '1.0.0');
    expect(view.previousVersion, isNull);
    expect(manager.historyFor('spectrum-core').first.action, 'update-failed');
  });

  test(
    'offline mode blocks package operations but keeps local state readable',
    () async {
      final manager = PackageManager();
      await manager.load();
      manager.setOffline(true);

      await expectLater(
        manager.update('poetry-core'),
        throwsA(isA<OfflineModeException>()),
      );
      await expectLater(
        manager.install('lexicon-core'),
        throwsA(isA<OfflineModeException>()),
      );
      expect(manager.views, hasLength(4));
      expect(manager.viewOf('poetry-core').currentVersion?.version, '1.0.0');
    },
  );

  test('can simulate a catalog load failure', () async {
    await expectLater(
      PackageManager(simulateLoadFailure: true).load(),
      throwsA(isA<PackageManagerException>()),
    );
  });
}
