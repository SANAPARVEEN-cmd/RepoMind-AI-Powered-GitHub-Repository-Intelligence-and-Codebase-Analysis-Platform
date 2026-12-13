import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:repomind/core/services/github_service.dart';

void main() {
  test('rejects repository URLs outside GitHub', () async {
    final service = GitHubService(
      client: MockClient((_) async => http.Response('', 500)),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.fetchRepository('https://example.com/owner/repository'),
      throwsA(isA<GitHubApiException>()),
    );
  });

  test('preserves a 404 response as a repository error', () async {
    final service = GitHubService(
      client: MockClient((_) async => http.Response('{}', 404)),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.fetchRepository('https://github.com/owner/repository'),
      throwsA(
        isA<GitHubApiException>()
            .having((error) => error.statusCode, 'statusCode', 404)
            .having(
              (error) => error.message,
              'message',
              contains('Repository not found'),
            ),
      ),
    );
  });

  test('reports GitHub API rate limits and access denial', () async {
    final service = GitHubService(
      client: MockClient((_) async => http.Response('{}', 403)),
    );
    addTearDown(service.dispose);

    await expectLater(
      service.fetchRepository('https://github.com/owner/repository'),
      throwsA(
        isA<GitHubApiException>()
            .having((error) => error.statusCode, 'statusCode', 403)
            .having(
              (error) => error.message,
              'message',
              contains('rate limit reached or access denied'),
            ),
      ),
    );
  });
}
