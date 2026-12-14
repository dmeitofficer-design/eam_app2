// lib/features/bills/presentation/screens/company_settings_page.dart
//
// Admins: the company details printed on bills, the VAT / AIT defaults,
// and the letterhead behind bills and challans.

import 'dart:async';

import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../../core/theme/app_theme.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../data/models/company_settings.dart';
import '../../data/models/bill.dart';
import '../../data/repositories/bills_repository.dart';
import 'bill_detail_screen.dart';

class CompanySettingsPage extends StatefulWidget {
  const CompanySettingsPage({super.key});

  @override
  State<CompanySettingsPage> createState() => _CompanySettingsPageState();
}

class _CompanySettingsPageState extends State<CompanySettingsPage> {
  final _f = {
    for (final k in [
      'company',
      'accName',
      'accNo',
      'bank',
      'branch',
      'routing',
      'sigName',
      'sigTitle',
      'sigPhone',
      'vat',
      'ait',
    ])
      k: TextEditingController(),
  };
  bool _vatLocked = false;
  String? _lhPath;
  Uint8List? _lhImage;
  bool _lhOnBills = false;
  bool _lhOnChallans = false;
  bool _uploading = false;
  final _lhTop = TextEditingController();
  final _lhBottom = TextEditingController();
  CompanySettings? _loaded;
  String? _error;
  bool _saving = false;

  @override
  void initState() {
    super.initState();
    unawaited(_load());
  }

  @override
  void dispose() {
    for (final c in [..._f.values, _lhTop, _lhBottom]) {
      c.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    try {
      final repo = context.read<BillsRepository>();
      final s = await repo.getSettings();
      // The letterhead picture is only shown; the page works without it.
      final image = s.letterheadPath == null
          ? null
          : await repo.letterheadImage(s.letterheadPath!).then<Uint8List?>((b) => b, onError: (Object _) => null);
      if (!mounted) return;
      String pct(double p) => p == p.roundToDouble() ? '${p.toInt()}' : '$p';
      setState(() {
        _loaded = s;
        _vatLocked = s.vatLocked;
        _lhPath = s.letterheadPath;
        _lhImage = image;
        _lhOnBills = s.letterheadOnBills;
        _lhOnChallans = s.letterheadOnChallans;
        _lhTop.text = pct(s.letterheadTopMm);
        _lhBottom.text = pct(s.letterheadBottomMm);
        for (final (k, v) in [
          ('company', s.companyName),
          ('accName', s.bankAccountName),
          ('accNo', s.bankAccountNo),
          ('bank', s.bankName),
          ('branch', s.bankBranch),
          ('routing', s.bankRouting),
          ('sigName', s.signatoryName),
          ('sigTitle', s.signatoryTitle),
          ('sigPhone', s.signatoryPhone),
          ('vat', pct(s.vatPercent)),
          ('ait', pct(s.aitPercent)),
        ]) {
          _f[k]!.text = v;
        }
      });
    } catch (e) {
      if (mounted) setState(() => _error = ErrorFormatter.format(e));
    }
  }

  /// What is typed now; null (with a warning) when something is wrong.
  CompanySettings? _current() {
    final vat = double.tryParse(_f['vat']!.text.trim());
    final ait = double.tryParse(_f['ait']!.text.trim());
    final top = double.tryParse(_lhTop.text.trim());
    final bottom = double.tryParse(_lhBottom.text.trim());
    String? problem;
    if (vat == null || vat < 0 || vat > 100 || ait == null || ait < 0 || ait > 100) {
      problem = 'VAT and AIT must be numbers from 0 to 100.';
    } else if (top == null || top < 0 || top > 150 || bottom == null || bottom < 0 || bottom > 150) {
      problem = 'Header and footer room must be 0 to 150 mm.';
    } else if (_f.entries.any((e) => e.value.text.trim().isEmpty)) {
      problem = 'Fill in every field: they all print on the bill.';
    } else if ((_lhOnBills || _lhOnChallans) && _lhPath == null) {
      problem = 'Upload a letterhead before turning it on.';
    }
    if (problem != null) {
      AppFeedback.warning(context, problem);
      return null;
    }
    return CompanySettings(
      companyName: _f['company']!.text,
      bankAccountName: _f['accName']!.text,
      bankAccountNo: _f['accNo']!.text,
      bankName: _f['bank']!.text,
      bankBranch: _f['branch']!.text,
      bankRouting: _f['routing']!.text,
      signatoryName: _f['sigName']!.text,
      signatoryTitle: _f['sigTitle']!.text,
      signatoryPhone: _f['sigPhone']!.text,
      vatPercent: vat!,
      vatLocked: _vatLocked,
      aitPercent: ait!,
      letterheadPath: _lhPath,
      letterheadOnBills: _lhOnBills,
      letterheadOnChallans: _lhOnChallans,
      letterheadTopMm: top!,
      letterheadBottomMm: bottom!,
    );
  }

  Future<void> _save() async {
    final s = _current();
    if (s == null) return;
    setState(() => _saving = true);
    try {
      await context.read<BillsRepository>().saveSettings(s);
      if (!mounted) return;
      unawaited(HapticFeedback.lightImpact());
      AppFeedback.success(context, 'Saved. New and edited bills, and all challans, use these details.');
      Navigator.of(context).pop();
    } catch (e) {
      if (mounted) AppFeedback.error(context, ErrorFormatter.format(e));
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<void> _upload() async {
    final picked = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['png', 'jpg', 'jpeg']);
    final file = picked?.files.single;
    if (file == null || !mounted) return;
    setState(() => _uploading = true);
    try {
      final bytes = await file.readAsBytes();
      if (bytes.length > 5 * 1024 * 1024) throw Exception('The image is over 5 MB; save it smaller.');
      if (!mounted) return;
      final path =
          await context.read<BillsRepository>().uploadLetterhead(bytes, png: file.name.toLowerCase().endsWith('.png'));
      if (!mounted) return;
      setState(() {
        _lhPath = path;
        _lhImage = bytes;
      });
      AppFeedback.success(context, 'Uploaded. Try it on a sample bill, then save.');
    } catch (e) {
      if (mounted) AppFeedback.error(context, 'Could not upload: ${ErrorFormatter.format(e)}');
    } finally {
      if (mounted) setState(() => _uploading = false);
    }
  }

  /// A sample bill on the letterhead as typed now (saved or not).
  void _tryIt() {
    final s = _current();
    if (s == null || _lhPath == null) return;
    final sample = Bill(
      billNo: 'INV0000',
      date: DateTime.now(),
      clientName: 'Sample Customer',
      clientAddress: 'Sample address',
      terms: 'Payment Terms: Net 30 days',
      items: [
        for (var i = 1; i <= 3; i++)
          BillItem(description: 'Sample item $i', model: 'Model $i', origin: 'Origin', qty: 10, unitPrice: 100000),
      ],
    );
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => BillPreviewPage(
          bill: sample,
          settings: CompanySettings(
            letterheadPath: s.letterheadPath,
            letterheadOnBills: true,
            letterheadTopMm: s.letterheadTopMm,
            letterheadBottomMm: s.letterheadBottomMm,
          ),
        ),
      ),
    );
  }

