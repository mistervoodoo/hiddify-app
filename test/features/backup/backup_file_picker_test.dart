import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hiddify/features/backup/data/backup_file_picker.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:path/path.dart' as p;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('hiddify_hlb_pick_');
  });

  tearDown(() async {
    if (await root.exists()) await root.delete(recursive: true);
  });

  FilePickerResult chosen(PlatformFile file) => FilePickerResult([file]);

  group('pickBackupArchive', () {
    test('reads an .hlb file from the path the picker returned', () async {
      final file = File(p.join(root.path, 'backup.hlb'))..writeAsBytesSync([1, 2, 3]);

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'backup.hlb', size: 3, path: file.path)),
      );

      expect(picked, isA<BackupArchiveSelected>());
      expect((picked as BackupArchiveSelected).bytes, [1, 2, 3]);
    });

    test('accepts an upper-case extension', () async {
      final file = File(p.join(root.path, 'BACKUP.HLB'))..writeAsBytesSync([1]);

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'BACKUP.HLB', size: 1, path: file.path)),
      );

      expect(picked, isA<BackupArchiveSelected>());
    });

    test('reads bytes when the picker already loaded them', () async {
      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'backup.hlb', size: 2, bytes: Uint8List.fromList([7, 8]))),
      );

      expect(picked, isA<BackupArchiveSelected>());
      expect((picked as BackupArchiveSelected).bytes, [7, 8]);
    });

    test('rejects a file with another extension', () async {
      final file = File(p.join(root.path, 'backup.zip'))..writeAsBytesSync([1, 2, 3]);

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'backup.zip', size: 3, path: file.path)),
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.wrongExtension);
    });

    test('treats closing the picker as a cancellation, not an error', () async {
      expect(await pickBackupArchive(pick: () async => null), isA<BackupArchiveCancelled>());
      expect(await pickBackupArchive(pick: () async => const FilePickerResult([])), isA<BackupArchiveCancelled>());
    });

    test('an unexpected multiple-file result is refused instead of guessing', () async {
      final picked = await pickBackupArchive(
        pick: () async =>
            FilePickerResult([PlatformFile(name: 'one.hlb', size: 1), PlatformFile(name: 'two.hlb', size: 1)]),
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.pickerFailed);
    });

    test('a PlatformException from the picker is a picker failure', () async {
      final picked = await pickBackupArchive(pick: () async => throw PlatformException(code: 'unsupported_filter'));

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.pickerFailed);
    });

    test('a FileSystemException from the picker is unreadable', () async {
      final picked = await pickBackupArchive(pick: () async => throw const FileSystemException('gone'));

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.unreadable);
    });

    test('a file that disappeared before the read is unreadable', () async {
      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'backup.hlb', size: 3, path: p.join(root.path, 'missing.hlb'))),
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.unreadable);
    });

    test('a read error is unreadable', () async {
      final file = File(p.join(root.path, 'backup.hlb'))..writeAsBytesSync([1, 2, 3]);

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'backup.hlb', size: 3, path: file.path)),
        readFile: (_) async => throw const FileSystemException('read failed'),
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.unreadable);
    });

    test('a file over the limit is refused before it is read', () async {
      final big = File(p.join(root.path, 'big.hlb'));
      final handle = await big.open(mode: FileMode.write);
      await handle.truncate(backupMaxArchiveBytes + 1);
      await handle.close();
      var read = false;

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'big.hlb', size: backupMaxArchiveBytes + 1, path: big.path)),
        readFile: (_) async {
          read = true;
          return Uint8List(0);
        },
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
      expect(read, isFalse);
    });

    test('a cached copy larger than the reported size is refused before it is read', () async {
      final big = File(p.join(root.path, 'cached.hlb'));
      final handle = await big.open(mode: FileMode.write);
      await handle.truncate(backupMaxArchiveBytes + 1);
      await handle.close();
      var read = false;

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'cached.hlb', size: 10, path: big.path)),
        readFile: (_) async {
          read = true;
          return Uint8List(0);
        },
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
      expect(read, isFalse);
    });

    test('inline bytes over the limit are refused', () async {
      final picked = await pickBackupArchive(
        pick: () async =>
            chosen(PlatformFile(name: 'backup.hlb', size: backupMaxArchiveBytes + 1, bytes: Uint8List(0))),
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
    });

    test('a file exactly at the injected limit is accepted', () async {
      final file = File(p.join(root.path, 'exact.hlb'))..writeAsBytesSync(List.filled(8, 1));

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'exact.hlb', size: 8, path: file.path)),
        maxArchiveBytes: 8,
      );

      expect(picked, isA<BackupArchiveSelected>());
      expect((picked as BackupArchiveSelected).bytes, hasLength(8));
    });

    test('a picker size one byte over the injected limit is refused before reading', () async {
      var read = false;

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'big.hlb', size: 9, path: p.join(root.path, 'missing.hlb'))),
        maxArchiveBytes: 8,
        readFile: (_) async {
          read = true;
          return Uint8List(0);
        },
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
      expect(read, isFalse);
    });

    test('a cached file one byte over the injected limit is refused before reading', () async {
      final file = File(p.join(root.path, 'cached.hlb'))..writeAsBytesSync(List.filled(9, 1));
      var read = false;

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'cached.hlb', size: 8, path: file.path)),
        maxArchiveBytes: 8,
        readFile: (_) async {
          read = true;
          return Uint8List(0);
        },
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
      expect(read, isFalse);
    });

    test('bytes returned by the reader are rechecked against the limit', () async {
      final file = File(p.join(root.path, 'grew.hlb'))..writeAsBytesSync(List.filled(8, 1));

      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'grew.hlb', size: 8, path: file.path)),
        maxArchiveBytes: 8,
        readFile: (_) async => Uint8List(9),
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
    });

    test('inline bytes are rechecked by their actual length', () async {
      final picked = await pickBackupArchive(
        pick: () async => chosen(PlatformFile(name: 'inline.hlb', size: 8, bytes: Uint8List(9))),
        maxArchiveBytes: 8,
      );

      expect(picked, isA<BackupArchiveRejected>());
      expect((picked as BackupArchiveRejected).reason, BackupArchiveRejection.tooLarge);
    });
  });

  group('saveBackupArchive', () {
    test('a non-null path from the platform is a save', () async {
      String? asked;
      final result = await saveBackupArchive(
        Uint8List.fromList([1, 2]),
        desktop: false,
        now: () => DateTime.utc(2026, 1, 2),
        save: (name) async {
          asked = name;
          return '/somewhere/backup.hlb';
        },
      );

      expect(result, BackupArchiveSave.saved);
      expect(asked, 'hiddify-lite-backup-2026-01-02.hlb');
    });

    test('closing the save dialog is a cancellation, not a save', () async {
      final result = await saveBackupArchive(Uint8List.fromList([1]), desktop: false, save: (_) async => null);

      expect(result, BackupArchiveSave.cancelled);
    });

    test('a PlatformException from the save dialog is a failure', () async {
      final result = await saveBackupArchive(
        Uint8List.fromList([1]),
        desktop: false,
        save: (_) async => throw PlatformException(code: 'no_activity'),
      );

      expect(result, BackupArchiveSave.failed);
    });

    test('a desktop write error is a failure', () async {
      final blocker = File(p.join(root.path, 'blocker'))..writeAsStringSync('not a directory');

      final result = await saveBackupArchive(
        Uint8List.fromList([1]),
        desktop: true,
        save: (_) async => p.join(blocker.path, 'backup'),
      );

      expect(result, BackupArchiveSave.failed);
    });

    test('desktop writes the file and adds the extension when the dialog left it out', () async {
      final result = await saveBackupArchive(
        Uint8List.fromList([4, 5, 6]),
        desktop: true,
        save: (_) async => p.join(root.path, 'out'),
      );

      expect(result, BackupArchiveSave.saved);
      expect(await File(p.join(root.path, 'out.hlb')).readAsBytes(), [4, 5, 6]);
    });
  });
}
