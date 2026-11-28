import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hiddify/core/localization/translations.dart';
import 'package:hiddify/features/lite/model/lite_pin.dart';
import 'package:hiddify/features/lite/notifier/lite_access_notifier.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

enum LitePinMode {
  /// Asks for the saved PIN and opens the full interface.
  unlock,

  /// Chooses the first PIN of this install and opens the full interface.
  setup,

  /// Replaces the saved PIN, after checking the current one.
  change,
}

/// Asks for a PIN and returns whether the full interface may open.
Future<bool> showLitePinDialog(BuildContext context, {required LitePinMode mode}) async {
  final result = await showDialog<bool>(
    context: context,
    barrierDismissible: false,
    builder: (_) => LitePinDialog(mode: mode),
  );
  return result ?? false;
}

class LitePinDialog extends HookConsumerWidget {
  const LitePinDialog({super.key, required this.mode});

  final LitePinMode mode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final t = ref.watch(translationsProvider).requireValue;
    final text = t.lite.pin;
    final theme = Theme.of(context);
    final current = useTextEditingController();
    final pin = useTextEditingController();
    final confirm = useTextEditingController();
    final error = useState<String?>(null);
    final busy = useState(false);

    String? validate() {
      if (mode == LitePinMode.change && current.text.isEmpty) return text.wrong;
      if (pin.text.length < litePinMinLength) return text.tooShort;
      if (mode != LitePinMode.unlock && pin.text != confirm.text) return text.mismatch;
      return null;
    }

    Future<void> submit() async {
      if (busy.value) return;
      final problem = validate();
      if (problem != null) {
        error.value = problem;
        return;
      }
      busy.value = true;
      error.value = null;
      final access = ref.read(liteAccessProvider.notifier);
      final ok = switch (mode) {
        LitePinMode.unlock => await access.unlock(pin.text),
        LitePinMode.setup => await (() async {
          await access.setPin(pin.text);
          return true;
        })(),
        LitePinMode.change => await access.changePin(current: current.text, next: pin.text),
      };
      busy.value = false;
      if (!context.mounted) return;
      if (!ok) {
        error.value = text.wrong;
        return;
      }
      Navigator.of(context).pop(true);
    }

    final title = switch (mode) {
      LitePinMode.unlock => text.unlockTitle,
      LitePinMode.setup => text.setupTitle,
      LitePinMode.change => text.changeTitle,
    };
    final message = switch (mode) {
      LitePinMode.unlock => text.unlockMessage,
      LitePinMode.setup => text.setupMessage,
      LitePinMode.change => text.changeMessage,
    };
    final action = switch (mode) {
      LitePinMode.unlock => text.unlock,
      LitePinMode.setup => text.set,
      LitePinMode.change => text.save,
    };

    Widget field(String label, TextEditingController controller, {bool autofocus = false}) => TextField(
      controller: controller,
      autofocus: autofocus,
      enabled: !busy.value,
      obscureText: true,
      keyboardType: TextInputType.number,
      inputFormatters: [FilteringTextInputFormatter.digitsOnly],
      maxLength: 12,
      buildCounter: (_, {required currentLength, required isFocused, maxLength}) => null,
      decoration: InputDecoration(labelText: label, border: const OutlineInputBorder()),
      onSubmitted: (_) => submit(),
    );

    return AlertDialog(
      icon: Icon(mode == LitePinMode.unlock ? Icons.lock_open_rounded : Icons.pin_rounded),
      title: Text(title),
      content: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 360),
        child: SingleChildScrollView(
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(message, style: theme.textTheme.bodyMedium?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
              const Gap(16),
              if (mode == LitePinMode.change) ...[
                field(text.currentPin, current, autofocus: true),
                const Gap(12),
              ],
              field(text.newPin, pin, autofocus: mode != LitePinMode.change),
              if (mode != LitePinMode.unlock) ...[
                const Gap(12),
                field(text.confirmPin, confirm),
              ],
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
              : Text(action),
        ),
      ],
    );
  }
}
