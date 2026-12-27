// lib/features/notifications/presentation/notifications_cubit.dart

import 'dart:async';
import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show RealtimeChannel;
import '../../approvals/data/repositories/approvals_repository.dart';
import '../../auth/data/models/user_profile.dart';
import '../../auth/presentation/bloc/auth_bloc.dart';
import '../data/notifications_repository.dart';

class NotificationsState extends Equatable {
  const NotificationsState({
    this.items = const [],
    this.awaitingReview = 0,
  });

  final List<AppNotification> items;

  /// Submissions / deletion requests waiting for this admin (0 otherwise).
  final int awaitingReview;

  int get unread => items.where((n) => !n.isRead).length;

  @override
  List<Object?> get props => [items, awaitingReview];
}

/// Unread items not seen before. None on the first load ([seen] is null):
/// that is the backlog, already shown by the badge.
List<AppNotification> newArrivals(Set<String>? seen, List<AppNotification> items) =>
    seen == null ? const [] : [for (final n in items) if (!n.isRead && !seen.contains(n.id)) n];

/// Keeps the inbox current while someone is signed in: Realtime refreshes it
/// the moment a row arrives, polling covers a dropped connection.
class NotificationsCubit extends Cubit<NotificationsState> {
  NotificationsCubit({
    required NotificationsRepository repository,
    required ApprovalsRepository approvals,
    required AuthBloc authBloc,
    this.onArrived,
  })  : _repo = repository,
        _approvals = approvals,
        super(const NotificationsState()) {
    _onAuth(authBloc.state);
    _authSub = authBloc.stream.listen(_onAuth);
  }

  static const _pollInterval = Duration(seconds: 30);

  /// New inbox items since the last refresh, e.g. to raise system notifications.
  final void Function(List<AppNotification> items)? onArrived;

  final NotificationsRepository _repo;
  final ApprovalsRepository _approvals;
  late final StreamSubscription<AuthState> _authSub;
  Timer? _timer;
  RealtimeChannel? _channel;
  Set<String>? _seen;
  UserProfile? _profile;

  /// Swiped away; a refresh that started before the delete must not bring
  /// them back.
  final _cleared = <String>{};

  void _onAuth(AuthState auth) {
    final profile = auth is AuthAuthenticated ? auth.profile : null;
    if (profile?.id == _profile?.id && profile?.role == _profile?.role) return;
    _profile = profile;
    _timer?.cancel();
    _unwatch();
    _seen = null;
    if (profile == null) {
      emit(const NotificationsState());
      return;
    }
    refresh();
    _timer = Timer.periodic(_pollInterval, (_) => refresh());
    _channel = _repo.watchInserts(profile.id, refresh);
  }

  void _unwatch() {
    final channel = _channel;
    _channel = null;
    if (channel != null) _repo.unwatch(channel).ignore();
  }

  Future<void> refresh() async {
    final profile = _profile;
    if (profile == null) return;
    try {
      final items = await _repo.fetchRecent();
      if (_profile?.id != profile.id) return;
      // No await between reading and updating _seen, so overlapping
      // refreshes (Realtime + poll) never report the same item twice.
      final fresh = newArrivals(_seen, items);
      _seen = {...?_seen, ...items.map((n) => n.id)};
      if (fresh.isNotEmpty) onArrived?.call(fresh);
      final awaiting = profile.isAdmin
          ? await _approvals.countAwaitingReview(superAdmin: profile.isSuperAdmin)
          : 0;
      if (!isClosed && _profile?.id == profile.id) {
        emit(NotificationsState(
          items: [for (final n in items) if (!_cleared.contains(n.id)) n],
          awaitingReview: awaiting,
        ));
      }
    } catch (_) {
      // Offline or signed out mid-request: keep what we have, retry next tick.
    }
  }

  Future<void> markRead(AppNotification n) async {
    if (n.isRead) return;
    emit(NotificationsState(
      items: [
        for (final item in state.items)
          item.id == n.id
              ? AppNotification(
                  id: item.id,
                  title: item.title,
                  body: item.body,
                  link: item.link,
                  isRead: true,
                  createdAt: item.createdAt,
                )
              : item,
      ],
      awaitingReview: state.awaitingReview,
    ));
    try {
      await _repo.markRead(n.id);
    } catch (_) {}
  }

  Future<void> markAllRead() async {
    await _repo.markAllRead();
    await refresh();
  }

  /// Removes one at once; it comes back when the server can't delete it.
  Future<void> clear(AppNotification n) async {
    _cleared.add(n.id);
    emit(NotificationsState(
      items: [for (final item in state.items) if (item.id != n.id) item],
      awaitingReview: state.awaitingReview,
    ));
    try {
      await _repo.clear(n.id);
    } catch (_) {
      _cleared.remove(n.id);
      if (!isClosed && !state.items.any((item) => item.id == n.id)) {
        emit(NotificationsState(
          items: [...state.items, n]..sort((a, b) => b.createdAt.compareTo(a.createdAt)),
          awaitingReview: state.awaitingReview,
        ));
      }
      rethrow;
    }
  }

  Future<void> clearAll() async {
    await _repo.clearAll();
    await refresh();
  }

  @override
  Future<void> close() {
    _timer?.cancel();
    _unwatch();
    _authSub.cancel();
    return super.close();
  }
}
