import 'package:eam_platform/core/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows update script unpacks over the app folder and reopens it', () {
    final s = UpdateService.windowsUpdateScript(
      url: 'https://x/v1.1.13%2B32/DME-CM-windows.zip',
      dir: r"C:\Users\O'Neil\DME CM",
      exe: r"C:\Users\O'Neil\DME CM\eam_platform.exe",
      pid: 4242,
    );
    expect(s, contains("-Uri 'https://x/v1.1.13%2B32/DME-CM-windows.zip'"));
    expect(s, contains('Wait-Process -Id 4242'));
    // A quote in the path is doubled, so PowerShell reads it as one string.
    expect(s, contains(r"-DestinationPath 'C:\Users\O''Neil\DME CM' -Force"));
    expect(s, contains(r"Start-Process -FilePath 'C:\Users\O''Neil\DME CM\eam_platform.exe'"));
    expect(s, contains(r'$zip = Join-Path $env:TEMP'));
  });

  test('the MSIX-installed app downloads the MSIX from the same release', () {
    const zip = 'https://github.com/o/r/releases/download/v1.1.15%2B34/DME-CM-windows.zip';
    expect(UpdateService.windowsDownload(zip, packaged: true),
        'https://github.com/o/r/releases/download/v1.1.15%2B34/ClientManager.msix');
    expect(UpdateService.windowsDownload(zip, packaged: false), zip);
  });
}
