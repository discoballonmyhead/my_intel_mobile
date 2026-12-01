import 'package:flutter_test/flutter_test.dart';
import 'package:mint/core/utils/result.dart';
import 'package:mint/features/feed/domain/entities/post.dart';
import 'package:mint/features/feed/domain/repositories/post_repository.dart';
import 'package:mint/features/feed/domain/usecases/toggle_interaction.dart';

class _Repo implements PostRepository {
  String? quote = 'unset';

  @override
  Future<Result<Post>> toggleRepost(Post post, {String? quote}) async {
    this.quote = quote;
    return Ok(post);
  }

  @override
  dynamic noSuchMethod(Invocation invocation) => super.noSuchMethod(invocation);
}

void main() {
  final post = Post(id: 1, body: 'Full moon', createdAt: DateTime.utc(2026));

  test('a blank comment from the Repost screen is a plain repost', () async {
    for (final blank in ['', '   ', null]) {
      final repo = _Repo();
      await ToggleRepost(repo)(ToggleRepostParams(post: post, quote: blank));
      expect(repo.quote, isNull, reason: 'quote "$blank"');
    }
  });

  test('a real comment is trimmed and kept', () async {
    final repo = _Repo();
    await ToggleRepost(repo)(
        ToggleRepostParams(post: post, quote: '  Same view here!  '));
    expect(repo.quote, 'Same view here!');
  });
}
