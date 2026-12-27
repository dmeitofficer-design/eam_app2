// lib/shared/widgets/client_tag.dart

import 'package:flutter/material.dart';
import '../../core/theme/design_type.dart';
import 'document_list.dart' show tabularFigures;

/// A client's ID or a machine's serial number, drawn as the service tag on a
/// machine: a small plate with a rivet hole.
class ClientTag extends StatelessWidget {
  const ClientTag(this.code, {super.key});
  final String code;

  @override
  Widget build(BuildContext context) {
    final edge = DesignInk.primary.withValues(alpha: 0.32);
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 2),
      decoration: BoxDecoration(borderRadius: BorderRadius.circular(4), border: Border.all(color: edge)),
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Container(
            width: 5,
            height: 5,
            margin: const EdgeInsets.only(right: 5),
            decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: edge)),
          ),
          Flexible(
            child: Text(
              code,
              style: DesignType.elms(13, DesignInk.primary, FontWeight.w500)
                  .copyWith(fontFeatures: tabularFigures, letterSpacing: 0.2),
            ),
          ),
        ],
      ),
    );
  }
}
