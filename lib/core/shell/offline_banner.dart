// lib/core/shell/offline_banner.dart

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:intl/intl.dart';

import '../../features/clients/presentation/bloc/clients_bloc.dart';
import '../../features/dashboard/presentation/bloc/dashboard_bloc.dart';
import '../../features/engineers/presentation/bloc/engineers_bloc.dart';
import '../cache/offline_cache.dart';
import '../theme/design_type.dart';

/// Strip above the bottom bar while the server can't be reached: says the
/// app is showing saved data and from when. Reloads the main lists as soon
/// as the connection is back.
class OfflineBanner extends StatefulWidget {
  const OfflineBanner({super.key});

  @override
  State<OfflineBanner> createState() => _OfflineBannerState();
}

class _OfflineBannerState extends State<OfflineBanner> {
  bool _wasOnline = OfflineCache.online.value;
  bool _retrying = false;

  @override
  void initState() {
    super.initState();
    OfflineCache.online.addListener(_onChanged);
  }

  @override
  void dispose() {
    OfflineCache.online.removeListener(_onChanged);
    super.dispose();
  }

  void _onChanged() {
    final online = OfflineCache.online.value;
    if (online && !_wasOnline && mounted) _reload();
    _wasOnline = online;
  }

  /// Any of these reaching the server flips the banner off.
  void _reload() {
    context.read<DashboardBloc>().add(const DashboardFetchRequested(forceRefresh: true));
    context.read<ClientsBloc>().add(const ClientsFetchRequested(forceRefresh: true));
    context.read<EngineersBloc>().add(const EngineersFetchAll());
  }

  Future<void> _retry() async {
    unawaited(HapticFeedback.lightImpact());
    setState(() => _retrying = true);
    _reload();
    await Future<void>.delayed(const Duration(seconds: 2));
    if (mounted) setState(() => _retrying = false);
  }

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<bool>(
      valueListenable: OfflineCache.online,
      builder: (context, online, _) {
        final sync = OfflineCache.lastSync;
        final when = sync == null ? '' : ' from ${DateFormat('d MMM, h:mm a').format(sync)}';
        return AnimatedSize(
          duration: const Duration(milliseconds: 250),
          curve: Curves.easeOutCubic,
          child: online
              ? const SizedBox(width: double.infinity)
              : Semantics(
                  liveRegion: true,
                  child: Container(
                    width: double.infinity,
                    margin: const EdgeInsets.fromLTRB(4, 0, 4, 4),
                    padding: const EdgeInsets.fromLTRB(12, 6, 4, 6),
                    decoration: BoxDecoration(
                      color: const Color(0xFF58595B),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Row(
                      children: [
                        const Icon(Icons.cloud_off_rounded, color: Colors.white, size: 18),
                        const SizedBox(width: 10),
                        Expanded(
                          child: Text(
                            'Offline · showing saved data$when',
                            maxLines: 2,
                            overflow: TextOverflow.ellipsis,
                            style: DesignType.elms(12.5, Colors.white, FontWeight.w400),
                          ),
                        ),
                        TextButton(
                          onPressed: _retrying ? null : _retry,
                          style: TextButton.styleFrom(foregroundColor: Colors.white),
                          child: _retrying
                              ? const SizedBox.square(
                                  dimension: 16,
                                  child: CircularProgressIndicator(strokeWidth: 2, color: Colors.white),
                                )
                              : const Text('Retry'),
                        ),
                      ],
                    ),
                  ),
                ),
        );
      },
    );
  }
}
