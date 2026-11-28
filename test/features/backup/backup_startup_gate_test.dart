import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/backup/data/backup_service.dart';
import 'package:hiddify/features/backup/data/backup_startup_gate.dart';

void main() {
  group('BackupStartupGate', () {
    test('no journal allows the normal start', () async {
      var opened = 0;
      final gate = BackupStartupGate(
        recover: () async => BackupRecoveryResult.none,
        openDatabase: () async => opened++,
      );

      expect(await gate.runRecovery(), BackupRecoveryResult.none);
      expect(gate.databaseAllowed, isTrue);
      await gate.openDatabase();
      expect(opened, 1);
    });

    for (final result in [BackupRecoveryResult.rolledBack, BackupRecoveryResult.finished]) {
      test('$result allows the normal start', () async {
        var opened = 0;
        final gate = BackupStartupGate(recover: () async => result, openDatabase: () async => opened++);

        expect(await gate.runRecovery(), result);
        expect(gate.databaseAllowed, isTrue);
        await gate.openDatabase();
        expect(opened, 1);
      });
    }

    test('a failed recovery never opens the database', () async {
      var opened = 0;
      final gate = BackupStartupGate(
        recover: () async => BackupRecoveryResult.failed,
        openDatabase: () async => opened++,
      );

      expect(await gate.runRecovery(), BackupRecoveryResult.failed);
      expect(gate.databaseAllowed, isFalse);
      await expectLater(gate.openDatabase(), throwsA(isA<BackupRecoveryIncompleteException>()));
      expect(opened, 0);
    });

    test('a recovery that throws is a failure and never opens the database', () async {
      var opened = 0;
      final errors = <Object>[];
      final gate = BackupStartupGate(
        recover: () async => throw const FormatException('damaged journal'),
        openDatabase: () async => opened++,
        onError: (error, _) => errors.add(error),
      );

      expect(await gate.runRecovery(), BackupRecoveryResult.failed);
      expect(gate.databaseAllowed, isFalse);
      await expectLater(gate.openDatabase(), throwsA(isA<BackupRecoveryIncompleteException>()));
      expect(opened, 0);
      expect(errors.single, isA<FormatException>());
    });

    test('the database stays closed until the first recovery runs', () async {
      var opened = 0;
      final gate = BackupStartupGate(
        recover: () async => BackupRecoveryResult.none,
        openDatabase: () async => opened++,
      );

      expect(gate.databaseAllowed, isFalse);
      await expectLater(gate.openDatabase(), throwsA(isA<BackupRecoveryIncompleteException>()));
      expect(opened, 0);
    });

    test('a retry after a temporary failure allows the start', () async {
      var opened = 0;
      var attempts = 0;
      final gate = BackupStartupGate(
        recover: () async {
          attempts++;
          return attempts == 1 ? BackupRecoveryResult.failed : BackupRecoveryResult.rolledBack;
        },
        openDatabase: () async => opened++,
      );

      expect(await gate.runRecovery(), BackupRecoveryResult.failed);
      expect(gate.databaseAllowed, isFalse);
      expect(await gate.runRecovery(), BackupRecoveryResult.rolledBack);
      expect(gate.databaseAllowed, isTrue);
      await gate.openDatabase();
      expect(opened, 1);
      expect(attempts, 2);
    });
  });
}
