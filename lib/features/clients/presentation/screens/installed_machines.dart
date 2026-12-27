// lib/features/clients/presentation/screens/installed_machines.dart
//
// Client detail screen: the machines, each with its warranty drawn from
// installation to expiry on one shared scale of years.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:intl/intl.dart' show DateFormat;
import '../../../../core/theme/app_theme.dart';
import '../../../../core/theme/design_type.dart';
import '../../../../shared/widgets/design_kit.dart';
import '../../../../shared/widgets/document_list.dart';
import '../../../approvals/data/models/approval_status.dart';
import '../../../machines/data/models/installed_machine.dart';

/// "2 of 3 under warranty"
String warrantySummary(List<InstalledMachine> machines) =>
    '${machines.where((m) => m.isWarrantyActive).length} of ${machines.length} under warranty';

/// "15 months left", with its colour.
(String, Color) warrantyStatus(InstalledMachine m) {
  if (m.warrantyPeriod <= 0) return ('No warranty', DesignInk.subtitle);
  if (!m.isWarrantyActive) return ('Warranty expired', DesignLook.dangerText);
  final days = m.warrantyLeftDays, months = m.warrantyLeftMonths;
  if (m.isWarrantyExpiringSoon) {
    return (days == 0 ? 'Ends today' : '$days ${days == 1 ? 'day' : 'days'} left', DesignLook.warnText);
  }
  return ('$months months left', DesignInk.primary);
}

Widget _axis(BuildContext context, WarrantyScale scale) => SizedBox(
      height: 20,
      width: double.infinity,
      child: CustomPaint(
        painter: _AxisPainter(
          scale,
          DesignType.elms(12, DesignInk.subtitle, FontWeight.w400).copyWith(fontFeatures: tabularFigures),
          DesignType.elms(12, DesignInk.primary, FontWeight.w600),
          MediaQuery.textScalerOf(context),
        ),
      ),
    );

Widget _line(InstalledMachine m, WarrantyScale scale, double height) => SizedBox(
      height: height,
      width: double.infinity,
      child: CustomPaint(
        painter: _WarrantyPainter(
          scale: scale,
          from: m.installationDate,
          to: m.warrantyExpiryDate,
          left: m.isWarrantyExpiringSoon ? DesignLook.warnText : DesignLook.link,
          ink: DesignInk.primary,
        ),
      ),
    );

/// One machine's warranty on its own years, for the machine page.
class WarrantyTimeline extends StatelessWidget {
  const WarrantyTimeline(this.machine, {super.key});
  final InstalledMachine machine;

  @override
  Widget build(BuildContext context) {
    final scale = WarrantyScale.of([machine], DateTime.now());
    return Column(children: [_axis(context, scale), _line(machine, scale, 28)]);
  }
}

class InstalledMachines extends StatelessWidget {
  const InstalledMachines({super.key, required this.machines, required this.clientId});
  final List<InstalledMachine> machines;
  final String clientId;

  @override
  Widget build(BuildContext context) {
    final scale = WarrantyScale.of(machines, DateTime.now());
    return LayoutBuilder(
      builder: (context, box) {
        final wide = box.maxWidth >= 640;
        return DesignCard(
          padding: EdgeInsets.zero,
          child: Column(
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(AppSpacing.md, AppSpacing.sm, AppSpacing.md, AppSpacing.xxs),
                child: _columns(wide, const SizedBox.shrink(), _axis(context, scale), const SizedBox.shrink()),
              ),
              for (final m in machines) ...[
                Divider(height: 1, indent: 16, endIndent: 16, color: DesignLook.hairline),
                InkWell(
                  onTap: () => context.push('/clients/$clientId/machine/${m.id}'),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: AppSpacing.md, vertical: AppSpacing.sm),
                    child: _machine(m, scale, wide),
                  ),
                ),
              ],
            ],
          ),
        );
      },
    );
  }

  Widget _columns(bool wide, Widget text, Widget line, Widget status) => wide
      ? Row(
          children: [
            Expanded(flex: 4, child: text),
            const SizedBox(width: AppSpacing.md),
            Expanded(flex: 5, child: line),
            const SizedBox(width: AppSpacing.md),
            SizedBox(width: 116, child: Align(alignment: Alignment.centerRight, child: status)),
          ],
        )
      : line;

  Widget _machine(InstalledMachine m, WarrantyScale scale, bool wide) {
    final fmt = DateFormat('d MMM yyyy');
    final small = DesignType.elms(14, DesignInk.subtitle, FontWeight.w400).copyWith(height: 1.35);
    String count(int n, String one) => '$n $one${n == 1 ? '' : 's'}';
    final warranty = warrantyStatus(m);
    final status = Column(
      crossAxisAlignment: CrossAxisAlignment.end,
      mainAxisSize: MainAxisSize.min,
      spacing: 4,
      children: [
        DocStatus(warranty),
        if (m.approvalStatus == ApprovalStatus.pending) DocStatus(('Pending', DesignLook.warnText)),
        if (m.approvalStatus == ApprovalStatus.rejected) DocStatus(('Rejected', DesignLook.dangerText)),
      ],
    );
    final text = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      spacing: 4,
      children: [
        Text('${m.brand} ${m.model}', style: DesignType.elms(16, DesignInk.primary, FontWeight.w500)),
        Text(
          [
            m.machineType.label,
            if (m.engineers.isNotEmpty) count(m.engineers.length, 'engineer'),
            if (m.parts.isNotEmpty) count(m.parts.length, 'part'),
          ].join(' · '),
          style: small,
        ),
        Text(
          m.warrantyPeriod <= 0
              ? 'Installed ${fmt.format(m.installationDate)}'
              : '${fmt.format(m.installationDate)} to ${fmt.format(m.warrantyExpiryDate)}',
          style: small.copyWith(fontFeatures: tabularFigures),
        ),
      ],
    );
    final line = _line(m, scale, wide ? 48 : 20);
    if (wide) return _columns(true, text, line, status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: AppSpacing.xs,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: text),
            const SizedBox(width: AppSpacing.md),
            ConstrainedBox(constraints: const BoxConstraints(maxWidth: 132), child: status)
          ],
        ),
        line,
      ],
    );
  }
}

