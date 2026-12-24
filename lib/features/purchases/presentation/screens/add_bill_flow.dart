// lib/features/purchases/presentation/screens/add_bill_flow.dart
//
// Add bill: choose Manual, Scan (on-device OCR) or AI-fill (Gemini),
// get the photo/file, then open the form prefilled with what was found.

import 'dart:async';
import 'dart:isolate';
import 'dart:io';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:google_mlkit_text_recognition/google_mlkit_text_recognition.dart';
import 'package:image_picker/image_picker.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../data/models/bill_draft.dart';
import '../../data/models/ocr_table.dart';
import '../../data/models/pdf_bill.dart';
import '../../data/repositories/purchases_repository.dart';
import '../widgets/purchase_widgets.dart';
import 'add_bill_page.dart';

enum _Mode { manual, pdf, ocr, ai }

/// ML Kit text recognition only exists on Android and iOS.
bool get ocrSupported => !kIsWeb && (Platform.isAndroid || Platform.isIOS);
bool get _isPhone => !kIsWeb && (Platform.isAndroid || Platform.isIOS);

const _maxFileBytes = 8 * 1024 * 1024;

/// Runs the whole Add bill flow. Returns the new bill's id, or null.
Future<String?> startAddBill(BuildContext context) async {
  final mode = await showPurchaseSheet<_Mode>(context, (_) => const _ModeSheet());
  if (mode == null || !context.mounted) return null;

  Future<BillPrefill>? prefill;
  var source = 'Manual';

  if (mode == _Mode.ocr) {
    final file = await _pickBillFile(context, allowPdf: false);
    if (file == null || !context.mounted) return null;
    source = 'Scan (OCR)';
    prefill = _runOcr(file.path!);
  } else if (mode == _Mode.pdf) {
    final file = await _pickPdf(context);
    if (file == null || !context.mounted) return null;
    source = 'From PDF (on this device)';
    final bytes = file.bytes;
    // Off the UI thread: a long PDF takes a moment to read.
    prefill = Isolate.run(() {
      final words = readPdfWords(bytes);
      return (draft: parsePdfBill(words), text: pdfText(words));
    }).then((r) => BillPrefill(draft: r.draft, rawText: r.text));
  } else if (mode == _Mode.ai) {
    final accepted = await showPurchaseSheet<bool>(context, (_) => const _AiTermsSheet());
    if (accepted != true || !context.mounted) return null;
    final file = await _pickBillFile(context, allowPdf: true);
    if (file == null || !context.mounted) return null;
    source = 'AI-fill (Gemini)';
    final repo = context.read<PurchasesRepository>();
    prefill = repo.scanWithAi(file.bytes, file.mimeType).then((d) => BillPrefill(draft: d));
  }

  return Navigator.of(context).push<String>(
    MaterialPageRoute(builder: (_) => AddBillPage(prefill: prefill, sourceLabel: source)),
  );
}

Future<BillPrefill> _runOcr(String path) async {
  final recognizer = TextRecognizer();
  try {
    final result = await recognizer.processImage(InputImage.fromFilePath(path));
    final draft = BillDraft.fromOcrText(result.text);
    // Item rows come from where each line sits on the photo.
    final table = parseOcrItems([
      for (final b in result.blocks)
        for (final l in b.lines)
          OcrLine(l.text, l.boundingBox.left, l.boundingBox.top, l.boundingBox.right, l.boundingBox.bottom),
    ]);
    draft.items.addAll(table.items);
    draft.unclear.addAll(table.unclear);
    return BillPrefill(draft: draft, rawText: result.text);
  } finally {
    unawaited(recognizer.close());
  }
}

typedef _PickedFile = ({Uint8List bytes, String mimeType, String? path});

/// The seller's PDF bill, read on this device (nothing is uploaded).
Future<_PickedFile?> _pickPdf(BuildContext context) async {
  try {
    final result = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    final f = result?.files.single;
    if (f == null) return null;
    if (f.size > _maxFileBytes) throw const AppException('That PDF is over 8 MB.');
    return (bytes: await f.readAsBytes(), mimeType: 'application/pdf', path: f.path);
  } catch (e) {
    if (context.mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    return null;
  }
}

Future<_PickedFile?> _pickBillFile(BuildContext context, {required bool allowPdf}) async {
  try {
    if (_isPhone) {
      final choice = await showPurchaseSheet<String>(context, (_) => _SourceSheet(allowPdf: allowPdf));
      if (choice == null) return null;
      if (choice != 'pdf') {
        // Downscaled: sharp enough for serials, small enough to upload quickly.
        final x = await ImagePicker().pickImage(
          source: choice == 'camera' ? ImageSource.camera : ImageSource.gallery,
          maxWidth: 2400,
          maxHeight: 2400,
          imageQuality: 85,
        );
        if (x == null) return null;
        return (bytes: await x.readAsBytes(), mimeType: _mime(x.name), path: x.path);
      }
    }
    final result = await FilePicker.pickFiles(
      type: FileType.custom,
      allowedExtensions: ['jpg', 'jpeg', 'png', 'webp', if (allowPdf) 'pdf'],
    );
    final f = result?.files.single;
    if (f == null) return null;
    if (f.size > _maxFileBytes) {
      throw const AppException('That file is over 8 MB. Use a smaller photo or a one-page scan.');
    }
    return (bytes: await f.readAsBytes(), mimeType: _mime(f.name), path: f.path);
  } catch (e) {
    if (context.mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    return null;
  }
}

String _mime(String name) {
  final ext = name.split('.').last.toLowerCase();
  return switch (ext) {
    'png' => 'image/png',
    'webp' => 'image/webp',
    'heic' => 'image/heic',
    'pdf' => 'application/pdf',
    _ => 'image/jpeg',
  };
}

class _SheetFrame extends StatelessWidget {
  const _SheetFrame({required this.title, required this.children, this.subtitle});
  final String title;
  final String? subtitle;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(AppSpacing.md, 0, AppSpacing.md, AppSpacing.md),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const SheetHandle(),
            Text(title, style: theme.textTheme.titleMedium),
            if (subtitle != null) ...[
              const SizedBox(height: AppSpacing.xxs),
              Text(subtitle!, style: theme.textTheme.bodySmall),
            ],
            const SizedBox(height: AppSpacing.md),
            ...children,
          ],
        ),
      ),
    );
  }
}

