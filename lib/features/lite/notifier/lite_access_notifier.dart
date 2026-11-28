import 'package:hiddify/core/preferences/preferences_provider.dart';
import 'package:hiddify/features/lite/data/lite_pin_store.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'lite_access_notifier.g.dart';

/// Whether the full interface is open for this run of the app.
///
/// Unlocking lasts until the app is closed: a restart starts on the Lite screen again, even with
/// a PIN saved. The PIN is per install and lives only as a salted hash (see [LitePinStore]).
class LiteAccessState {
  const LiteAccessState({required this.pinSet, required this.unlocked});

  /// A PIN was chosen on this install, so the full interface asks for it.
  final bool pinSet;

  /// The PIN was entered in this run, so the full interface is reachable.
  final bool unlocked;

  LiteAccessState copyWith({bool? pinSet, bool? unlocked}) =>
      LiteAccessState(pinSet: pinSet ?? this.pinSet, unlocked: unlocked ?? this.unlocked);

  @override
  bool operator ==(Object other) =>
      other is LiteAccessState && other.pinSet == pinSet && other.unlocked == unlocked;

  @override
  int get hashCode => Object.hash(pinSet, unlocked);
}

@Riverpod(keepAlive: true)
class LiteAccess extends _$LiteAccess {
  LitePinStore get _store => LitePinStore(ref.read(sharedPreferencesProvider).requireValue);

  @override
  LiteAccessState build() => LiteAccessState(pinSet: _store.isPinSet, unlocked: false);

  /// Chooses the PIN of this install and opens the full interface: choosing it is the same act
  /// as entering it.
  Future<void> setPin(String pin) async {
    await _store.setPin(pin);
    state = const LiteAccessState(pinSet: true, unlocked: true);
  }

  Future<bool> unlock(String pin) async {
    if (!await _store.verifyPin(pin)) return false;
    state = const LiteAccessState(pinSet: true, unlocked: true);
    return true;
  }

  /// Replaces the PIN, after checking the current one.
  Future<bool> changePin({required String current, required String next}) async {
    if (!await _store.verifyPin(current)) return false;
    await _store.setPin(next);
    state = state.copyWith(pinSet: true);
    return true;
  }

  void lock() => state = state.copyWith(unlocked: false);
}

/// While the full interface is locked, only the Lite screen (and the intro) may be shown. Every
/// other route, including a deep link, is sent to `/lite`.
bool liteRouteAllowed(String location, {required bool unlocked}) =>
    unlocked || location == '/lite' || location == '/intro';
