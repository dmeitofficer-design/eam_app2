// lib/features/challans/presentation/widgets/challan_preview.dart
//
// The PDF of a challan that is still being typed: beside the form on wide
// screens, on its own page on phones.

import 'dart:async';
import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:syncfusion_flutter_pdfviewer/pdfviewer.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../data/challan_pdf.dart';
import '../../data/models/delivery_challan.dart';

class ChallanPreview extends StatefulWidget {
  const ChallanPreview({super.key, required this.draft});

  /// The challan as typed right now.
  final DeliveryChallan Function() draft;

  @override
  State<ChallanPreview> createState() => _ChallanPreviewState();
}

class _ChallanPreviewState extends State<ChallanPreview> {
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
    final draft = widget.draft();
    final now = jsonEncode(draft.toPayload());
    final still = now == _seen;
    _seen = now;
    if (now == _shown || (wait && !still)) return;

    _drawing = true;
    try {
      final pdf = await buildChallanPdf(draft);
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

/// Phones: the preview on its own page.
class ChallanPreviewPage extends StatelessWidget {
  const ChallanPreviewPage({super.key, required this.draft});
  final DeliveryChallan draft;

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(title: const Text('Preview')),
        body: SafeArea(child: ChallanPreview(draft: () => draft)),
      );
}
