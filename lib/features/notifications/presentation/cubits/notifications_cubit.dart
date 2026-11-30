import 'dart:async';

import 'package:equatable/equatable.dart';
import 'package:flutter_bloc/flutter_bloc.dart';

import '../../../../core/error/failures.dart';
import '../../data/notifications_repository.dart';
import '../../domain/app_notification.dart';

class NotificationsState extends Equatable {
  const NotificationsState({
    this.items = const [],
    this.loaded = false,
    this.failure,
  });

  final List<AppNotification> items;

  /// The first answer from the server arrived.
  final bool loaded;
  final Failure? failure;

  int get unread => items.where((n) => !n.read).length;

  NotificationsState copyWith({
    List<AppNotification>? items,
    bool? loaded,
    Failure? failure,
    bool clearFailure = false,
  }) =>
      NotificationsState(
        items: items ?? this.items,
        loaded: loaded ?? this.loaded,
        failure: clearFailure ? null : failure ?? this.failure,
      );

  @override
  List<Object?> get props => [items, loaded, failure];
}

/// The bell's count and the Notifications screen. Loads for whoever is signed
/// in ([refresh]), keeps up through realtime, and starts over when the account
/// changes so one person never sees another's notifications.
class NotificationsCubit extends Cubit<NotificationsState> {
  NotificationsCubit(this._source, {required String? Function() currentUserId})
      : _currentUserId = currentUserId,
        super(const NotificationsState());

  final NotificationsSource _source;
  final String? Function() _currentUserId;
  String? _userId;
  StreamSubscription<void>? _live;

  Future<void> refresh() async {
    final now = _currentUserId();
    if (now != _userId) {
      _userId = now;
      await _live?.cancel();
      _live = null;
      emit(const NotificationsState());
      if (now != null) {
        _live = _source.watch(now).listen((_) => unawaited(_load()));
      }
    }
    await _load();
  }

  Future<void> _load() async {
    final userId = _userId;
    if (userId == null) return;
    final result = await _source.fetch(userId);
    if (isClosed || userId != _userId) return;
    result.fold(
      (failure) => emit(state.copyWith(loaded: true, failure: failure)),
      (items) => emit(NotificationsState(
          items: AppNotification.mergeDuplicates(items), loaded: true)),
    );
  }

  /// Marks one as read straight away; the server catches up behind it.
  Future<void> markRead(AppNotification n) async {
    if (n.read) return;
    emit(state.copyWith(items: [
      for (final i in state.items) i.id == n.id ? i.markedRead() : i,
    ]));
    for (final id in n.ids) {
      await _source.markRead(id);
    }
  }

  Future<void> markAllRead() async {
    final userId = _userId;
    if (userId == null || state.unread == 0) return;
    emit(state.copyWith(items: [for (final i in state.items) i.markedRead()]));
    await _source.markAllRead(userId);
  }

  @override
  Future<void> close() async {
    await _live?.cancel();
    return super.close();
  }
}
