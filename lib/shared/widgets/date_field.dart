// lib/shared/widgets/date_field.dart

import 'package:flutter/material.dart';
import '../../features/bills/data/models/bill.dart' show billDate;

/// Tap to pick a date, up to [lastDate] (default: today). Picked, not typed: a typed date
/// is lost unless Enter is pressed.
class DateField extends StatelessWidget {
  const DateField({super.key, required this.label, required this.date, required this.onChanged, this.lastDate});
  final String label;
  final DateTime date;
  final ValueChanged<DateTime> onChanged;
  final DateTime? lastDate;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: () async {
          final d = await showDatePicker(
            context: context,
            initialDate: date,
            firstDate: DateTime(2000),
            lastDate: lastDate ?? DateTime.now(),
          );
          if (d != null && context.mounted) onChanged(d);
        },
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            suffixIcon: const Icon(Icons.calendar_today_rounded, size: 18),
          ),
          child: Text(billDate(date)),
        ),
      );
}
