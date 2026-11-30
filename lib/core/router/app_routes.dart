/// Every path and route name in one place, so no widget builds a path by hand.
class AppRoutes {
  const AppRoutes._();

  // Auth
  static const String login = '/login';
  static const String register = '/register';
  static const String verifyEmail = '/verify-email';
  static const String forgotPassword = '/forgot-password';
  static const String resetPassword = '/reset-password';

  // Shell tabs
  static const String feed = '/feed';
  static const String articles = '/articles';
  static const String live = '/live';
  static const String messages = '/messages';
  static const String profile = '/profile';

  // Messaging (children of /messages, pushed over the shell)
  static const String newMessage = '/messages/new';
  static const String chat = '/messages/:conversationId';
  static const String addMembers = '/messages/:conversationId/add';

  // Pushed routes
  static const String search = '/search';
  static const String notifications = '/notifications';

  /// The leaning compass (private to the user) and the feed filter.
  static const String compass = '/compass';
  static const String settings = '/settings';
  static const String deleteAccount = '/settings/delete-account';
  static const String appearance = '/settings/appearance';
  static const String accountSettings = '/settings/account';
  static const String changePassword = '/settings/account/password';
  static const String changeEmail = '/settings/account/email';
  static const String support = '/settings/support';
  static const String secureMessaging = '/settings/secure-messaging';
  static const String restoreMessages = '/settings/secure-messaging/restore';
  static const String post = '/post/:postId';

  /// The signed-in user's own followers / following.
  static const String followers = '/followers';
  static const String following = '/following';

  /// Anyone's followers / following (from a channel).
  static const String followList = '/profiles/:userId/:kind';
  static const String feedback = '/feedback';
  static const String applyOsint = '/apply';
  static const String channel = '/channel/:username';
  static const String story = '/story/:id';
  static const String myReports = '/reports';
  static const String restricted = '/restricted';

  static String channelFor(String username) => '/channel/$username';
  static String postFor(int postId) => '/post/$postId';

  /// [kind] is 'followers' or 'following'.
  static String followListFor(String userId, String kind) =>
      '/profiles/$userId/$kind';
  static String storyFor(int storyId) => '/story/$storyId';
  static String chatFor(String conversationId) => '/messages/$conversationId';
  static String addMembersFor(String conversationId) =>
      '/messages/$conversationId/add';

  /// Tabs shown in the bottom bar / nav rail, in order. Must match the
  /// branches in `AppRouter` and `shellDestinations`.
  static const List<String> shellTabs = [
    feed,
    articles,
    messages,
    profile
  ];

  static const Set<String> publicRoutes = {
    login,
    register,
    verifyEmail,
    forgotPassword,
    resetPassword,
  };
}

/// Named routes, useful for `goNamed` and for analytics labels.
class RouteNames {
  const RouteNames._();

  static const String login = 'login';
  static const String register = 'register';
  static const String verifyEmail = 'verifyEmail';
  static const String forgotPassword = 'forgotPassword';
  static const String resetPassword = 'resetPassword';
  static const String feed = 'feed';
  static const String articles = 'articles';
  static const String live = 'live';
  static const String messages = 'messages';
  static const String newMessage = 'newMessage';
  static const String chat = 'chat';
  static const String addMembers = 'addMembers';
  static const String profile = 'profile';
  static const String search = 'search';
  static const String notifications = 'notifications';
  static const String compass = 'compass';
  static const String settings = 'settings';
  static const String deleteAccount = 'deleteAccount';
  static const String appearance = 'appearance';
  static const String accountSettings = 'accountSettings';
  static const String changePassword = 'changePassword';
  static const String changeEmail = 'changeEmail';
  static const String support = 'support';
  static const String secureMessaging = 'secureMessaging';
  static const String restoreMessages = 'restoreMessages';
  static const String followers = 'followers';
  static const String following = 'following';
  static const String post = 'post';
  static const String followList = 'followList';
  static const String feedback = 'feedback';
  static const String applyOsint = 'applyOsint';
  static const String channel = 'channel';
  static const String story = 'story';
  static const String myReports = 'myReports';
  static const String restricted = 'restricted';
}
