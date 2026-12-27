// lib/core/shell/section_wheel.dart

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:go_router/go_router.dart';

import '../../shared/widgets/design_kit.dart';
import '../theme/design_type.dart';
import 'app_header.dart' show headerCyan;

/// A page the wheel can open: (label, path, open now).
typedef WheelPage = (String, String, bool);

/// Hold [builder]'s widget and slide up or down: a small wheel of [pages]
/// turns with the finger, and the one in the middle goes to [onPick] on
/// release. The page open now is not picked again. A tap still reaches the
/// widget itself.
class HoldWheel extends StatefulWidget {
  const HoldWheel({super.key, required this.pages, required this.onPick, required this.builder, this.above = false});
  final List<WheelPage> pages;
  final ValueChanged<String> onPick;

  /// Gets the label in the middle of the wheel, null while not held.
  final Widget Function(BuildContext context, String? picked) builder;

  /// The wheel opens over the widget, for the bottom bar; otherwise under it.
  final bool above;

  @override
  State<HoldWheel> createState() => _HoldWheelState();
}

class _HoldWheelState extends State<HoldWheel> {
  static const _extent = 40.0;
  static const _width = 190.0;

  FixedExtentScrollController? _wheel;
  OverlayEntry? _entry;
  int _picked = 0;

  /// While held: the pages as they were when the hold began.
  List<WheelPage> _held = const [];

  void _start(LongPressStartDetails _) {
    _held = widget.pages;
    final open = _held.indexWhere((s) => s.$3);
    _picked = open < 0 ? 0 : open;
    final box = context.findRenderObject()! as RenderBox;
    final overlay = Overlay.of(context);
    final screen = overlay.context.findRenderObject()! as RenderBox;
    final at = box.localToGlobal(Offset.zero, ancestor: screen);
    final wheel = _wheel = FixedExtentScrollController(initialItem: _picked);
    HapticFeedback.mediumImpact();
    overlay.insert(
      _entry = OverlayEntry(
        builder: (_) => widget.above
            ? Positioned(
                left: (at.dx + (box.size.width - _width) / 2).clamp(8.0, screen.size.width - _width - 8),
                // Clear of the thumb, which slides up from the button.
                bottom: screen.size.height - at.dy + 56,
                child: _card(wheel),
              )
            : Positioned(left: at.dx, top: at.dy + box.size.height + 10, child: _card(wheel)),
      ),
    );
    setState(() {});
  }

  /// The wheel follows the finger. It loops, so every page can be reached in
  /// one direction, from the top and from the bottom edge of the screen.
  void _move(LongPressMoveUpdateDetails d) {
    final wheel = _wheel;
    if (wheel != null && wheel.hasClients) wheel.jumpTo(wheel.initialItem * _extent - d.offsetFromOrigin.dy);
  }

  void _end(LongPressEndDetails _) {
    if (_entry == null) return;
    final (_, path, open) = _held[_picked];
    setState(_close);
    if (!open) widget.onPick(path);
  }

  void _close() {
    _entry?.remove();
    _entry?.dispose();
    _entry = null;
    // Its wheel is still on screen until the next frame.
    final wheel = _wheel;
    _wheel = null;
    if (wheel != null) WidgetsBinding.instance.addPostFrameCallback((_) => wheel.dispose());
  }

  @override
  void dispose() {
    _close();
    super.dispose();
  }

  Widget _card(FixedExtentScrollController wheel) => IgnorePointer(
        child: Material(
          color: DesignLook.surface,
          elevation: 8,
          borderRadius: BorderRadius.circular(16),
          clipBehavior: Clip.antiAlias,
          child: SizedBox(
            width: _width,
            height: _extent * 3,
            child: Stack(
              children: [
                Center(child: Container(height: _extent, color: headerCyan.withValues(alpha: 0.14))),
                ListWheelScrollView.useDelegate(
                  controller: wheel,
                  itemExtent: _extent,
                  diameterRatio: 1.6,
                  overAndUnderCenterOpacity: 0.45,
                  onSelectedItemChanged: (i) {
                    HapticFeedback.selectionClick();
                    setState(() => _picked = i);
                  },
                  childDelegate: ListWheelChildLoopingListDelegate(
                    children: [
                      for (final (label, _, _) in _held)
                        Center(child: Text(label, style: DesignType.elms(19, DesignInk.primary, FontWeight.w600))),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      );

  @override
  Widget build(BuildContext context) => Listener(
        // The system took the touch (a call, the notification shade): no switch.
        onPointerCancel: (_) {
          if (_entry != null) setState(_close);
        },
        child: GestureDetector(
          onLongPressStart: _start,
          onLongPressMoveUpdate: _move,
          onLongPressEnd: _end,
          child: widget.builder(context, _entry == null ? null : _held[_picked].$1),
        ),
      );
}

/// The Portal section name in the phone's header: tap for a menu of the
/// sections, or hold for their wheel.
class SectionWheel extends StatelessWidget {
  const SectionWheel({super.key, required this.title, required this.sections, required this.style});
  final String title;
  final List<WheelPage> sections;
  final TextStyle style;

  @override
  Widget build(BuildContext context) => HoldWheel(
        pages: sections,
        onPick: (path) => context.go(path),
        builder: (context, picked) => PopupMenuButton<String>(
          // No tooltip: it would open on the same hold.
          tooltip: '',
          position: PopupMenuPosition.under,
          onSelected: (path) => context.go(path),
          itemBuilder: (_) => [
            for (final (label, path, on) in sections)
              PopupMenuItem(
                value: path,
                enabled: !on,
                child: Text(label, style: TextStyle(fontWeight: on ? FontWeight.w800 : null)),
              ),
          ],
          child: Semantics(
            button: true,
            hint: 'Portal section. Hold and slide up or down to switch.',
            child: Padding(
              padding: const EdgeInsets.symmetric(vertical: 8),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Flexible(
                    child: Text(picked ?? title, maxLines: 1, overflow: TextOverflow.ellipsis, style: style),
                  ),
                  const SizedBox(width: 2),
                  const Icon(Icons.unfold_more_rounded, size: 20, color: headerCyan),
                ],
              ),
            ),
          ),
        ),
      );
}
