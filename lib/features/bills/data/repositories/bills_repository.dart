// lib/features/bills/data/repositories/bills_repository.dart
//
// Bills against challans (migration 027). Reads go to the tables (RLS shows
// each portal user what they may see); every write is an RPC that applies
// the approval and quantity rules on the server.

import 'dart:typed_data';
import 'package:flutter/foundation.dart' show compute;
import 'package:image/image.dart' as img;

import 'package:supabase_flutter/supabase_flutter.dart';
import '../../../../core/cache/offline_cache.dart';
import '../../../challans/data/challan_pdf.dart';
import '../../../challans/data/models/delivery_challan.dart';
import '../../../clients/data/models/hospital_client.dart';
import '../../../ledger/data/client_ledger.dart';
import '../../../ledger/data/statement_pdf.dart';
import '../bill_pdf.dart';
import '../letterhead.dart';
import '../models/bill.dart';
import '../models/company_settings.dart';
import '../receipt_pdf.dart';

/// How much of one challan line is already on (non-void) bills.
class Billed {
  const Billed(this.qty, this.billNos);
  final int qty;
  final String billNos;
}

/// The last price an item was billed at, for one customer.
class LastPrice {
  const LastPrice(this.clientName, this.unitPrice, this.billNo);
  final String clientName;

  /// Paisa.
  final int unitPrice;
  final String billNo;
}

/// The key last prices are kept under: model, else description.
String priceKey(String? model, String description) =>
    ((model ?? '').trim().isEmpty ? description : model!).trim().toLowerCase();

class BillsRepository {
  BillsRepository({SupabaseClient? client}) : _client = client ?? Supabase.instance.client;

  final SupabaseClient _client;

  // shortcut: loads every bill for local search; page it once there are thousands.
  Future<List<Bill>> getBills({bool refresh = true}) async {
    final data = await OfflineCache.get(
      'sales-bills',
      refresh: refresh,
      () => _client
          .from('bills')
          .select(Bill.select)
          .order('bill_date', ascending: false)
          .order('bill_no', ascending: false),
    );
    return [for (final e in data as List) Bill.fromJson(e as Map<String, dynamic>)];
  }

  Future<Bill> getBill(String id) async =>
      Bill.fromJson(await _client.from('bills').select(Bill.select).eq('id', id).single());

  /// Billed quantities by challan line id, for the given challans.
  Future<Map<String, Billed>> billed(List<String> challanIds) async {
    if (challanIds.isEmpty) return {};
    final data = await _client.rpc('challan_billed', params: {'p_challan_ids': challanIds}) as List;
    return {
      for (final r in data.cast<Map<String, dynamic>>())
        r['challan_item_id'] as String: Billed((r['billed'] as num).toInt(), r['bill_nos'] as String? ?? ''),
    };
  }

  /// The customer's last terms, to start a new bill from.
  Future<String?> lastTerms(String clientName) async {
    final r = await _client
        .from('bills')
        .select('terms')
        .eq('client_name', clientName)
        .not('terms', 'is', null)
        .order('created_at', ascending: false)
        .limit(1)
        .maybeSingle();
    return r?['terms'] as String?;
  }

  /// Creates ([id] null) or replaces a bill; returns its id.
  Future<String> save(String? id, Bill b) async {
    final saved = await _client.rpc('save_bill', params: {'p_id': id, 'p': b.toPayload()});
    OfflineCache.invalidate('sales-bills');
    return saved as String;
  }

  Future<void> review(String id, {required bool approve, String? reason}) =>
      _client.rpc('review_bill', params: {'p_id': id, 'approve': approve, 'reason': reason});

  Future<void> voidBill(String id, String reason) async {
    await _client.rpc('void_bill', params: {'p_id': id, 'reason': reason});
    OfflineCache.invalidate('sales-bills');
  }

  Future<void> delete(String id) async {
    await _client.rpc('delete_bill', params: {'p_id': id});
    OfflineCache.invalidate('sales-bills');
  }

  /// Today's company details; the defaults if they can't be read.
  Future<CompanySettings> getSettings({bool refresh = true}) async {
    final data = await OfflineCache.get(
      'bill-settings',
      () => _client.from('company_settings').select().maybeSingle(),
      refresh: refresh,
    );
    return data == null ? CompanySettings.fallback : CompanySettings.fromJson(data as Map<String, dynamic>);
  }

  /// Admins only (the database refuses others).
  Future<void> saveSettings(CompanySettings s) async {
    final rows = await _client.from('company_settings').update(s.toJson()).eq('id', true).select('id');
    OfflineCache.invalidate('bill-settings');
    if ((rows as List).isEmpty) throw Exception('Only an admin can change the company settings.');
  }

