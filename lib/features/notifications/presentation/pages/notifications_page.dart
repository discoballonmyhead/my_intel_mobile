import 'package:material_ui/material_ui.dart';
import 'package:flutter_bloc/flutter_bloc.dart';
import 'package:go_router/go_router.dart';

import '../../../../core/router/app_routes.dart';
import '../../../../core/theme/app_colors.dart';
import '../../../../core/utils/date_x.dart';
import '../../../../core/widgets/user_avatar.dart';
import '../../domain/app_notification.dart';
import '../cubits/notifications_cubit.dart';

enum _Filter { all, mentions, follows }

/// Everything that happened to the user: likes, replies, reposts, follows,
/// mentions, messages and account updates. Grouped by Today / This week /
/// Earlier; unread rows are tinted with a dot. Opened from the Feed's bell.
class NotificationsPage extends StatefulWidget {
  const NotificationsPage({super.key});

  @override
  State<NotificationsPage> createState() => _NotificationsPageState();
}

class _NotificationsPageState extends State<NotificationsPage> {
  _Filter _filter = _Filter.all;

  @override
  void initState() {
    super.initState();
    context.read<NotificationsCubit>().refresh();
  }

  bool _keep(AppNotification n) => switch (_filter) {
        _Filter.all => true,
        _Filter.mentions => n.kind == NotificationKind.mention ||
            n.kind == NotificationKind.reply,
        _Filter.follows => n.kind == NotificationKind.follow,
      };

