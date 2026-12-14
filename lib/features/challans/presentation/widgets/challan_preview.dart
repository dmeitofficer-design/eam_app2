// lib/features/challans/presentation/widgets/challan_preview.dart
//
// The live PDF of a challan that is still being typed.

import 'package:flutter/material.dart';
import '../../../../shared/widgets/live_pdf_preview.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../bills/data/repositories/bills_repository.dart';
import '../../data/models/delivery_challan.dart';

class ChallanPreview extends StatelessWidget {
  const ChallanPreview({super.key, required this.draft});

  /// The challan as typed right now.
  final DeliveryChallan Function() draft;

  @override
  Widget build(BuildContext context) =>
      LivePdfPreview(
        snapshot: () => draft().toPayload(),
        // With the letterhead, when it's on for challans.
        build: () => context.read<BillsRepository>().challanPdf(draft()),
      );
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
