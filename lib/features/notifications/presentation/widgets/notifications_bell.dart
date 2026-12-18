import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/di/injection.dart';
import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../cubits/notifications_cubit.dart';

/// The bell in the Feed header, next to search, with the unread count.
/// The feed tab is always mounted, so this is also where the count refreshes
/// when the app comes back to the foreground.
class NotificationsBell extends StatefulWidget {
  const NotificationsBell({super.key});

  @override
  State<NotificationsBell> createState() => _NotificationsBellState();
}

class _NotificationsBellState extends State<NotificationsBell>
    with WidgetsBindingObserver {
  final NotificationsCubit _cubit = sl<NotificationsCubit>();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _cubit.refresh();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _cubit.refresh();
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return BlocBuilder<NotificationsCubit, NotificationsState>(
      bloc: _cubit,
      builder: (context, state) {
        final count = state.unread;
        return IconButton(
          tooltip:
              count == 0 ? 'Notifications' : 'Notifications, $count unread',
          onPressed: () => context.push(AppRoutes.notifications),
          icon: Badge(
            isLabelVisible: count > 0,
            backgroundColor: palette.accent,
            label: Text(count > 99 ? '99+' : '$count'),
            child: const Icon(Icons.notifications_none_rounded),
          ),
        );
      },
    );
  }
}
