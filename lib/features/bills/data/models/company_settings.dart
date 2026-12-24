// lib/features/bills/data/models/company_settings.dart
//
// Company details printed on bills, and the VAT / AIT defaults
// (migration 028). One row, edited by admins; each bill keeps a copy.

/// One of our bank accounts.
class BankAccount {
  const BankAccount({
    required this.accountName,
    required this.accountNo,
    required this.bankName,
    this.branch = '',
    this.routing = '',
  });
  final String accountName;
  final String accountNo;
  final String bankName;
  final String branch;
  final String routing;

  /// "The City Bank PLC., A/C 1502436027001"
  String get label => '$bankName, A/C $accountNo';

  factory BankAccount.fromJson(Map<String, dynamic> j) => BankAccount(
        accountName: j['account_name'] as String? ?? '',
        accountNo: j['account_no'] as String? ?? '',
        bankName: j['bank_name'] as String? ?? '',
        branch: j['branch'] as String? ?? '',
        routing: j['routing'] as String? ?? '',
      );

  Map<String, dynamic> toJson() => {
        'account_name': accountName.trim(),
        'account_no': accountNo.trim(),
        'bank_name': bankName.trim(),
        'branch': branch.trim(),
        'routing': routing.trim(),
      };
}

class CompanySettings {
  const CompanySettings({
    this.companyName = 'Digital Machinery Equipment',
    this.bankAccountName = 'Digital Machinery Equipment',
    this.bankAccountNo = '1502436027001',
    this.bankName = 'The City Bank PLC.',
    this.bankBranch = 'House: 28, Road: 11, Block: F, Banani, Gulshan, Dhaka-1212',
    this.bankRouting = '225260438 / CIBLBDDH',
    this.otherAccounts = const [],
    this.signatoryName = 'Md. Razu Raihan (Akil)',
    this.signatoryTitle = 'Accounts Officer',
    this.signatoryPhone = '+8801321222166',
    this.vatPercent = 0,
    this.vatLocked = false,
    this.aitPercent = 7,
    this.letterheadPath,
    this.letterheadOnBills = false,
    this.letterheadOnChallans = false,
    this.letterheadTopMm = 40,
    this.letterheadBottomMm = 25,
    this.updatedByName,
  });

  /// The database defaults: used before 028 is live and for older bills.
  static const fallback = CompanySettings();

  final String companyName;
  final String bankAccountName;
  final String bankAccountNo;
  final String bankName;
  final String bankBranch;
  final String bankRouting;

  /// Accounts besides the one printed on bills (migration 036).
  final List<BankAccount> otherAccounts;
  final String signatoryName;
  final String signatoryTitle;
  final String signatoryPhone;
  final double vatPercent;

  /// Bills must use [vatPercent].
  final bool vatLocked;
  final double aitPercent;

  /// File in the `letterheads` bucket: a full A4 page image (migration 030).
  final String? letterheadPath;
  final bool letterheadOnBills;
  final bool letterheadOnChallans;

  /// Room the letterhead's own header and footer take, from the page edge.
  final double letterheadTopMm;
  final double letterheadBottomMm;
  final String? updatedByName;

  /// Every account money can come into; the one on bills first.
  List<BankAccount> get accounts => [
        BankAccount(
          accountName: bankAccountName,
          accountNo: bankAccountNo,
          bankName: bankName,
          branch: bankBranch,
          routing: bankRouting,
        ),
        ...otherAccounts,
      ];

  factory CompanySettings.fromJson(Map<String, dynamic> j) {
    String s(String k, String d) => (j[k] as String?)?.trim().isNotEmpty ?? false ? (j[k] as String).trim() : d;
    const f = fallback;
    return CompanySettings(
      companyName: s('company_name', f.companyName),
      bankAccountName: s('bank_account_name', f.bankAccountName),
      bankAccountNo: s('bank_account_no', f.bankAccountNo),
      bankName: s('bank_name', f.bankName),
      bankBranch: s('bank_branch', f.bankBranch),
      bankRouting: s('bank_routing', f.bankRouting),
      otherAccounts: [
        for (final a in j['bank_accounts'] as List? ?? const []) BankAccount.fromJson(a as Map<String, dynamic>),
      ],
      signatoryName: s('signatory_name', f.signatoryName),
      signatoryTitle: s('signatory_title', f.signatoryTitle),
      signatoryPhone: s('signatory_phone', f.signatoryPhone),
      vatPercent: (j['vat_percent'] as num?)?.toDouble() ?? f.vatPercent,
      vatLocked: j['vat_locked'] as bool? ?? false,
      aitPercent: (j['ait_percent'] as num?)?.toDouble() ?? f.aitPercent,
      letterheadPath: j['letterhead_path'] as String?,
      letterheadOnBills: j['letterhead_on_bills'] as bool? ?? false,
      letterheadOnChallans: j['letterhead_on_challans'] as bool? ?? false,
      letterheadTopMm: (j['letterhead_top_mm'] as num?)?.toDouble() ?? f.letterheadTopMm,
      letterheadBottomMm: (j['letterhead_bottom_mm'] as num?)?.toDouble() ?? f.letterheadBottomMm,
      updatedByName: j['updated_by_name'] as String?,
    );
  }

  Map<String, dynamic> toJson() => {
        'company_name': companyName.trim(),
        'bank_account_name': bankAccountName.trim(),
        'bank_account_no': bankAccountNo.trim(),
        'bank_name': bankName.trim(),
        'bank_branch': bankBranch.trim(),
        'bank_routing': bankRouting.trim(),
        'bank_accounts': [for (final a in otherAccounts) a.toJson()],
        'signatory_name': signatoryName.trim(),
        'signatory_title': signatoryTitle.trim(),
        'signatory_phone': signatoryPhone.trim(),
        'vat_percent': vatPercent,
        'vat_locked': vatLocked,
        'ait_percent': aitPercent,
        'letterhead_path': letterheadPath,
        'letterhead_on_bills': letterheadOnBills,
        'letterhead_on_challans': letterheadOnChallans,
        'letterhead_top_mm': letterheadTopMm,
        'letterhead_bottom_mm': letterheadBottomMm,
      };
}
