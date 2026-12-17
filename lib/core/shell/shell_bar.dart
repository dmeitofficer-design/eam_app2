// lib/core/shell/shell_bar.dart
//
// One header per page: pages in the shell hand their back button, title
// and actions to the shell's top bar instead of drawing a second bar.
// Outside the shell (full-window forms) ShellBar is a plain AppBar.

import 'package:flutter/material.dart';

class ShellHeaderData {
  const ShellHeaderData(this.owner, {this.leading, this.title, this.actions = const []});
  final Object owner;
  final Widget? leading;
  final Widget? title;
  final List<Widget> actions;
}

/// What the top page wants in the shell's top bar; null: the section title only.
final shellHeader = ValueNotifier<ShellHeaderData?>(null);

/// Marks pages that are inside the shell.
class ShellScope extends InheritedWidget {
  const ShellScope({super.key, required super.child});

  static bool inShell(BuildContext context) => context.getInheritedWidgetOfExactType<ShellScope>() != null;

  @override
  bool updateShouldNotify(ShellScope oldWidget) => false;
}

/// Puts [leading], [title] and [actions] in the shell's top bar while its
/// page is the top one; draws nothing itself. A back button is added when
/// the page can go back and no [leading] is given.
class ShellHeaderSlot extends StatefulWidget {
  const ShellHeaderSlot({super.key, this.leading, this.title, this.actions = const []});
  final Widget? leading;
  final Widget? title;
  final List<Widget> actions;

  @override
  State<ShellHeaderSlot> createState() => _ShellHeaderSlotState();
}

class _ShellHeaderSlotState extends State<ShellHeaderSlot> {
  @override
  Widget build(BuildContext context) {
    if (ModalRoute.of(context)?.isCurrent ?? true) {
      final nav = Navigator.of(context);
      final data = ShellHeaderData(
        this,
        leading: widget.leading ?? (nav.canPop() ? BackButton(onPressed: () => nav.maybePop()) : null),
        title: widget.title,
        actions: widget.actions,
      );
      // After this frame: the top bar can't be rebuilt while this page builds.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) shellHeader.value = data;
      });
    } else {
      // Covered by a page without a slot (a form): its buttons must go.
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (shellHeader.value?.owner == this) shellHeader.value = null;
      });
    }
    return const SizedBox.shrink();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (shellHeader.value?.owner == this) shellHeader.value = null;
    });
    super.dispose();
  }
}

/// Drop-in for AppBar on pages that open inside the shell.
class ShellBar extends StatelessWidget implements PreferredSizeWidget {
  const ShellBar({super.key, this.leading, this.title, this.actions, this.bottom});
  final Widget? leading;
  final Widget? title;
  final List<Widget>? actions;
  final PreferredSizeWidget? bottom;

  @override
  Size get preferredSize => Size.fromHeight(kToolbarHeight + (bottom?.preferredSize.height ?? 0));

  @override
  Widget build(BuildContext context) {
    if (!ShellScope.inShell(context)) {
      return AppBar(leading: leading, title: title, actions: actions, bottom: bottom);
    }
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        ShellHeaderSlot(leading: leading, title: title, actions: actions ?? const []),
        if (bottom != null) bottom!,
      ],
    );
  }
}
