import 'package:get_it/get_it.dart';

import '../../../features/auth/presentation/providers/auth_cubit.dart';
import '../../../features/notifications/data/notifications_repository.dart';
import '../../../features/notifications/presentation/cubits/notifications_cubit.dart';

/// The bell in the Feed header and the Notifications screen (one shared
/// cubit, so the count and the list always agree).
void registerNotificationsModule(GetIt sl) {
  sl
    ..registerLazySingleton(() => NotificationsRepository(sl()))
    ..registerLazySingleton<NotificationsCubit>(() => NotificationsCubit(
          sl<NotificationsRepository>(),
          currentUserId: () => sl<AuthCubit>().state.user?.id,
        ));
}