  Widget _mm(TextEditingController c, String label) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: TextField(
          controller: c,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: InputDecoration(labelText: label, suffixText: 'mm'),
        ),
      );

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged) => Material(
        type: MaterialType.transparency,
        child: SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(title),
          value: value,
          onChanged: onChanged,
        ),
      );

  Widget _field(String k, String label, {bool number = false, String? helper}) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.sm),
        child: TextField(
          controller: _f[k],
          keyboardType: number ? const TextInputType.numberWithOptions(decimal: true) : null,
          decoration: InputDecoration(labelText: label, helperText: helper, helperMaxLines: 2),
        ),
      );

  Widget _section(String title, List<Widget> children) => Container(
        margin: const EdgeInsets.only(bottom: AppSpacing.md),
        padding: const EdgeInsets.all(AppSpacing.md),
        decoration: BoxDecoration(
          color: AppColors.surface1,
          borderRadius: AppRadius.card,
          border: Border.all(color: AppColors.surface2),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(title, style: Theme.of(context).textTheme.titleMedium),
            const SizedBox(height: AppSpacing.sm),
            ...children,
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: AppColors.surface0,
        appBar: AppBar(
          title: const Text('Company settings'),
        ),
        body: _error != null
            ? Center(child: Text(_error!))
            : _loaded == null
                ? const Center(child: CircularProgressIndicator())
                : ListView(
                    padding: const EdgeInsets.all(AppSpacing.md),
                    children: [
                      Center(
                        child: ConstrainedBox(
                          constraints: const BoxConstraints(maxWidth: 700),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.stretch,
                            children: [
                              Text(
                                'Printed on bills (the letterhead also on challans). '
                                'A saved bill keeps the details it was saved with.'
                                '${_loaded!.updatedByName == null ? '' : '  Last changed by ${_loaded!.updatedByName}.'}',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              const SizedBox(height: AppSpacing.md),
                              _section('Company', [_field('company', 'Company name (For … on the signature)')]),
                              _section('Bank details for payment', [
                                _field('accName', 'Account name'),
                                _field('accNo', 'Account no.'),
                                _field('bank', 'Bank name'),
                                _field('branch', 'Branch'),
                                _field('routing', 'Routing no. / Swift code'),
                              ]),
                              _section('Authorised signatory', [
                                _field('sigName', 'Name'),
                                _field('sigTitle', 'Title', helper: 'e.g. Accounts Officer'),
                                _field('sigPhone', 'Cell'),
                              ]),
                              _section('Tax', [
                                _field('vat', 'VAT % for new bills', number: true),
                                // Transparent Material: the tap ripple shows on the section's colour.
                                Material(
                                  type: MaterialType.transparency,
                                  child: SwitchListTile(
                                    contentPadding: EdgeInsets.zero,
                                    title: const Text('Fix VAT'),
                                    subtitle: const Text('Bills must use this VAT %; nobody can change it on a bill.'),
                                    value: _vatLocked,
                                    onChanged: (v) => setState(() => _vatLocked = v),
                                  ),
                                ),
                                _field(
                                  'ait',
                                  'AIT/AT % for new bills',
                                  number: true,
                                  helper: 'Deducted on the lines ticked AIT; can be changed per bill.',
                                ),
                              ]),
                              _section('Letterhead', [
                                Text(
                                  'A full A4 page picture (PNG or JPG, about 1240 × 1754 pixels or more) with your '
                                  'header and footer. Bills and challans print on top of it.',
                                  style: Theme.of(context).textTheme.bodySmall,
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                Row(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Container(
                                      width: 90,
                                      height: 127,
                                      decoration: BoxDecoration(
                                        color: Colors.white,
                                        border: Border.all(color: AppColors.surface3),
                                        borderRadius: BorderRadius.circular(AppRadius.xs),
                                      ),
                                      clipBehavior: Clip.antiAlias,
                                      child: _lhImage != null
                                          ? Image.memory(_lhImage!, fit: BoxFit.fill)
                                          : Center(
                                              child: Text(
                                                _lhPath == null ? 'None' : '…',
                                                style: Theme.of(context).textTheme.bodySmall,
                                              ),
                                            ),
                                    ),
                                    const SizedBox(width: AppSpacing.md),
                                    Expanded(
                                      child: Wrap(
                                        spacing: AppSpacing.sm,
                                        runSpacing: AppSpacing.sm,
                                        children: [
                                          OutlinedButton.icon(
                                            onPressed: _uploading ? null : _upload,
                                            icon: const Icon(Icons.upload_rounded),
                                            label: Text(
                                              _uploading
                                                  ? 'Uploading…'
                                                  : _lhPath == null
                                                      ? 'Upload'
                                                      : 'Replace',
                                            ),
                                          ),
                                          if (_lhPath != null) ...[
                                            OutlinedButton.icon(
                                              onPressed: _tryIt,
                                              icon: const Icon(Icons.visibility_rounded),
                                              label: const Text('Try on a bill'),
                                            ),
                                            TextButton(
                                              onPressed: () => setState(() {
                                                _lhPath = null;
                                                _lhImage = null;
                                                _lhOnBills = false;
                                                _lhOnChallans = false;
                                              }),
                                              child: const Text('Remove'),
                                            ),
                                          ],
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                                const SizedBox(height: AppSpacing.sm),
                                _switch(
                                  'On bills',
                                  _lhOnBills,
                                  (v) => setState(() => _lhOnBills = v && _lhPath != null),
                                ),
                                _switch(
                                  'On challans',
                                  _lhOnChallans,
                                  (v) => setState(() => _lhOnChallans = v && _lhPath != null),
                                ),
                                // Kept blank on every bill and challan, letterhead or not.
                                _mm(_lhTop, 'Header room on every page (from the top edge)'),
                                _mm(_lhBottom, 'Footer room on every page (from the bottom edge)'),
                              ]),
                              ElevatedButton.icon(
                                onPressed: _saving ? null : _save,
                                icon: const Icon(Icons.check_rounded),
                                label: Text(_saving ? 'Saving…' : 'Save settings'),
                                style: ElevatedButton.styleFrom(
                                  minimumSize: const Size(0, 52),
                                  shape: const StadiumBorder(),
                                ),
                              ),
                              const SizedBox(height: AppSpacing.xl),
                            ],
                          ),
                        ),
                      ),
                    ],
                  ),
      );
}
