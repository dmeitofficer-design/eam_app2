import 'dart:io';

import 'package:flutter/foundation.dart';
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

  /// The MSIX sits beside the zip in the same release; the installed app
  /// takes it so Windows' installer updates the one copy.
  @visibleForTesting
  static String windowsDownload(String url, {required bool packaged}) =>
      packaged ? url.replaceFirst(RegExp(r'[^/]+\.zip$'), 'ClientManager.msix') : url;

  /// Windows: a PowerShell window downloads the zip, waits for this app to
  /// close, unpacks it over this app's own folder and starts it again, so
  /// each update replaces the old copy instead of leaving another folder.
  /// False when the folder can't be written (e.g. Program Files): the caller
  /// falls back to the browser download.
  static Future<bool> installWindowsUpdate(String url) async {
    final exe = Platform.resolvedExecutable;
    final dir = File(exe).parent.path;
    try {
      final probe = File('$dir${Platform.pathSeparator}.update_probe');
      await probe.writeAsString('x');
      await probe.delete();
    } catch (_) {
      return false;
    }
    final script = File('${Directory.systemTemp.path}${Platform.pathSeparator}dme-cm-update.ps1');
    await script.writeAsString(windowsUpdateScript(url: url, dir: dir, exe: exe, pid: pid));
    await Process.start(
      'powershell.exe',
      ['-NoProfile', '-ExecutionPolicy', 'Bypass', '-File', script.path],
      mode: ProcessStartMode.detached,
    );
    exit(0);
  }

  @visibleForTesting
  static String windowsUpdateScript({required String url, required String dir, required String exe, required int pid}) {
    String q(String s) => "'${s.replaceAll("'", "''")}'";
    return '''
\$ErrorActionPreference = 'Stop'
\$Host.UI.RawUI.WindowTitle = 'Updating Client Manager'
\$zip = Join-Path \$env:TEMP 'dme-cm-update.zip'
try {
  Write-Host 'Downloading the update...'
  [Net.ServicePointManager]::SecurityProtocol = [Net.SecurityProtocolType]::Tls12
  Invoke-WebRequest -Uri ${q(url)} -OutFile \$zip -UseBasicParsing
  Wait-Process -Id $pid -Timeout 60 -ErrorAction SilentlyContinue
  Write-Host 'Installing...'
  Expand-Archive -Path \$zip -DestinationPath ${q(dir)} -Force
  Remove-Item \$zip -ErrorAction SilentlyContinue
  Start-Process -FilePath ${q(exe)}
} catch {
  Write-Host "Update failed: \$_" -ForegroundColor Red
  Write-Host 'Your current version was kept. Open the app and try again.'
  Read-Host 'Press Enter to close'
  Start-Process -FilePath ${q(exe)}
}
''';
  }

  static Future<void> launchUpdateUrl(String url) async {
    final uri = Uri.parse(url);
    if (await canLaunchUrl(uri)) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }
}