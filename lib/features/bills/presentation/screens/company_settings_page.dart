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
import '../../../../core/theme/design_type.dart';
import '../../../../core/utils/error_formatter.dart';
import '../../../../core/utils/feedback.dart';
import '../../../../shared/widgets/amount_input.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../data/models/company_settings.dart';
import '../../data/models/bill.dart';
import '../../data/repositories/bills_repository.dart';
import 'bill_detail_screen.dart';

/// One of the other bank accounts, as typed.
class _Account {
  _Account([BankAccount a = const BankAccount(accountName: '', accountNo: '', bankName: '')])
      : name = TextEditingController(text: a.accountName),
        no = TextEditingController(text: a.accountNo),
        bank = TextEditingController(text: a.bankName),
        branch = TextEditingController(text: a.branch),
        routing = TextEditingController(text: a.routing);
  final TextEditingController name, no, bank, branch, routing;

  List<TextEditingController> get all => [name, no, bank, branch, routing];

  BankAccount get typed => BankAccount(
        accountName: name.text,
        accountNo: no.text,
        bankName: bank.text,
        branch: branch.text,
        routing: routing.text,
      );
}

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
  final _others = <_Account>[];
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
    for (final c in [..._f.values, _lhTop, _lhBottom, for (final a in _others) ...a.all]) {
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
        _others.addAll(s.otherAccounts.map(_Account.new));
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
      problem = 'VAT and AIT must be numbers from 0 to 100';
    } else if (top == null || top < 0 || top > 150 || bottom == null || bottom < 0 || bottom > 150) {
      problem = 'Header and footer room must be 0 to 150 mm';
    } else if (_f.entries.any((e) => e.value.text.trim().isEmpty)) {
      problem = 'Fill in every field: they all print on the bill';
    } else if (_others.any((a) => [a.name, a.no, a.bank].any((c) => c.text.trim().isEmpty))) {
      problem = 'Every bank account needs its name, number and bank';
    } else if ({_f['accNo']!.text.trim(), for (final a in _others) a.no.text.trim()}.length <= _others.length) {
      problem = 'Two bank accounts have the same number';
    } else if ((_lhOnBills || _lhOnChallans) && _lhPath == null) {
      problem = 'Upload a letterhead before turning it on';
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
      otherAccounts: [for (final a in _others) a.typed],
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
      AppFeedback.success(context, 'Settings updated. New and edited bills, and all challans, use these details.');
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

  /// Swaps [a] with the account printed on bills.
  void _printOnBills(_Account a) => setState(() {
        for (final (k, c) in [
          ('accName', a.name),
          ('accNo', a.no),
          ('bank', a.bank),
          ('branch', a.branch),
          ('routing', a.routing),
        ]) {
          final main = _f[k]!.text;
          _f[k]!.text = c.text;
          c.text = main;
        }
      });

  List<Widget> _accountFields(TextTheme text) => [
        Text(
          'Pick from these when money moves by bank transfer. Bills print only the account above.',
          style: text.bodySmall,
        ),
        for (final a in _others)
          Column(
            key: ObjectKey(a),
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              for (final (label, c) in [
                ('Account name', a.name),
                ('Account no.', a.no),
                ('Bank name', a.bank),
                ('Branch (needed only on bills)', a.branch),
                ('Routing no. / Swift code (needed only on bills)', a.routing),
              ])
                Padding(
                  padding: const EdgeInsets.only(bottom: AppSpacing.sm),
                  child: TextField(controller: c, decoration: InputDecoration(labelText: label)),
                ),
              Wrap(
                alignment: WrapAlignment.end,
                children: [
                  TextButton(onPressed: () => _printOnBills(a), child: const Text('Print this one on bills')),
                  TextButton(
                    onPressed: () => setState(() => _others.remove(a)),
                    style: TextButton.styleFrom(foregroundColor: DesignLook.dangerText),
                    child: const Text('Remove account'),
                  ),
                ],
              ),
              Divider(color: DesignLook.hairline),
            ],
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            onPressed: () => setState(() => _others.add(_Account())),
            icon: const Icon(Icons.add_rounded, size: 20),
            label: const Text('Add bank account'),
          ),
        ),
      ];

  Widget _mm(TextEditingController c, String label) => TextField(
        controller: c,
        keyboardType: amountKeyboard,
        inputFormatters: const [AmountInput()],
        decoration: InputDecoration(labelText: label, suffixText: 'mm'),
      );

  Widget _switch(String title, bool value, ValueChanged<bool> onChanged, {String? subtitle}) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        title: Text(title),
        subtitle: subtitle == null ? null : Text(subtitle),
        value: value,
        onChanged: onChanged,
      );

  Widget _field(String k, String label, {bool number = false, bool wrap = false, String? helper}) => TextField(
        controller: _f[k],
        keyboardType: number ? amountKeyboard : TextInputType.text,
        maxLines: wrap ? null : 1,
        // Long text wraps on screen but stays one line of the bill.
        inputFormatters: [if (wrap) FilteringTextInputFormatter.singleLineFormatter, if (number) const AmountInput()],
        decoration: InputDecoration(labelText: label, helperText: helper),
      );

  Widget _section(String title, List<Widget> children) => Padding(
        padding: const EdgeInsets.only(bottom: AppSpacing.md),
        child: DesignFormSection(
          title: title,
          children: [
            for (final (i, child) in children.indexed) ...[
              if (i > 0) const SizedBox(height: AppSpacing.sm),
              child,
            ],
          ],
        ),
      );

  @override
  Widget build(BuildContext context) => DesignFormTheme(child: Builder(builder: _page));

  Widget _page(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Scaffold(
      backgroundColor: AppColors.surface0,
      appBar: AppBar(
        backgroundColor: AppColors.surface0,
        title: Text('Company settings', style: text.titleMedium),
      ),
      body: _error != null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(AppSpacing.lg),
                child: Text(_error!, textAlign: TextAlign.center, style: text.bodyLarge),
              ),
            )
          : _loaded == null
              ? const Center(child: CircularProgressIndicator())
              : SingleChildScrollView(
                  padding: const EdgeInsets.all(AppSpacing.md),
                  child: Center(
                    child: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 700),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: _form(text),
                      ),
                    ),
                  ),
                ),
    );
  }

  List<Widget> _form(TextTheme text) => [
        Text(
          'These details print on bills, and the letterhead on challans too. '
          'A saved bill keeps the details it was saved with.',
          style: text.bodySmall,
        ),
        if (_loaded!.updatedByName != null) ...[
          const SizedBox(height: AppSpacing.xs),
          Text('Last changed by ${_loaded!.updatedByName}', style: text.bodySmall),
        ],
        const SizedBox(height: AppSpacing.md),
        _section('Company', [
          _field('company', 'Company name', helper: 'Printed as "For …" above the signature'),
        ]),
        _section('Bank account on bills', [
          _field('accName', 'Account name'),
          _field('accNo', 'Account no.'),
          _field('bank', 'Bank name'),
          _field('branch', 'Branch', wrap: true),
          _field('routing', 'Routing no. / Swift code'),
        ]),
        _section('Other bank accounts', _accountFields(text)),
        _section('Authorised signatory', [
          _field('sigName', 'Name'),
          _field('sigTitle', 'Title'),
          _field('sigPhone', 'Cell'),
        ]),
        _section('Tax', [
          _field('vat', 'VAT % for new bills', number: true),
          _switch(
            'Fix VAT',
            _vatLocked,
            (v) => setState(() => _vatLocked = v),
            subtitle: 'Every bill uses this VAT %, and nobody can change it on a bill',
          ),
          _field(
            'ait',
            'AIT/AT % for new bills',
            number: true,
            helper: 'Deducted on the lines ticked AIT, and can be changed per bill',
          ),
        ]),
        _section('Letterhead', [
          Text(
            'A full A4 page picture (PNG or JPG, about 1240 × 1754 pixels or more) with your '
            'header and footer. Bills and challans print on top of it.',
            style: text.bodySmall,
          ),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _LetterheadSheet(image: _lhImage, uploaded: _lhPath != null, top: _lhTop, bottom: _lhBottom),
              const SizedBox(width: AppSpacing.md),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    _mm(_lhTop, 'Header room'),
                    const SizedBox(height: AppSpacing.sm),
                    _mm(_lhBottom, 'Footer room'),
                    const SizedBox(height: AppSpacing.sm),
                    Text('Kept blank on every page, with or without a letterhead', style: text.bodySmall),
                  ],
                ),
              ),
            ],
          ),
          Wrap(
            spacing: AppSpacing.sm,
            runSpacing: AppSpacing.sm,
            children: [
              OutlinedButton.icon(
                onPressed: _uploading ? null : _upload,
                icon: const Icon(Icons.upload_outlined, size: 20),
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
                  icon: const Icon(Icons.visibility_outlined, size: 20),
                  label: const Text('Try on a bill'),
                ),
                TextButton(
                  onPressed: () => setState(() {
                    _lhPath = null;
                    _lhImage = null;
                    _lhOnBills = false;
                    _lhOnChallans = false;
                  }),
                  style: TextButton.styleFrom(
                    foregroundColor: DesignLook.dangerText,
                    minimumSize: const Size(0, 48),
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                  ),
                  child: const Text('Remove'),
                ),
              ],
            ],
          ),
          Column(
            children: [
              _switch('On bills', _lhOnBills, (v) => setState(() => _lhOnBills = v && _lhPath != null)),
              _switch('On challans', _lhOnChallans, (v) => setState(() => _lhOnChallans = v && _lhPath != null)),
            ],
          ),
        ]),
        const SizedBox(height: AppSpacing.xs),
        ElevatedButton.icon(
          onPressed: _saving ? null : _save,
          icon: const Icon(Icons.check_rounded, size: 20),
          label: Text(_saving ? 'Updating…' : 'Update settings'),
        ),
        const SizedBox(height: AppSpacing.lg),
      ];
}

