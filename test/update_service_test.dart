import 'dart:io';

import 'package:eam_platform/core/services/update_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Windows takes the setup, or the MSIX when installed from it', () {
    const zip = 'https://github.com/o/r/releases/download/v1.1.17%2B36/DME-CM-windows.zip';
    const base = 'https://github.com/o/r/releases/download/v1.1.17%2B36';
    expect(UpdateService.windowsDownload(zip, packaged: false), '$base/ClientManager-Setup.exe');
    expect(UpdateService.windowsDownload(zip, packaged: true), '$base/ClientManager.msix');
  });

  test('the update downloads with progress, and a cut-off download fails', () async {
    final bytes = List.generate(300000, (i) => i % 251);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((req) async {
      req.response.contentLength = bytes.length;
      req.response.add(bytes);
      await req.response.close();
    });
    // Promises 300000 bytes, sends 1000, hangs up.
    final cut = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    cut.listen((socket) async {
      socket.write('HTTP/1.1 200 OK\r\nContent-Length: ${bytes.length}\r\nConnection: close\r\n\r\n');
      socket.add(bytes.sublist(0, 1000));
      await socket.flush();
      await socket.close();
    });
    final dir = await Directory.systemTemp.createTemp('upd');
    final seen = <double>[];
    final f = await UpdateService.download(
      'http://127.0.0.1:${server.port}/ClientManager-Setup.exe',
      File('${dir.path}/s.exe'),
      seen.add,
    );
    expect(await f.readAsBytes(), bytes);
    expect(seen.last, 1.0);
    await expectLater(
      UpdateService.download('http://127.0.0.1:${cut.port}/x.exe', File('${dir.path}/c.exe'), (_) {}),
      throwsA(anything),
    );
    await server.close(force: true);
    await cut.close();
    await dir.delete(recursive: true);
  });
}
