// lib/shared/widgets/live_pdf_preview.dart
//
// The PDF of a form that is still being typed (challans, bills): beside the
// form on wide screens, on its own page on phones.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../../core/theme/app_theme.dart';
import '../../core/utils/error_formatter.dart';

class LivePdfPreview extends StatefulWidget {
  const LivePdfPreview({super.key, required this.snapshot, required this.build});

  /// What is typed right now, JSON-encodable; the PDF is redrawn when it changes.
  final Object? Function() snapshot;

  /// Draws the PDF of what is typed right now.
  final Future<Uint8List> Function() build;

  @override
  State<LivePdfPreview> createState() => _LivePdfPreviewState();
}

class _LivePdfPreviewState extends State<LivePdfPreview> {
  final _viewer = PdfViewerController();
  Timer? _timer;
  Uint8List? _pdf;
  String? _error;
  String? _shown;
  String? _seen;
  bool _drawing = false;

  // Where the reader was, put back after each redraw.
  Offset _offset = Offset.zero;
  double _zoom = 1;

  @override
  void initState() {
    super.initState();
    // shortcut: compares the draft twice a second instead of listening to every field; add listeners if forms get huge.
    _timer = Timer.periodic(const Duration(milliseconds: 500), (_) => _check());
    _check(wait: false);
  }

  @override
  void dispose() {
    _timer?.cancel();
    _viewer.dispose();
    super.dispose();
  }

  /// Redraws once the draft has changed and then stayed still for a tick.
  Future<void> _check({bool wait = true}) async {
    if (_drawing) return;
    final now = jsonEncode(widget.snapshot());
    final still = now == _seen;
    _seen = now;
    if (now == _shown || (wait && !still)) return;

    _drawing = true;
    try {
      final pdf = await widget.build();
      if (!mounted) return;
      setState(() {
        if (_pdf != null) {
          _offset = _viewer.scrollOffset;
          _zoom = _viewer.zoomLevel;
        }
        _pdf = pdf;
        _error = null;
      });
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    } finally {
      _shown = now;
      _drawing = false;
    }
  }

  @override
  Widget build(BuildContext context) {
    final pdf = _pdf;
    if (_error != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(AppSpacing.md),
          child: Text('Could not draw the preview: $_error', textAlign: TextAlign.center),
        ),
      );
    }
    if (pdf == null) return const Center(child: CircularProgressIndicator());
    // ExcludeFocus: the viewer must not take the cursor out of the form.
    return ExcludeFocus(
      child: SfPdfViewer.memory(
        pdf,
        controller: _viewer,
        enableTextSelection: false,
        canShowScrollHead: false,
        onDocumentLoaded: (_) {
          _viewer.zoomLevel = _zoom;
          _viewer.jumpTo(xOffset: _offset.dx, yOffset: _offset.dy);
        },
      ),
    );
  }
}
