// lib/shared/widgets/section_header.dart

import 'package:flutter/material.dart';
import '../../core/theme/design_type.dart';

/// Title above a card on the client page, with its button on the right.
class SectionHeader extends StatelessWidget {
  const SectionHeader({super.key, required this.title, this.note, this.trailing});
  final String title;
  final String? note;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: ConstrainedBox(
          constraints: const BoxConstraints(minHeight: 40),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  spacing: 4,
                  children: [
                    Text(title, style: DesignType.elms(18, DesignInk.primary, FontWeight.w600)),
                    if (note != null) Text(note!, style: DesignType.elms(14, DesignInk.subtitle, FontWeight.w400)),
                  ],
                ),
              ),
              if (trailing != null) trailing!,
            ],
          ),
        ),
      );
}
