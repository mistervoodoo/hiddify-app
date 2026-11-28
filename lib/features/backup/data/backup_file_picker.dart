import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart' show kIsWeb;
import 'package:flutter/services.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:hiddify/utils/platform_utils.dart';

/// Why a chosen file was not accepted.
enum BackupArchiveRejection { wrongExtension, tooLarge, unreadable, pickerFailed }

/// The outcome of choosing a backup file. Cancelling is not an error.
sealed class BackupArchivePick {
  const BackupArchivePick();
}

final class BackupArchiveSelected extends BackupArchivePick {
  const BackupArchiveSelected(this.bytes);

  final Uint8List bytes;
}

final class BackupArchiveCancelled extends BackupArchivePick {
  const BackupArchiveCancelled();
}

final class BackupArchiveRejected extends BackupArchivePick {
  const BackupArchiveRejected(this.reason);

  final BackupArchiveRejection reason;
}

/// Chooses a backup file and reads it without ever allocating a file that is
/// already known to be too large.
///
/// The picker is opened as [FileType.any]: Android has no MIME type for `.hlb`,
/// and `file_picker` rejects a custom filter with an empty MIME list before the
/// system picker opens. The extension is only a cheap first check; the archive's
/// magic, format, and authentication are verified by `BackupCrypto.open` in
/// `inspect`, before anything is replaced.
Future<BackupArchivePick> pickBackupArchive({
  Future<FilePickerResult?> Function()? pick,
  Future<Uint8List> Function(File file)? readFile,
  // Tests pass a smaller value; production callers use the default.
  int maxArchiveBytes = backupMaxArchiveBytes,
}) async {
  final FilePickerResult? result;
  try {
    result = await (pick ?? () => FilePicker.platform.pickFiles())();
  } on PlatformException {
    return const BackupArchiveRejected(BackupArchiveRejection.pickerFailed);
  } on FileSystemException {
    return const BackupArchiveRejected(BackupArchiveRejection.unreadable);
  } catch (_) {
    return const BackupArchiveRejected(BackupArchiveRejection.pickerFailed);
  }

  if (result == null || result.files.isEmpty) return const BackupArchiveCancelled();
  // The picker is asked for one file. More than one is an unexpected result,
  // not something to guess about.
  if (result.files.length != 1) return const BackupArchiveRejected(BackupArchiveRejection.pickerFailed);
  final chosen = result.files.single;

  if (!chosen.name.toLowerCase().endsWith('.$backupFileExtension')) {
    return const BackupArchiveRejected(BackupArchiveRejection.wrongExtension);
  }
  // The picker already knows the size; this refuses a huge file before the
  // cached copy is allocated for reading.
  if (chosen.size > maxArchiveBytes) {
    return const BackupArchiveRejected(BackupArchiveRejection.tooLarge);
  }

  final inline = chosen.bytes;
  if (inline != null) {
    if (inline.length > maxArchiveBytes) {
      return const BackupArchiveRejected(BackupArchiveRejection.tooLarge);
    }
    return BackupArchiveSelected(inline);
  }
  if (kIsWeb) return const BackupArchiveRejected(BackupArchiveRejection.unreadable);

  final path = chosen.path;
  if (path == null) return const BackupArchiveRejected(BackupArchiveRejection.unreadable);

  final file = File(path);
  try {
    if (!await file.exists()) return const BackupArchiveRejected(BackupArchiveRejection.unreadable);
    // The cached copy may differ from the size the picker reported, so check
    // the file itself before reading it into memory.
    final length = await file.length();
    if (length > maxArchiveBytes) {
      return const BackupArchiveRejected(BackupArchiveRejection.tooLarge);
    }
    final bytes = await (readFile ?? (file) => file.readAsBytes())(file);
    if (bytes.length > maxArchiveBytes) {
      return const BackupArchiveRejected(BackupArchiveRejection.tooLarge);
    }
    return BackupArchiveSelected(bytes);
  } on FileSystemException {
    return const BackupArchiveRejected(BackupArchiveRejection.unreadable);
  } catch (_) {
    return const BackupArchiveRejected(BackupArchiveRejection.unreadable);
  }
}

/// Whether saving a backup file succeeded, was cancelled, or failed.
enum BackupArchiveSave { saved, cancelled, failed }

/// Hands the archive to the platform's save dialog and, on desktop, writes it.
///
/// Android and iOS write the bytes through the Storage Access Framework; a
/// non-null path means the file was written, and a null path means the user
/// cancelled. Desktop only chooses a path, so the file is written here.
Future<BackupArchiveSave> saveBackupArchive(
  Uint8List bytes, {
  Future<String?> Function(String fileName)? save,
  DateTime Function()? now,
  bool? desktop,
}) async {
  final time = (now ?? DateTime.now)();
  final name =
      'hiddify-lite-backup-${time.year.toString().padLeft(4, '0')}'
      '-${time.month.toString().padLeft(2, '0')}'
      '-${time.day.toString().padLeft(2, '0')}.$backupFileExtension';

  final String? path;
  try {
    path =
        await (save ??
            (fileName) => FilePicker.platform.saveFile(
              fileName: fileName,
              type: FileType.custom,
              allowedExtensions: const [backupFileExtension],
              bytes: bytes,
            ))(name);
  } on PlatformException {
    return BackupArchiveSave.failed;
  } on FileSystemException {
    return BackupArchiveSave.failed;
  } catch (_) {
    return BackupArchiveSave.failed;
  }

  if (path == null) return BackupArchiveSave.cancelled;
  if (!(desktop ?? PlatformUtils.isDesktop)) return BackupArchiveSave.saved;

  try {
    final file = File(path.toLowerCase().endsWith('.$backupFileExtension') ? path : '$path.$backupFileExtension');
    await file.parent.create(recursive: true);
    await file.writeAsBytes(bytes, flush: true);
    return BackupArchiveSave.saved;
  } on FileSystemException {
    return BackupArchiveSave.failed;
  } catch (_) {
    return BackupArchiveSave.failed;
  }
}