/// Whole years that hold every warranty and today.
class WarrantyScale {
  const WarrantyScale(this.firstYear, this.endYear, this.today);

  factory WarrantyScale.of(List<InstalledMachine> machines, DateTime today) {
    var first = today.year, last = today.year;
    for (final m in machines) {
      if (m.installationDate.year < first) first = m.installationDate.year;
      if (m.warrantyExpiryDate.year > last) last = m.warrantyExpiryDate.year;
    }
    return WarrantyScale(first, last + 1, today);
  }

  final int firstYear;

  /// The scale ends on 1 January of this year.
  final int endYear;
  final DateTime today;

  /// 0 at the left edge, 1 at the right.
  double at(DateTime d) {
    final start = DateTime(firstYear);
    return (d.difference(start).inHours / DateTime(endYear).difference(start).inHours).clamp(0.0, 1.0);
  }

  /// Years between two marks, so labels keep [gap] pixels on [width].
  int step(double width, double gap) => (gap * (endYear - firstYear) / width).ceil().clamp(1, 1000);
}

class _AxisPainter extends CustomPainter {
  _AxisPainter(this.scale, this.years, this.now, this.scaler);
  final WarrantyScale scale;
  final TextStyle years;
  final TextStyle now;
  final TextScaler scaler;

  @override
  void paint(Canvas canvas, Size size) {
    TextPainter text(String s, TextStyle style) =>
        TextPainter(text: TextSpan(text: s, style: style), textDirection: TextDirection.ltr, textScaler: scaler)
          ..layout();
    final today = text('Today', now);
    final x = (scale.at(scale.today) * size.width - today.width / 2).clamp(0.0, size.width - today.width);
    today.paint(canvas, Offset(x, (size.height - today.height) / 2));

    final step = scale.step(size.width, scaler.scale(44));
    for (var y = scale.firstYear; y < scale.endYear; y += step) {
      final label = text('$y', years);
      final at = scale.at(DateTime(y)) * size.width;
      // A year that would touch "Today" or the edge is left out.
      if (at + label.width + 6 > x && at < x + today.width + 6) continue;
      if (at + label.width > size.width) continue;
      label.paint(canvas, Offset(at, (size.height - label.height) / 2));
    }
  }

  @override
  bool shouldRepaint(_AxisPainter old) =>
      old.scale.today != scale.today || old.years != years || old.now != now || old.scaler != scaler;
}

class _WarrantyPainter extends CustomPainter {
  _WarrantyPainter({
    required this.scale,
    required this.from,
    required this.to,
    required this.left,
    required this.ink,
  });
  final WarrantyScale scale;
  final DateTime from;
  final DateTime to;

  /// Colour of the time still under warranty; time already gone is grey.
  final Color left;
  final Color ink;

  static const _bar = 8.0;

  @override
  void paint(Canvas canvas, Size size) {
    double x(DateTime d) => scale.at(d) * size.width;
    final mid = size.height / 2;
    final grid = Paint()..color = ink.withValues(alpha: 0.10);
    final step = scale.step(size.width, 44);
    for (var y = scale.firstYear; y < scale.endYear; y += step) {
      canvas.drawRect(Rect.fromLTWH(x(DateTime(y)), 0, 1, size.height), grid);
    }

    const round = Radius.circular(4);
    void bar(double a, double b, Color color, {bool start = false, bool end = false}) => canvas.drawRRect(
          RRect.fromLTRBAndCorners(
            a,
            mid - _bar / 2,
            b < a + 2 ? a + 2 : b,
            mid + _bar / 2,
            topLeft: start ? round : Radius.zero,
            bottomLeft: start ? round : Radius.zero,
            topRight: end ? round : Radius.zero,
            bottomRight: end ? round : Radius.zero,
          ),
          Paint()..color = color,
        );
    final a = x(from), b = x(to), now = x(scale.today);
    final gone = ink.withValues(alpha: 0.42);
    if (!to.isAfter(scale.today)) {
      bar(a, b, gone, start: true, end: true);
    } else if (from.isAfter(scale.today)) {
      bar(a, b, left, start: true, end: true);
    } else {
      bar(a, now - 2, gone, start: true);
      bar(now + 2, b, left, end: true);
    }
    canvas.drawRect(Rect.fromLTWH(now - 0.75, 0, 1.5, size.height), Paint()..color = ink);
  }

  @override
  bool shouldRepaint(_WarrantyPainter old) =>
      old.scale.today != scale.today || old.from != from || old.to != to || old.left != left || old.ink != ink;
}