  void _open(BuildContext context, AppNotification n) {
    context.read<NotificationsCubit>().markRead(n);
    final postId = n.postId;
    final username = n.fromUsername;
    if (n.kind == NotificationKind.message) {
      context.go(AppRoutes.messages);
    } else if (postId != null) {
      context.push(AppRoutes.postFor(postId));
    } else if (username != null && username.isNotEmpty) {
      context.push(AppRoutes.channelFor(username));
    }
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    return BlocBuilder<NotificationsCubit, NotificationsState>(
      builder: (context, state) {
        final items = state.items.where(_keep).toList();
        return Scaffold(
          appBar: AppBar(
            title: const Text('Notifications'),
            centerTitle: true,
            actions: [
              if (state.unread > 0)
                TextButton(
                  onPressed: () =>
                      context.read<NotificationsCubit>().markAllRead(),
                  child: Text('Mark all read',
                      style: TextStyle(
                          color: palette.accent, fontWeight: FontWeight.w600)),
                ),
            ],
          ),
          body: Column(
            children: [
              _Filters(
                value: _filter,
                onChanged: (f) => setState(() => _filter = f),
              ),
              Expanded(
                child: RefreshIndicator(
                  onRefresh: () => context.read<NotificationsCubit>().refresh(),
                  child: !state.loaded
                      ? const Center(child: CircularProgressIndicator())
                      : items.isEmpty
                          ? _Empty(
                              failed: state.failure != null,
                              filtered: _filter != _Filter.all)
                          : ListView(
                              children: _rows(context, items),
                            ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }

  List<Widget> _rows(BuildContext context, List<AppNotification> items) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    String group(AppNotification n) {
      final t = n.createdAt.toLocal();
      if (!t.isBefore(today)) return 'Today';
      if (today.difference(DateTime(t.year, t.month, t.day)).inDays < 7) {
        return 'This week';
      }
      return 'Earlier';
    }

    final out = <Widget>[];
    String? last;
    for (final n in items) {
      final g = group(n);
      if (g != last) {
        out.add(_GroupLabel(g));
        last = g;
      }
      out.add(_NotificationRow(n, onTap: () => _open(context, n)));
    }
    return out;
  }
}

class _Filters extends StatelessWidget {
  const _Filters({required this.value, required this.onChanged});

  final _Filter value;
  final ValueChanged<_Filter> onChanged;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    const labels = {
      _Filter.all: 'All',
      _Filter.mentions: 'Mentions',
      _Filter.follows: 'Follows',
    };
    return Container(
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 12),
      decoration: BoxDecoration(
        border: Border(bottom: BorderSide(color: palette.border)),
      ),
      child: Row(
        children: [
          for (final f in _Filter.values) ...[
            if (f != _Filter.all) const SizedBox(width: 8),
            Expanded(
              child: Semantics(
                button: true,
                selected: f == value,
                child: Material(
                  color: f == value ? onSurface : palette.surface2,
                  borderRadius: BorderRadius.circular(99),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(99),
                    onTap: () => onChanged(f),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(vertical: 8),
                      child: Text(
                        labels[f]!,
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          fontSize: 14,
                          fontWeight:
                              f == value ? FontWeight.w600 : FontWeight.w500,
                          color: f == value
                              ? Theme.of(context).colorScheme.surface
                              : onSurface,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _GroupLabel extends StatelessWidget {
  const _GroupLabel(this.text);

  final String text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.fromLTRB(16, 14, 16, 6),
        child: Text(text,
            style: TextStyle(
                fontSize: 13,
                fontWeight: FontWeight.w700,
                color: context.palette.muted)),
      );
}

class _NotificationRow extends StatelessWidget {
  const _NotificationRow(this.n, {required this.onTap});

  final AppNotification n;
  final VoidCallback onTap;

  (IconData, Color) _badge(BuildContext context) {
    final p = context.palette;
    return switch (n.kind) {
      NotificationKind.like => (
          Icons.favorite_rounded,
          const Color(0xFFE05577)
        ),
      NotificationKind.reply => (Icons.mode_comment_rounded, p.accent),
      NotificationKind.repost => (Icons.repeat_rounded, p.verified),
      NotificationKind.follow => (Icons.person_add_alt_1_rounded, p.warn),
      NotificationKind.message => (Icons.mail_rounded, const Color(0xFFA78BFA)),
      NotificationKind.mention => (Icons.alternate_email_rounded, p.accent),
      NotificationKind.applicationApproved => (
          Icons.verified_rounded,
          p.verified
        ),
      NotificationKind.scoreOverride => (Icons.speed_rounded, p.accent),
      NotificationKind.other => (Icons.notifications_rounded, p.muted),
    };
  }

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final onSurface = Theme.of(context).colorScheme.onSurface;
    final (icon, color) = _badge(context);
    final name = n.fromUsername;
    final fromMint = n.kind.fromMint || name == null || name.isEmpty;
    final quote = n.postText?.trim();

    return Semantics(
      button: true,
      label: '${fromMint ? n.action : '$name ${n.action}'}'
          '${n.read ? '' : ', unread'}, ${n.createdAt.timeAgo}',
      excludeSemantics: true,
      child: InkWell(
        onTap: onTap,
        child: Container(
          color: n.read ? null : palette.accent.withValues(alpha: 0.05),
          padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              SizedBox(
                width: 8,
                child: n.read
                    ? null
                    : Padding(
                        padding: const EdgeInsets.only(top: 16),
                        child: Container(
                          width: 6,
                          height: 6,
                          decoration: BoxDecoration(
                              color: palette.accent, shape: BoxShape.circle),
                        ),
                      ),
              ),
              const SizedBox(width: 4),
              Stack(
                clipBehavior: Clip.none,
                children: [
                  fromMint
                      ? CircleAvatar(
                          radius: 20,
                          backgroundColor:
                              palette.verified.withValues(alpha: 0.14),
                          child: Icon(Icons.check_rounded,
                              color: palette.verified, size: 20),
                        )
                      : UserAvatar(name: name, radius: 20),
                  Positioned(
                    right: -4,
                    bottom: -4,
                    child: Container(
                      width: 20,
                      height: 20,
                      decoration: BoxDecoration(
                        color: color,
                        shape: BoxShape.circle,
                        border: Border.all(
                            color: Theme.of(context).colorScheme.surface,
                            width: 2),
                      ),
                      child: Icon(icon, size: 11, color: Colors.white),
                    ),
                  ),
                ],
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text.rich(
                      TextSpan(
                        style: TextStyle(
                            fontSize: 15, height: 1.35, color: onSurface),
                        children: fromMint
                            ? [
                                TextSpan(
                                    text: n.action,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                              ]
                            : [
                                TextSpan(
                                    text: name,
                                    style: const TextStyle(
                                        fontWeight: FontWeight.w700)),
                                TextSpan(text: ' ${n.action}'),
                              ],
                      ),
                    ),
                    if (quote != null && quote.isNotEmpty)
                      Padding(
                        padding: const EdgeInsets.only(top: 3),
                        child: Text(quote,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                                fontSize: 13.5, color: palette.muted)),
                      ),
                  ],
                ),
              ),
              const SizedBox(width: 8),
              Text(n.createdAt.timeAgo,
                  style: TextStyle(fontSize: 13, color: palette.muted)),
            ],
          ),
        ),
      ),
    );
  }
}

class _Empty extends StatelessWidget {
  const _Empty({required this.failed, required this.filtered});

  final bool failed;
  final bool filtered;

  @override
  Widget build(BuildContext context) {
    final palette = context.palette;
    final (title, body) = failed
        ? ('Couldn’t load notifications', 'Pull down to try again.')
        : filtered
            ? ('Nothing here yet', 'Try All to see everything.')
            : (
                'No notifications yet',
                'When people like, reply, repost or follow you, it shows up here.'
              );
    // A ListView so pull-to-refresh still works on an empty screen.
    return ListView(
      padding: const EdgeInsets.fromLTRB(32, 96, 32, 32),
      children: [
        Icon(Icons.notifications_none_rounded, size: 44, color: palette.muted),
        const SizedBox(height: 14),
        Text(title,
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600)),
        const SizedBox(height: 6),
        Text(body,
            textAlign: TextAlign.center,
            style:
                TextStyle(fontSize: 14.5, color: palette.muted, height: 1.4)),
      ],
    );
  }
}