class _ModeSheet extends StatelessWidget {
  const _ModeSheet();

  @override
  Widget build(BuildContext context) {
    Widget option(_Mode mode, IconData icon, String title, String body, {bool enabled = true}) => ListTile(
          enabled: enabled,
          contentPadding: EdgeInsets.zero,
          leading: Icon(icon),
          title: Text(title),
          subtitle: Text(body),
          trailing: const Icon(Icons.chevron_right_rounded, size: 20),
          onTap: () {
            HapticFeedback.selectionClick();
            Navigator.pop(context, mode);
          },
        );
    const line = Divider(height: 1, indent: 40);

    return _SheetFrame(
      title: 'Add bill',
      subtitle: 'Nothing is saved until you check the form and press Save',
      children: [
        option(_Mode.manual, Icons.edit_outlined, 'Manual', 'Type the bill in yourself'),
        line,
        option(
          _Mode.pdf,
          Icons.picture_as_pdf_outlined,
          'Upload PDF',
          "Fills the form from the seller's PDF (Hitech / ZAB ERP), offline on this device",
        ),
        line,
        option(
          _Mode.ocr,
          Icons.document_scanner_outlined,
          'Scan (OCR)',
          ocrSupported
              ? 'Fills bill no, date and total from a photo, offline on this phone, and shows the text to copy'
              : 'Only in the Android app',
          enabled: ocrSupported,
        ),
        line,
        option(
          _Mode.ai,
          Icons.cloud_upload_outlined,
          'AI-fill (Gemini)',
          'Google Gemini fills the form from a photo or PDF, needs internet',
        ),
      ],
    );
  }
}

class _SourceSheet extends StatelessWidget {
  const _SourceSheet({required this.allowPdf});
  final bool allowPdf;

  @override
  Widget build(BuildContext context) => _SheetFrame(
        title: 'Bill photo',
        subtitle: 'Lay the bill flat in good light; keep the serial numbers sharp',
        children: [
          ListTile(
            leading: const Icon(Icons.photo_camera_outlined),
            title: const Text('Take a photo'),
            onTap: () => Navigator.pop(context, 'camera'),
          ),
          ListTile(
            leading: const Icon(Icons.photo_library_outlined),
            title: const Text('Choose from gallery'),
            onTap: () => Navigator.pop(context, 'gallery'),
          ),
          if (allowPdf)
            ListTile(
              leading: const Icon(Icons.picture_as_pdf_outlined),
              title: const Text('Choose a PDF or image file'),
              onTap: () => Navigator.pop(context, 'pdf'),
            ),
        ],
      );
}

/// Shown before every AI-fill: the photo leaves the company and goes to Google.
class _AiTermsSheet extends StatefulWidget {
  const _AiTermsSheet();

  @override
  State<_AiTermsSheet> createState() => _AiTermsSheetState();
}

class _AiTermsSheetState extends State<_AiTermsSheet> {
  bool _agreed = false;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    Widget point(IconData icon, String text) => Padding(
          padding: const EdgeInsets.only(bottom: AppSpacing.sm),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, size: 20, color: DesignInk.subtitle),
              const SizedBox(width: AppSpacing.sm),
              Expanded(child: Text(text, style: theme.textTheme.bodyMedium)),
            ],
          ),
        );

    return _SheetFrame(
      title: 'Before you use AI-fill',
      subtitle: 'AI-fill uses the free tier of the Google Gemini API',
      children: [
        point(
          Icons.cloud_upload_outlined,
          'The bill photo or PDF is sent to Google to be read. It leaves DME\'s systems.',
        ),
        point(
          Icons.policy_outlined,
          'On the free tier, Google may use what you send to improve its products (Gemini API terms).',
        ),
        point(
          Icons.lock_outlined,
          'Don\'t scan bills with information you\'re not allowed to share outside the company.',
        ),
        point(
          Icons.fact_check_outlined,
          'The AI can misread numbers and serials. Check every field before you save.',
        ),
        const SizedBox(height: AppSpacing.xs),
        CheckboxListTile(
          value: _agreed,
          contentPadding: EdgeInsets.zero,
          controlAffinity: ListTileControlAffinity.leading,
          title: const Text('I understand and agree to send this bill to Google'),
          onChanged: (v) {
            HapticFeedback.selectionClick();
            setState(() => _agreed = v ?? false);
          },
        ),
        const SizedBox(height: AppSpacing.sm),
        Row(
          children: [
            Expanded(
              child: OutlinedButton(
                onPressed: () => Navigator.pop(context, false),
                child: const Text('Cancel'),
              ),
            ),
            const SizedBox(width: AppSpacing.sm),
            Expanded(
              child: ElevatedButton(
                onPressed: _agreed ? () => Navigator.pop(context, true) : null,
                child: const Text('Continue'),
              ),
            ),
          ],
        ),
      ],
    );
  }
}
