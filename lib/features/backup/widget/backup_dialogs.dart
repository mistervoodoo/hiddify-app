import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/core/notification/in_app_notification_controller.dart';
import 'package:hiddify/features/backup/data/backup_file_picker.dart';
import 'package:hiddify/features/backup/data/backup_providers.dart';
import 'package:hiddify/features/backup/data/backup_service.dart';
import 'package:hiddify/features/backup/model/backup_archive.dart';
import 'package:hiddify/features/lite/notifier/lite_access_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Creates a `.hlb` file and hands it to the platform's save dialog. The
/// password is used once, in memory, and is never written down.
Future<void> startBackup(BuildContext context, WidgetRef ref) async {
  final t = ref.read(translationsProvider).requireValue;
  final saved = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => const _CreateBackupDialog(),
  );
  if (saved == true && context.mounted) {
    ref.read(inAppNotificationControllerProvider).showSuccessToast(t.lite.backup.created);
  }
}

/// Chooses a file, validates it in memory, confirms the replacement, and only
/// then runs the transactional restore.
Future<void> startRestore(BuildContext context, WidgetRef ref) async {
  final t = ref.read(translationsProvider).requireValue;

  final picked = await pickBackupArchive();
  if (!context.mounted) return;
  final Uint8List bytes;
  switch (picked) {
    case BackupArchiveCancelled():
      return;
    case BackupArchiveRejected(:final reason):
      ref.read(inAppNotificationControllerProvider).showErrorToast(_pickMessage(t, reason));
      return;
    case BackupArchiveSelected(bytes: final selected):
      bytes = selected;
  }

  final manifest = await showDialog<BackupManifest>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _OpenBackupDialog(archive: bytes),
  );
  if (manifest == null || !context.mounted) return;

  if (manifest.pin != null) {
    final confirmed = await showDialog<bool>(
      context: context,
      barrierDismissible: false,
      builder: (_) => _BackupPinDialog(manifest: manifest),
    );
    if (confirmed != true || !context.mounted) return;
  }

  final outcome = await showDialog<RestoreOutcome>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _ReplaceEverythingDialog(manifest: manifest),
  );
  if (outcome == null || !context.mounted) return;

  final done = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => _RestoredDialog(outcome: outcome),
  );
  if (done != true || !context.mounted) return;

  // Restoring the PIN relocks the full interface, and the restored settings
  // are now the source of truth for every cached provider.
  ref.invalidate(liteAccessProvider);
  final router = GoRouter.of(context);
  Navigator.of(context).popUntil((route) => route.isFirst);
  router.go('/lite');

  ref.read(inAppNotificationControllerProvider).showSuccessToast(t.lite.backup.restoredTitle);
}

String _pickMessage(Translations t, BackupArchiveRejection reason) {
  final text = t.lite.backup;
  return switch (reason) {
    BackupArchiveRejection.wrongExtension => text.wrongFile,
    BackupArchiveRejection.tooLarge => text.fileTooLarge,
    BackupArchiveRejection.unreadable => text.fileUnreadable,
    BackupArchiveRejection.pickerFailed => text.pickerFailed,
  };
}

String _message(Translations t, Object error) {
  final text = t.lite.backup;
  return switch (error) {
    BackupWrongPasswordException() => text.wrongPassword,
    BackupUnsupportedVersionException() => text.unsupported,
    BackupTooLargeException() => text.payloadTooLarge,
    BackupDamagedException() => text.damaged,
    BackupInvalidStructureException() => text.invalid,
    BackupRollbackFailedException() => text.rollbackFailed,
    BackupException() => text.restoreFailed,
    _ => text.restoreFailed,
  };
}

class _CreateBackupDialog extends HookConsumerWidget {
  const _CreateBackupDialog();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite.backup;
    final theme = Theme.of(context);
    final password = useTextEditingController();
    final confirm = useTextEditingController();
    final error = useState<String?>(null);
    final busy = useState(false);

    Future<void> submit() async {
      if (busy.value) return;
      if (password.text.length < backupMinPasswordLength) {
        error.value = text.tooShort;
        return;
      }
      if (password.text != confirm.text) {
        error.value = text.mismatch;
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        final bytes = await ref.read(backupServiceProvider).createArchive(password: password.text);
        final saved = await saveBackupArchive(bytes);
        if (!context.mounted) return;
        switch (saved) {
          case BackupArchiveSave.saved:
            Navigator.of(context).pop(true);
          case BackupArchiveSave.cancelled:
            busy.value = false;
          case BackupArchiveSave.failed:
            error.value = text.saveFailed;
            busy.value = false;
        }
      } on BackupException catch (e) {
        if (context.mounted) {
          error.value = _message(t, e);
          busy.value = false;
        }
      } catch (_) {
        if (context.mounted) {
          error.value = text.createFailed;
          busy.value = false;
        }
      }
    }

    Widget field(String label, TextEditingController controller, {bool autofocus = false}) => TextField(
      controller: controller,
      autofocus: autofocus,
      enabled: !busy.value,
      obscureText: true,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      onSubmitted: (_) => submit(),
    );

    return AlertDialog(
      icon: const Icon(Icons.backup_rounded),
      title: Text(text.createTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text.createMessage,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const Gap(16),
              field(text.password, password, autofocus: true),
              const Gap(12),
              field(text.confirmPassword, confirm),
              if (error.value case final problem?) ...[
                const Gap(12),
                Text(problem, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy.value ? null : () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: busy.value ? null : submit,
          child: busy.value
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(text.create),
        ),
      ],
    );
  }
}

