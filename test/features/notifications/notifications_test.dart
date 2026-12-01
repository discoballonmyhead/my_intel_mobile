import 'dart:async';

import 'package:flutter_test/flutter_test.dart';
import 'package:mint/core/error/failures.dart';
import 'package:mint/core/utils/result.dart';
import 'package:mint/features/notifications/data/notifications_repository.dart';
import 'package:mint/features/notifications/domain/app_notification.dart';
import 'package:mint/features/notifications/presentation/cubits/notifications_cubit.dart';

AppNotification _n(String id,
        {bool read = false, NotificationKind kind = NotificationKind.like}) =>
    AppNotification(
        id: id,
        kind: kind,
        createdAt: DateTime.utc(2026, 11, 29),
        read: read,
        fromUserId: 'user-$id',
        fromUsername: 'meera');

class _FakeSource implements NotificationsSource {
  final Map<String, List<AppNotification>> byUser = {};
  final List<String> markedRead = [];
  final List<String> markedAll = [];
  final Map<String, StreamController<void>> live = {};
  Result<List<AppNotification>>? failWith;

  @override
  Future<Result<List<AppNotification>>> fetch(String userId,
          {int limit = 50}) async =>
      failWith ?? Ok(List.of(byUser[userId] ?? const []));

  @override
  Future<Result<void>> markRead(String id) async {
    markedRead.add(id);
    return const Ok(null);
  }

  @override
  Future<Result<void>> markAllRead(String userId) async {
    markedAll.add(userId);
    return const Ok(null);
  }

  @override
  Stream<void> watch(String userId) =>
      (live[userId] = StreamController<void>.broadcast()).stream;
}

void main() {
  group('AppNotification', () {
    test('reads a website row, with the sender and the post line', () {
      final n = AppNotification.fromRow(
        const {
          'id': 'a1',
          'from_user_id': 'u1',
          'post_id': 7,
          'type': 'repost',
          'read': false,
          'created_at': '2026-11-29T10:00:00Z',
        },
        usernames: const {'u1': 'harbour_watch'},
        postTexts: const {7: 'Red Line trains are late'},
      );
      expect(n.kind, NotificationKind.repost);
      expect(n.fromUsername, 'harbour_watch');
      expect(n.postText, 'Red Line trains are late');
      expect(n.action, 'reposted your post');
      expect(n.read, isFalse);
    });

    test('knows every website type, and anything new falls back safely', () {
      expect(NotificationKind.parse('application_approved'),
          NotificationKind.applicationApproved);
      expect(NotificationKind.parse('score_override').fromMint, isTrue);
      expect(NotificationKind.parse('something_new'), NotificationKind.other);
    });
  });

  test('identical notifications are shown once, unread if any copy is', () {
    AppNotification row(String id, {bool read = true}) => AppNotification(
        id: id,
        kind: NotificationKind.like,
        createdAt: DateTime.utc(2026, 11, 29),
        read: read,
        fromUserId: 'u1',
        postId: 7);
    final merged = AppNotification.mergeDuplicates([
      row('new', read: true),
      row('old', read: false),
      AppNotification(
          id: 'f',
          kind: NotificationKind.follow,
          createdAt: DateTime.utc(2026, 11, 28),
          fromUserId: 'u1'),
    ]);
    expect(merged, hasLength(2));
    expect(merged.first.id, 'new');
    expect(merged.first.ids, ['new', 'old']);
    expect(merged.first.read, isFalse);
  });

  group('NotificationsCubit', () {
    late _FakeSource source;
    String? signedIn;
    late NotificationsCubit cubit;

    setUp(() {
      source = _FakeSource();
      signedIn = 'me';
      cubit = NotificationsCubit(source, currentUserId: () => signedIn);
    });
    tearDown(() => cubit.close());

    test('loads the signed-in user\'s notifications and counts unread',
        () async {
      source.byUser['me'] = [_n('1'), _n('2', read: true), _n('3')];
      await cubit.refresh();
      expect(cubit.state.loaded, isTrue);
      expect(cubit.state.items, hasLength(3));
      expect(cubit.state.unread, 2);
    });

    test('marking one read updates the count straight away', () async {
      source.byUser['me'] = [_n('1'), _n('2')];
      await cubit.refresh();
      await cubit.markRead(cubit.state.items.first);
      expect(cubit.state.unread, 1);
      expect(source.markedRead, ['1']);
    });

    test('mark all read clears the count', () async {
      source.byUser['me'] = [_n('1'), _n('2')];
      await cubit.refresh();
      await cubit.markAllRead();
      expect(cubit.state.unread, 0);
      expect(source.markedAll, ['me']);
    });

    test('a new notification arriving reloads the list', () async {
      source.byUser['me'] = [_n('1')];
      await cubit.refresh();
      source.byUser['me'] = [_n('2'), _n('1')];
      source.live['me']!.add(null);
      await Future<void>.delayed(Duration.zero);
      await Future<void>.delayed(Duration.zero);
      expect(cubit.state.items.map((n) => n.id), ['2', '1']);
    });

    test('switching accounts never shows the previous person\'s notifications',
        () async {
      source.byUser['me'] = [_n('mine')];
      source.byUser['other'] = [_n('theirs')];
      await cubit.refresh();
      signedIn = 'other';
      await cubit.refresh();
      expect(cubit.state.items.map((n) => n.id), ['theirs']);
      signedIn = null;
      await cubit.refresh();
      expect(cubit.state.items, isEmpty);
    });

    test('opening a merged notification marks every copy read', () async {
      AppNotification row(String id) => AppNotification(
          id: id,
          kind: NotificationKind.like,
          createdAt: DateTime.utc(2026, 11, 29),
          fromUserId: 'u1',
          postId: 7);
      source.byUser['me'] = [row('a'), row('b')];
      await cubit.refresh();
      expect(cubit.state.items, hasLength(1));
      await cubit.markRead(cubit.state.items.single);
      expect(source.markedRead, ['a', 'b']);
      expect(cubit.state.unread, 0);
    });

    test('a failed load is reported, not shown as an empty list forever',
        () async {
      source.failWith = const Err(ServerFailure('offline'));
      await cubit.refresh();
      expect(cubit.state.loaded, isTrue);
      expect(cubit.state.failure, isNotNull);
    });
  });
}
