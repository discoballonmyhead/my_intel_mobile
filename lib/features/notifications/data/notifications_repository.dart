import 'dart:async';

import 'package:supabase_flutter/supabase_flutter.dart';

import '../../../core/constants/db_constants.dart';
import '../../../core/error/failure_mapper.dart';
import '../../../core/network/supabase_service.dart';
import '../../../core/utils/result.dart';
import '../domain/app_notification.dart';

/// What the notifications screen needs; [NotificationsRepository] is the real
/// one, tests pass a fake.
abstract class NotificationsSource {
  Future<Result<List<AppNotification>>> fetch(String userId, {int limit});
  Future<Result<void>> markRead(String id);
  Future<Result<void>> markAllRead(String userId);
  Stream<void> watch(String userId);
}

/// The signed-in user's notifications, read from the same
/// `social.notifications` table the website uses. Row-level security keeps
/// each user to their own rows. Notifications are created elsewhere (the
/// website today; a server trigger later), never by this class.
class NotificationsRepository implements NotificationsSource {
  NotificationsRepository(this._service);

  final SupabaseService _service;

  static const _columns =
      'id, to_user_id, from_user_id, post_id, type, read, created_at';

  @override
  Future<Result<List<AppNotification>>> fetch(String userId,
          {int limit = 50}) =>
      guard(() async {
        final rows = List<Map<String, dynamic>>.from(await _service.social
            .from(DbTables.notifications)
            .select(_columns)
            .eq('to_user_id', userId)
            .order('created_at', ascending: false)
            .limit(limit));
        if (rows.isEmpty) return const <AppNotification>[];

        final userIds = {
          for (final r in rows)
            if (r['from_user_id'] != null) r['from_user_id'].toString(),
        }.toList();
        final postIds = {
          for (final r in rows)
            if (r['post_id'] != null) r['post_id'],
        }.toList();

        // Two batched look-ups instead of a join (different schemas).
        final usernames = <String, String>{};
        if (userIds.isNotEmpty) {
          final profiles = await _service.identity
              .from(DbTables.profiles)
              .select('id, username')
              .inFilter('id', userIds);
          for (final p in List<Map<String, dynamic>>.from(profiles)) {
            usernames[p['id'].toString()] = p['username']?.toString() ?? '';
          }
        }
        final postTexts = <int, String>{};
        if (postIds.isNotEmpty) {
          final posts = await _service.content
              .from(DbTables.posts)
              .select('id, body')
              .inFilter('id', postIds);
          for (final p in List<Map<String, dynamic>>.from(posts)) {
            final id = (p['id'] as num?)?.toInt();
            if (id != null) postTexts[id] = p['body']?.toString() ?? '';
          }
        }

        return [
          for (final r in rows)
            AppNotification.fromRow(r,
                usernames: usernames, postTexts: postTexts),
        ];
      });

  @override
  Future<Result<void>> markRead(String id) => guard(() async {
        await _service.social
            .from(DbTables.notifications)
            .update({'read': true}).eq('id', id);
      });

  @override
  Future<Result<void>> markAllRead(String userId) => guard(() async {
        await _service.social
            .from(DbTables.notifications)
            .update({'read': true})
            .eq('to_user_id', userId)
            .eq('read', false);
      });

  /// Fires whenever a notification for [userId] arrives or changes.
  @override
  Stream<void> watch(String userId) {
    final controller = StreamController<void>.broadcast();
    RealtimeChannel? channel;
    controller.onListen = () {
      channel = _service.channel(
          'notifications:$userId:${DateTime.now().microsecondsSinceEpoch}')
        ..onPostgresChanges(
          event: PostgresChangeEvent.all,
          schema: DbSchemas.social,
          table: DbTables.notifications,
          filter: PostgresChangeFilter(
            type: PostgresChangeFilterType.eq,
            column: 'to_user_id',
            value: userId,
          ),
          callback: (_) => controller.add(null),
        )
        ..subscribe();
    };
    controller.onCancel = () async {
      final c = channel;
      if (c != null) await _service.removeChannel(c);
      await controller.close();
    };
    return controller.stream;
  }
}