class _OpenBackupDialog extends HookConsumerWidget {
  const _OpenBackupDialog({required this.archive});

  final Uint8List archive;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite.backup;
    final theme = Theme.of(context);
    final password = useTextEditingController();
    final error = useState<String?>(null);
    final busy = useState(false);

    Future<void> submit() async {
      if (busy.value) return;
      if (password.text.length < backupMinPasswordLength) {
        error.value = text.tooShort;
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        final manifest = await ref.read(backupServiceProvider).inspect(archive: archive, password: password.text);
        if (!context.mounted) return;
        Navigator.of(context).pop(manifest);
      } on BackupException catch (e) {
        if (context.mounted) {
          error.value = _message(t, e);
          busy.value = false;
        }
      } catch (_) {
        if (context.mounted) {
          error.value = text.invalid;
          busy.value = false;
        }
      }
    }

    return AlertDialog(
      icon: const Icon(Icons.lock_open_rounded),
      title: Text(text.enterPasswordTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text.enterPasswordMessage,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const Gap(16),
              TextField(
                controller: password,
                autofocus: true,
                enabled: !busy.value,
                obscureText: true,
                decoration: InputDecoration(labelText: text.password, border: const OutlineInputBorder()),
                onSubmitted: (_) => submit(),
              ),
              if (error.value case final problem?) ...[
                const Gap(12),
                Text(problem, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy.value ? null : () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: busy.value ? null : submit,
          child: busy.value
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(text.unlock),
        ),
      ],
    );
  }
}

class _BackupPinDialog extends HookConsumerWidget {
  const _BackupPinDialog({required this.manifest});

  final BackupManifest manifest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite.backup;
    final theme = Theme.of(context);
    final pin = useTextEditingController();
    final error = useState<String?>(null);
    final busy = useState(false);

    Future<void> submit() async {
      if (busy.value) return;
      if (pin.text.length < 4) {
        error.value = text.pinWrong;
        return;
      }
      busy.value = true;
      error.value = null;
      try {
        final ok = await ref.read(backupServiceProvider).confirmPin(manifest, pin.text);
        if (!context.mounted) return;
        if (!ok) {
          error.value = text.pinWrong;
          busy.value = false;
          return;
        }
        Navigator.of(context).pop(true);
      } catch (_) {
        if (context.mounted) {
          error.value = text.pinWrong;
          busy.value = false;
        }
      }
    }

    return AlertDialog(
      icon: const Icon(Icons.pin_rounded),
      title: Text(text.pinTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text.pinMessage,
                style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
              const Gap(16),
              TextField(
                controller: pin,
                autofocus: true,
                enabled: !busy.value,
                obscureText: true,
                keyboardType: TextInputType.number,
                decoration: InputDecoration(labelText: t.lite.pin.unlockTitle, border: const OutlineInputBorder()),
                onSubmitted: (_) => submit(),
              ),
              if (error.value case final problem?) ...[
                const Gap(12),
                Text(problem, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy.value ? null : () => Navigator.of(context).pop(false),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          onPressed: busy.value ? null : submit,
          child: busy.value
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(text.confirm),
        ),
      ],
    );
  }
}

class _ReplaceEverythingDialog extends HookConsumerWidget {
  const _ReplaceEverythingDialog({required this.manifest});

  final BackupManifest manifest;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite.backup;
    final theme = Theme.of(context);
    final busy = useState(false);
    final error = useState<String?>(null);

    Future<void> submit() async {
      if (busy.value) return;
      busy.value = true;
      error.value = null;
      try {
        final outcome = await ref.read(backupServiceProvider).restore(manifest);
        if (!context.mounted) return;
        Navigator.of(context).pop(outcome);
      } on BackupException catch (e) {
        if (context.mounted) {
          error.value = _message(t, e);
          busy.value = false;
        }
      } catch (_) {
        if (context.mounted) {
          error.value = text.restoreFailed;
          busy.value = false;
        }
      }
    }

    return AlertDialog(
      icon: Icon(Icons.warning_amber_rounded, color: theme.colorScheme.error),
      title: Text(text.replaceTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 420),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                text.summary(connections: manifest.profiles.length, settings: manifest.preferences.length),
                style: theme.textTheme.bodyMedium,
              ),
              const Gap(12),
              Text(text.replaceMessage, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.error)),
              if (error.value case final problem?) ...[
                const Gap(12),
                Text(problem, style: TextStyle(color: theme.colorScheme.error)),
              ],
            ],
          ),
        ),
      ),
      actions: [
        TextButton(
          onPressed: busy.value ? null : () => Navigator.of(context).pop(),
          child: Text(MaterialLocalizations.of(context).cancelButtonLabel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: theme.colorScheme.error),
          onPressed: busy.value ? null : submit,
          child: busy.value
              ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
              : Text(text.replace),
        ),
      ],
    );
  }
}

class _RestoredDialog extends ConsumerWidget {
  const _RestoredDialog({required this.outcome});

  final RestoreOutcome outcome;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite.backup;
    final theme = Theme.of(context);
    return AlertDialog(
      icon: Icon(Icons.check_circle_rounded, color: theme.colorScheme.primary),
      title: Text(text.restoredTitle),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 380),
        child: Text(
          text.restoredMessage,
          style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant),
        ),
      ),
      actions: [FilledButton(onPressed: () => Navigator.of(context).pop(true), child: Text(text.done))],
    );
  }
}
