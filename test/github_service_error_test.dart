import 'dart:convert';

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

  test('retains empty source files for repository analysis', () async {
    final service = GitHubService(
      client: MockClient((request) async {
        if (request.url.path == '/repos/owner/repository') {
          return http.Response(jsonEncode({'default_branch': 'main'}), 200);
        }
        if (request.url.path == '/repos/owner/repository/git/trees/main') {
          return http.Response(
            jsonEncode({
              'tree': [
                {'path': 'lib/empty.dart', 'type': 'blob', 'size': 0},
              ],
              'truncated': false,
            }),
            200,
          );
        }
        if (request.url.path ==
            '/repos/owner/repository/contents/lib/empty.dart') {
          return http.Response(
            jsonEncode({'content': '', 'encoding': 'base64'}),
            200,
          );
        }
        return http.Response('{}', 404);
      }),
    );
    addTearDown(service.dispose);

    final repository = await service.fetchRepository(
      'https://github.com/owner/repository',
    );

    expect(repository.sourceFiles, {'lib/empty.dart': ''});
  });
}
