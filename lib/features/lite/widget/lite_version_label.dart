import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hiddify/core/app_info/app_info_provider.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/lite/notifier/lite_access_notifier.dart';
import 'package:hiddify/features/lite/widget/lite_pin_dialog.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Runs [onUnlocked] after seven quick taps, the way the full interface is reached from Lite.
/// A pause of more than a second and a half starts the count again, so normal taps do nothing.
class SevenTapUnlock extends HookWidget {
  const SevenTapUnlock({super.key, required this.onUnlocked, required this.child, this.now});

  final Future<void> Function() onUnlocked;
  final Widget child;

  /// The clock the taps are counted with; the system clock unless a test passes its own.
  final DateTime Function()? now;

  static const tapsNeeded = 7;
  static const resetAfter = Duration(milliseconds: 1500);

  @override
  Widget build(BuildContext context) {
    final taps = useRef(0);
    final last = useRef<DateTime?>(null);

    Future<void> tap() async {
      final at = now?.call() ?? DateTime.now();
      if (last.value == null || at.difference(last.value!) > resetAfter) taps.value = 0;
      last.value = at;
      taps.value++;
      if (taps.value < tapsNeeded) return;
      taps.value = 0;
      await onUnlocked();
    }

    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: tap,
      child: child,
    );
  }
}

/// The version at the bottom of the Lite screen. Seven taps ask for the PIN that opens the full
/// interface; a saved PIN is entered, the first time one is chosen.
class LiteVersionLabel extends ConsumerWidget {
  const LiteVersionLabel({super.key});

  Future<void> _unlock(BuildContext context, WidgetRef ref) async {
    final access = ref.read(liteAccessProvider);
    if (access.unlocked) {
      context.go('/home');
      return;
    }
    final mode = access.pinSet ? LitePinMode.unlock : LitePinMode.setup;
    final opened = await showLitePinDialog(context, mode: mode);
    if (!opened || !context.mounted) return;
    context.go('/home');
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final theme = Theme.of(context);
    final version = ref.watch(appInfoProvider).requireValue.presentVersion;

    return SevenTapUnlock(
      onUnlocked: () => _unlock(context, ref),
      child: Semantics(
        label: t.lite.lockedHint,
        button: true,
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 8),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (version.isNotEmpty) ...[
                Container(
                  decoration: BoxDecoration(
                    color: theme.colorScheme.secondaryContainer,
                    borderRadius: BorderRadius.circular(4),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 1),
                  child: Text(
                    version,
                    textDirection: TextDirection.ltr,
                    style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSecondaryContainer),
                  ),
                ),
              ],
              if (version.isNotEmpty) const Gap(6),
              Text(
                t.lite.title,
                style: theme.textTheme.bodySmall?.copyWith(color: theme.colorScheme.onSurfaceVariant),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
