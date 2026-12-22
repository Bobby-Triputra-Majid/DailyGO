import 'package:flutter/foundation.dart';
import 'package:local_auth/local_auth.dart';
import 'package:local_auth_android/local_auth_android.dart';
import '../data/hive_boxes.dart';

/// Optional app lock, opened with the phone's own fingerprint or
/// PIN/pattern — so there's no separate PIN to store or forget.
class LockProvider extends ChangeNotifier {
  static const String _key = 'appLock';

  /// Leaving the app for less than this doesn't lock it, so sharing a
  /// backup or picking an image doesn't ask again on the way back.
  static const Duration grace = Duration(minutes: 1);

  final Future<bool> Function() _isSupported;
  final Future<bool> Function() _authenticate;

  LockProvider({Future<bool> Function()? isSupported, Future<bool> Function()? authenticate})
      : _isSupported = isSupported ?? LocalAuthentication().isDeviceSupported,
        _authenticate = authenticate ??
            (() => LocalAuthentication().authenticate(
                  localizedReason: 'Sidik jari atau PIN HP',
                  authMessages: const [
                    AndroidAuthMessages(signInTitle: 'Buka DailyGO', signInHint: '', cancelButton: 'Batal'),
                  ],
                  persistAcrossBackgrounding: true,
                ));

  bool _locked = false;
  bool _busy = false;
  bool _asking = false;
  int _failures = 0;
  DateTime? _leftAt;

  bool get enabled => HiveBoxes.settings.get(_key, defaultValue: false) as bool;
  bool get locked => _locked;

  /// True while the lock screen waits for the fingerprint or PIN.
  bool get asking => _asking;

  /// How many attempts to open the lock screen failed or were cancelled.
  int get failures => _failures;

  Future<bool> _ask() async {
    if (_busy) return false;
    _busy = true;
    try {
      return await _authenticate();
    } catch (_) {
      return false; // cancelled, too many attempts, ...
    } finally {
      _busy = false;
      // The prompt itself can send the app to the background.
      _leftAt = null;
    }
  }

  /// Turns the lock on or off, after confirming it's really the owner.
  /// Returns a message when it couldn't be changed, or null.
  Future<String?> setEnabled(bool value) async {
    if (!await _isSupported()) return 'Aktifkan kunci layar HP dulu';
    if (!await _ask()) return 'Verifikasi gagal';
    await HiveBoxes.settings.put(_key, value);
    notifyListeners();
    return null;
  }

  void lockIfEnabled() {
    if (!enabled || _locked) return;
    _locked = true;
    notifyListeners();
  }

  Future<void> unlock() async {
    if (!_locked || _asking) return;
    _asking = true;
    notifyListeners();
    // The phone's screen lock was removed (which itself needs the PIN), so
    // there's nothing left to ask for — don't shut the owner out.
    final opened = !await _supportedOrUnknown() || await _ask();
    _asking = false;
    if (opened) {
      _locked = false;
    } else {
      _failures++;
    }
    notifyListeners();
  }

  Future<bool> _supportedOrUnknown() async {
    try {
      return await _isSupported();
    } catch (_) {
      return true;
    }
  }

  void onLeave(DateTime now) {
    if (!_busy) _leftAt ??= now;
  }

  void onReturn(DateTime now) {
    final left = _leftAt;
    _leftAt = null;
    if (left != null && now.difference(left) >= grace) lockIfEnabled();
  }
}
