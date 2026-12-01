import 'package:equatable/equatable.dart';

import '../../../core/utils/date_x.dart';

/// The kinds of notification the website already writes to
/// `social.notifications` (see the web NotificationPanel).
enum NotificationKind {
  like,
  reply,
  repost,
  follow,
  message,
  mention,
  applicationApproved,
  scoreOverride,
  other;

  static NotificationKind parse(String? value) => switch (value) {
        'like' => like,
        'reply' => reply,
        'repost' => repost,
        'follow' => follow,
        'message' => message,
        'mention' => mention,
        'application_approved' => applicationApproved,
        'score_override' => scoreOverride,
        _ => other,
      };

  /// Sent by MINT itself rather than by another person.
  bool get fromMint => this == applicationApproved || this == scoreOverride;
}

/// One row of the signed-in user's notifications, with the sender's username
/// and a line of the post it is about (both looked up separately, since
/// PostgREST can't join across schemas).
class AppNotification extends Equatable {
  AppNotification({
    required this.id,
    required this.kind,
    required this.createdAt,
    this.read = false,
    this.fromUserId,
    this.fromUsername,
    this.postId,
    this.postText,
    List<String>? ids,
  }) : ids = ids ?? [id];

  final String id;

  /// Every stored row this one stands for. The website writes a new row each
  /// time someone likes or follows again, so identical rows are merged into
  /// one and marking it read marks them all.
  final List<String> ids;
  final NotificationKind kind;
  final DateTime createdAt;
  final bool read;
  final String? fromUserId;
  final String? fromUsername;
  final int? postId;
  final String? postText;

  factory AppNotification.fromRow(
    Map<String, dynamic> row, {
    Map<String, String> usernames = const {},
    Map<int, String> postTexts = const {},
  }) {
    final from = row['from_user_id']?.toString();
    final postId = switch (row['post_id']) {
      final int v => v,
      final num v => v.toInt(),
      final String v => int.tryParse(v),
      _ => null,
    };
    return AppNotification(
      id: row['id'].toString(),
      kind: NotificationKind.parse(row['type']?.toString()),
      createdAt: parseTimestamp(row['created_at']) ?? DateTime.now().toUtc(),
      read: row['read'] == true,
      fromUserId: from,
      fromUsername: from == null ? null : usernames[from],
      postId: postId,
      postText: postId == null ? null : postTexts[postId],
    );
  }

  /// Same kind, same person, same post: shown once.
  String get mergeKey => '${kind.name}|${fromUserId ?? ''}|${postId ?? ''}';

  AppNotification _copy({bool? read, List<String>? ids}) => AppNotification(
        id: id,
        kind: kind,
        createdAt: createdAt,
        read: read ?? this.read,
        fromUserId: fromUserId,
        fromUsername: fromUsername,
        postId: postId,
        postText: postText,
        ids: ids ?? this.ids,
      );

  AppNotification markedRead() => _copy(read: true);

  /// Keeps the newest of each [mergeKey] (the list comes newest first). It is
  /// unread if any of its copies is unread.
  static List<AppNotification> mergeDuplicates(List<AppNotification> items) {
    final byKey = <String, AppNotification>{};
    for (final n in items) {
      final kept = byKey[n.mergeKey];
      byKey[n.mergeKey] = kept == null
          ? n
          : kept._copy(read: kept.read && n.read, ids: [...kept.ids, ...n.ids]);
    }
    return byKey.values.toList();
  }

  /// What happened, after the sender's name ("liked your post").
  String get action => switch (kind) {
        NotificationKind.like => 'liked your post',
        NotificationKind.reply => 'replied to your post',
        NotificationKind.repost => 'reposted your post',
        NotificationKind.follow => 'started following you',
        NotificationKind.message => 'sent you a message',
        NotificationKind.mention => 'mentioned you in a reply',
        NotificationKind.applicationApproved =>
          'Your verified source application was approved',
        NotificationKind.scoreOverride =>
          'Your credibility score was updated by an admin',
        NotificationKind.other => 'sent you a notification',
      };

  @override
  List<Object?> get props => [
        id,
        ids,
        kind,
        createdAt,
        read,
        fromUserId,
        fromUsername,
        postId,
        postText
      ];
}
