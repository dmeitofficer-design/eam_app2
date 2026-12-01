// lib/core/cache/offline_cache.dart
//
// One cache under every read: tabs reuse what is already in memory, and each
// successful fetch is also saved on the device so the app opens offline with
// whatever was last seen.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class OfflineCache {
  OfflineCache._();

  static const _prefix = 'oc:';
  static const _syncKey = 'oc@sync';
  static SharedPreferences? _prefs;
  static final _memory = <String, Object?>{};

  /// False once a request fails for lack of network; true on the next success.
  static final online = ValueNotifier<bool>(true);

  /// When data last came from the server (survives restarts).
  static DateTime? get lastSync {
    final ms = _prefs?.getInt(_syncKey);
    return ms == null ? null : DateTime.fromMillisecondsSinceEpoch(ms);
  }

  static Future<void> init() async {
    try {
      _prefs = await SharedPreferences.getInstance();
    } catch (e) {
      debugPrint('Offline cache unavailable: $e'); // still works in memory
    }
  }

  /// Runs [fetch] and returns its JSON (a Supabase list or map). With
  /// [refresh] false a copy already in memory is returned without a request.
  /// Offline, the copy saved on the device is returned instead.
  static Future<dynamic> get(
    String key,
    Future<Object?> Function() fetch, {
    bool refresh = true,
  }) async {
    if (!refresh && _memory.containsKey(key)) return _memory[key];
    try {
      final value = await fetch();
      _memory[key] = value;
      _markOnline();
      unawaited(_save(key, value));
      return value;
    } catch (e) {
      if (!isOffline(e)) rethrow;
      online.value = false;
      if (_memory.containsKey(key)) return _memory[key];
      final saved = _prefs?.getString('$_prefix$key');
      if (saved == null) rethrow;
      return _memory[key] = jsonDecode(saved);
    }
  }

  /// Drops memory copies whose key starts with [prefix], so the next read
  /// goes to the server (after a change was saved, say).
  static void invalidate(String prefix) =>
      _memory.removeWhere((k, _) => k.startsWith(prefix));

  /// Forgets everything, on this device too (on logout).
  static Future<void> clear() async {
    _memory.clear();
    final prefs = _prefs;
    if (prefs == null) return;
    for (final k in prefs.getKeys().where((k) => k.startsWith('oc'))) {
      await prefs.remove(k);
    }
  }

  static void _markOnline() {
    online.value = true;
    _prefs?.setInt(_syncKey, DateTime.now().millisecondsSinceEpoch);
  }

  static Future<void> _save(String key, Object? value) async {
    try {
      await _prefs?.setString('$_prefix$key', jsonEncode(value));
    } catch (e) {
      debugPrint('Could not save $key offline: $e');
    }
  }

  /// True when [e] means the server could not be reached at all.
  static bool isOffline(Object e) {
    if (e is SocketException ||
        e is TimeoutException ||
        e is http.ClientException ||
        e is AuthRetryableFetchException) {
      return true;
    }
    final s = e.toString().toLowerCase();
    return s.contains('socketexception') ||
        s.contains('clientexception') ||
        s.contains('failed host lookup') ||
        s.contains('network is unreachable') ||
        s.contains('connection refused') ||
        s.contains('connection timed out') ||
        s.contains('failed to fetch');
  }
}
