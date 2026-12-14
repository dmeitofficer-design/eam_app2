import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:supabase_flutter/supabase_flutter.dart';
import 'package:url_launcher/url_launcher.dart';

class AppUpdateInfo {
  final bool hasUpdate;
  final bool isMandatory;
  final String latestVersion;
  final String downloadUrl;
  final String? releaseNotes;

  AppUpdateInfo({
    required this.hasUpdate,
    required this.isMandatory,
    required this.latestVersion,
    required this.downloadUrl,
    this.releaseNotes,
  });
}

class UpdateService {
  final SupabaseClient _client = Supabase.instance.client;

  Future<AppUpdateInfo?> checkForUpdates() async {
    try {
      // 1. Detect target platform
      final platform = defaultTargetPlatform.name.toLowerCase(); // 'windows', 'android', etc.
      debugPrint('🔍 [UPDATE CHECK] Detected Platform: "$platform"');

      // 2. Fetch local package info
      final packageInfo = await PackageInfo.fromPlatform();
      debugPrint('🔍 [UPDATE CHECK] Local Version: "${packageInfo.version}" | Raw Build Number: "${packageInfo.buildNumber}"');

      // 3. Parse local build number safely (Windows desktop often returns empty string or "1.0.0.0")
      int localBuildNumber = int.tryParse(packageInfo.buildNumber.replaceAll(RegExp(r'\D'), '')) ?? 0;
      if (localBuildNumber == 0) {
        // Fallback: Use last number of version string (e.g., "1.0.1" -> 1)
        final parts = packageInfo.version.split('.');
        localBuildNumber = int.tryParse(parts.last) ?? 0;
      }
      debugPrint('🔍 [UPDATE CHECK] Parsed Local Build Number: $localBuildNumber');

      // 4. Query Supabase
      final response = await _client
          .from('app_versions')
          .select()
          .eq('platform', platform)
          .order('build_number', ascending: false)
          .limit(1)
          .maybeSingle();

      debugPrint('🔍 [UPDATE CHECK] Supabase Query Result: $response');

      if (response == null) {
        debugPrint('⚠️ [UPDATE CHECK] No record found in Supabase for platform "$platform".');
        return null;
      }

      final latestBuildNumber = response['build_number'] as int;
      debugPrint('🔍 [UPDATE CHECK] Supabase Build Number: $latestBuildNumber vs Local: $localBuildNumber');

      if (latestBuildNumber > localBuildNumber) {
        debugPrint('🚀 [UPDATE CHECK] Update found!');
        return AppUpdateInfo(
          hasUpdate: true,
          isMandatory: response['is_mandatory'] ?? false,
          latestVersion: response['latest_version'] as String,
          downloadUrl: windowsDownload(response['download_url'] as String, packaged: isMsix),
          releaseNotes: response['release_notes'] as String?,
        );
      } else {
        debugPrint('✅ [UPDATE CHECK] App is up to date.');
      }
    } catch (e, stackTrace) {
      debugPrint('❌ [UPDATE CHECK ERROR]: $e');
      debugPrint(stackTrace.toString());
    }
    return null;
  }

  /// Installed from the MSIX (lives under WindowsApps, read-only).
  static bool get isMsix =>
      !kIsWeb && Platform.isWindows && Platform.resolvedExecutable.toLowerCase().contains(r'\windowsapps\');

  /// The release's `download_url` is the zip (older installs unpack it);
  /// this app takes the MSIX or the setup from the same release instead.
  @visibleForTesting
  static String windowsDownload(String url, {required bool packaged}) =>
      url.replaceFirst(RegExp(r'[^/]+\.zip$'), packaged ? 'ClientManager.msix' : 'ClientManager-Setup.exe');

  /// The setup's silent switches (see windows/installer/client_manager.iss):
  /// it closes this app, installs over it and starts the new version.
  static const silentSetup = ['/VERYSILENT', '/SUPPRESSMSGBOXES', '/NORESTART', '/CLOSEAPPLICATIONS'];

  /// Windows: downloads [url] here, with [onProgress] 0-1. A setup runs
  /// silently and this app exits; an MSIX opens in Windows' App Installer,
  /// which updates the installed package.
  static Future<void> installWindowsUpdate(String url, void Function(double) onProgress) async {
    final file = await download(
      url,
      File('${Directory.systemTemp.path}${Platform.pathSeparator}${Uri.parse(url).pathSegments.last}'),
      onProgress,
    );
    if (isMsix) {
      if (!await launchUrl(Uri.file(file.path))) throw Exception('App Installer did not open');
      return;
    }
    await Process.start(file.path, silentSetup, mode: ProcessStartMode.detached);
    exit(0);
  }

  /// Streams [url] into [target]; a cut-off download fails instead of
  /// leaving a broken installer.
  // shortcut: no checksum (HTTPS from GitHub only); add a SHA-256 in app_versions if files come from elsewhere.
  @visibleForTesting
  static Future<File> download(String url, File target, void Function(double) onProgress) async {
    final client = http.Client();
    try {
      final res = await client.send(http.Request('GET', Uri.parse(url)));
      if (res.statusCode != 200) throw HttpException('Download failed (HTTP ${res.statusCode})');
      final total = res.contentLength ?? 0;
      var got = 0;
      final sink = target.openWrite();
      try {
        await for (final chunk in res.stream) {
          sink.add(chunk);
          got += chunk.length;
          if (total > 0) onProgress(got / total);
        }
      } finally {
        await sink.close();
      }
      if (total > 0 && got != total) throw const HttpException('The download was cut off; try again.');
      return target;
    } finally {
      client.close();
    }
  }

  static Future<void> launchUpdateUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}