/// The letterhead as an A4 sheet, with the room kept blank at the top and
/// bottom marked on it as it is typed.
class _LetterheadSheet extends StatelessWidget {
  const _LetterheadSheet({required this.image, required this.uploaded, required this.top, required this.bottom});
  final Uint8List? image;
  final bool uploaded;
  final TextEditingController top;
  final TextEditingController bottom;

  static const _width = 152.0;
  static const _perMm = _width / 210;

  // The sheet is white paper in both themes, so its marks don't change either.
  static const _ink = Color(0xFF2A719E);

  Widget _room(TextEditingController c, {required bool header}) {
    final mm = (double.tryParse(c.text.trim()) ?? 0).clamp(0, 150).toDouble();
    final band = Container(
      height: mm * _perMm,
      decoration: BoxDecoration(
        color: AppColors.accent.withValues(alpha: 0.16),
        border: header
            ? const Border(bottom: BorderSide(color: _ink))
            : const Border(top: BorderSide(color: _ink)),
      ),
    );
    final label = Padding(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Text('${c.text.trim()} mm', style: DesignType.elms(12, _ink, FontWeight.w500)),
    );
    return Positioned(
      top: header ? 0 : null,
      bottom: header ? null : 0,
      left: 0,
      right: 0,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: header ? [band, label] : [label, band],
      ),
    );
  }

  @override
  Widget build(BuildContext context) => Container(
        width: _width,
        height: 297 * _perMm,
        foregroundDecoration: BoxDecoration(
          border: Border.all(color: DesignInk.primary.withValues(alpha: 0.16)),
          borderRadius: BorderRadius.circular(4),
        ),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(4)),
        clipBehavior: Clip.antiAlias,
        child: ListenableBuilder(
          listenable: Listenable.merge([top, bottom]),
          builder: (_, __) => Stack(
            fit: StackFit.expand,
            children: [
              if (image != null)
                Image.memory(image!, fit: BoxFit.fill, semanticLabel: 'Letterhead')
              else
                Center(
                  child: Text(
                    uploaded ? 'No preview' : 'No letterhead',
                    style: DesignType.elms(13, const Color(0xFF6D6E71), FontWeight.w400),
                  ),
                ),
              _room(top, header: true),
              _room(bottom, header: false),
            ],
          ),
        ),
      );
}