  /// Last prices by [priceKey], newest per customer.
  Future<Map<String, List<LastPrice>>> lastPrices() async {
    final data = await _client.rpc('last_bill_prices') as List;
    final out = <String, List<LastPrice>>{};
    for (final r in data.cast<Map<String, dynamic>>()) {
      (out[r['item_key'] as String] ??= []).add(
        LastPrice(
          r['client_name'] as String,
          (num.parse('${r['unit_price']}') * 100).round(),
          r['bill_no'] as String,
        ),
      );
    }
    return out;
  }

  Future<void> addPayment(String billId, BillPayment p) async {
    await _client.rpc('add_bill_payment', params: {'p_bill': billId, 'p': p.toPayload()});
    OfflineCache.invalidate('sales-bills');
  }

  Future<void> deletePayment(String id) async {
    await _client.rpc('delete_bill_payment', params: {'p_id': id});
    OfflineCache.invalidate('sales-bills');
  }

  // ── Letterhead and PDFs (migration 030) ─────────────────────

  /// Letterhead images by path; a path never gets a new image.
  static final _images = <String, Uint8List>{};

  /// Today's settings, or none when they can't be read (offline before
  /// they were ever loaded, or migrations 028 / 030 not live yet).
  // shortcut: reuses this session's copy (saving here drops it); another admin's change shows after a restart.
  Future<CompanySettings> _settingsOrDefault() =>
      getSettings(refresh: false).catchError((Object _) => CompanySettings.fallback);

  /// The header and footer room [s] keeps on bills ([bill]) or challans,
  /// with its letterhead image when that's on.
  Future<Letterhead> letterheadFor(CompanySettings s, {required bool bill}) async {
    final path = s.letterheadPath;
    final on = path != null && (bill ? s.letterheadOnBills : s.letterheadOnChallans);
    return Letterhead(
      image: on ? await letterheadImage(path) : null,
      topMm: s.letterheadTopMm,
      bottomMm: s.letterheadBottomMm,
    );
  }

  /// As a JPEG: a PNG letterhead makes every PDF take ~1 s longer to draw.
  Future<Uint8List> letterheadImage(String path) async =>
      _images[path] ??= await compute(asJpeg, await _client.storage.from('letterheads').download(path));

  /// The bill as printed: with the company details and letterhead it was
  /// saved with, or [settings] (default: today's) for a bill being typed.
  Future<Uint8List> billPdf(Bill b, {CompanySettings? settings}) async {
    final now = settings ?? await _settingsOrDefault();
    return buildBillPdf(b, settings: now, letterhead: await letterheadFor(b.company ?? now, bill: true));
  }

  /// A money receipt for [p], on the bill's letterhead.
  Future<Uint8List> receiptPdf(Bill b, BillPayment p) async {
    final now = await _settingsOrDefault();
    return buildReceiptPdf(b, p, settings: now, letterhead: await letterheadFor(b.company ?? now, bill: true));
  }

  /// A money receipt for an advance or old due payment, on today's letterhead.
  Future<Uint8List> ledgerReceiptPdf(HospitalClient c, LedgerEntry e) async {
    final now = await _settingsOrDefault();
    return buildLedgerReceiptPdf(e,
        clientName: c.name, clientAddress: c.address, settings: now, letterhead: await letterheadFor(now, bill: true),);
  }

  /// The client's ledger as a statement, on today's letterhead.
  Future<Uint8List> statementPdf(HospitalClient c, ClientLedger ledger) async {
    final now = await _settingsOrDefault();
    return buildStatementPdf(c, ledger, settings: now, letterhead: await letterheadFor(now, bill: true));
  }

  /// The challan as printed, on today's letterhead if it's on for challans.
  Future<Uint8List> challanPdf(DeliveryChallan c) async =>
      buildChallanPdf(c, letterhead: await letterheadFor(await _settingsOrDefault(), bill: false));

  /// Admins: stores a letterhead image under a new name; returns its path.
  Future<String> uploadLetterhead(Uint8List bytes, {required bool png}) async {
    final path = 'letterhead_${DateTime.now().millisecondsSinceEpoch}.${png ? 'png' : 'jpg'}';
    await _client.storage.from('letterheads').uploadBinary(
          path,
          bytes,
          fileOptions: FileOptions(contentType: png ? 'image/png' : 'image/jpeg'),
        );
    _images[path] = bytes;
    return path;
  }
}

/// [bytes] as a JPEG on white (JPEGs have no see-through parts); a JPEG
/// or anything unreadable comes back as it was.
Uint8List asJpeg(Uint8List bytes) {
  final isJpeg = bytes.length > 2 && bytes[0] == 0xFF && bytes[1] == 0xD8;
  final picture = isJpeg ? null : img.decodeImage(bytes);
  if (picture == null) return bytes;
  final white = img.Image(width: picture.width, height: picture.height)..clear(img.ColorRgb8(255, 255, 255));
  return img.encodeJpg(img.compositeImage(white, picture), quality: 90);
}
