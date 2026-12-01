// lib/core/shell/sub_page.dart
//
// Back navigation for pages that open on top of a tab (Approvals, Users,
// Trash, Notifications, Device Security…): back returns to the screen they
// were opened from, and to the side menu when they were opened from it.

import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

import 'side_menu.dart';

/// go_router `extra` of a page pushed from the side menu.
const fromMenu = 'from-menu';

/// The back button of a sub page: the previous screen, or the dashboard
/// when the page was opened directly (a link, a bottom tab).
void goBack(BuildContext context) {
  final nav = Navigator.of(context);
  if (nav.canPop()) {
    nav.maybePop();
  } else {
    context.go('/dashboard');
  }
}

/// Back button for AppBars, wired to [goBack].
class SubPageBackButton extends StatelessWidget {
  const SubPageBackButton({super.key, this.color});
  final Color? color;

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: 'Back',
        icon: Icon(Icons.arrow_back_rounded, color: color),
        onPressed: () => goBack(context),
      );
}

/// Reopens the side menu once a page opened from it is closed, whether by
/// its back button or the system back gesture.
class MenuReturnScope extends StatelessWidget {
  const MenuReturnScope({super.key, required this.child});
  final Widget child;

  @override
  Widget build(BuildContext context) {
    if (GoRouterState.of(context).extra != fromMenu) return child;
    final root = Navigator.of(context, rootNavigator: true).context;
    return PopScope(
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) return;
        // After this pop has finished, not during it.
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (root.mounted) showSideMenu(root);
        });
      },
      child: child,
    );
  }
}
