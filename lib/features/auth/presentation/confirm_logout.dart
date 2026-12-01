// lib/features/auth/presentation/confirm_logout.dart

import 'package:flutter/material.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import '../../../shared/widgets/confirm_dialog.dart';
import 'bloc/auth_bloc.dart';

/// Asks before logging out; every logout button goes through here.
Future<void> confirmLogout(BuildContext context) async {
  final auth = context.read<AuthBloc>();
  final ok = await ConfirmDialog.show(
    context,
    title: 'Log out?',
    message: 'You will need your password to sign in again. '
        'Data saved on this device for offline use is removed.',
    confirmLabel: 'Log out',
    destructive: true,
    icon: Icons.logout_rounded,
  );
  if (ok) auth.add(AuthLogoutRequested());
}
