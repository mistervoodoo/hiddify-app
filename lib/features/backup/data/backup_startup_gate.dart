import 'package:hiddify/features/backup/data/backup_service.dart';

/// Thrown when the database is requested before an interrupted restore has
/// been resolved. It is a programming error guard: bootstrap must show the
/// recovery screen and stop instead of opening data that may be half restored.
class BackupRecoveryIncompleteException implements Exception {
  const BackupRecoveryIncompleteException();

  @override
  String toString() => 'BackupRecoveryIncompleteException';
}

/// Orders startup recovery before the database and keeps the app fail-closed.
///
/// Recovery must finish before the app opens its database: an interrupted
/// restore can leave the rows, the config directory, and the preferences in
/// different generations. Only `none`, `rolledBack`, and `finished` prove a
/// consistent state; `failed` (or an exception) means the journal could not be
/// read or applied, so the normal app must not start.
class BackupStartupGate {
  BackupStartupGate({
    required Future<BackupRecoveryResult> Function() recover,
    required Future<void> Function() openDatabase,
    void Function(Object error, StackTrace stackTrace)? onError,
  }) : _recover = recover,
       _openDatabase = openDatabase,
       _onError = onError;

  final Future<BackupRecoveryResult> Function() _recover;
  final Future<void> Function() _openDatabase;
  final void Function(Object error, StackTrace stackTrace)? _onError;

  BackupRecoveryResult? _result;

  /// The result of the last recovery attempt, or null before the first one.
  BackupRecoveryResult? get result => _result;

  /// Whether the state is known to be consistent enough to open the database.
  bool get databaseAllowed => _result != null && _result != BackupRecoveryResult.failed;

  /// Runs recovery, or tries it again after the user fixed the cause. An
  /// exception is a failure; it is never a reason to continue.
  Future<BackupRecoveryResult> runRecovery() async {
    try {
      _result = await _recover();
    } catch (error, stackTrace) {
      _result = BackupRecoveryResult.failed;
      _onError?.call(error, stackTrace);
    }
    return _result!;
  }

  /// Opens the database only after a successful recovery. This guard stays in
  /// place even if a new call site forgets to check [databaseAllowed].
  Future<void> openDatabase() async {
    if (!databaseAllowed) throw const BackupRecoveryIncompleteException();
    await _openDatabase();
  }
}
