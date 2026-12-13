import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:repomind/core/services/repository_api_service.dart';

void main() {
  const baseUri = 'http://localhost:8000/api/';

  test('posts an analysis and parses the saved record', () async {
    late Map<String, dynamic> submitted;
    final service = RepositoryApiService(
      baseUri: Uri.parse(baseUri),
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.toString(), '${baseUri}analyses/');
        submitted = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(jsonEncode(_analysisJson()), 201);
      }),
    );

    final saved = await service.saveAnalysis({
      'repository_full_name': 'example/repo',
    });

    expect(submitted['repository_full_name'], 'example/repo');
    expect(saved.id, 7);
    expect(saved.repositoryFullName, 'example/repo');
    service.dispose();
  });

  test(
    'reports invalid successful responses instead of returning defaults',
    () async {
      final service = RepositoryApiService(
        baseUri: Uri.parse(baseUri),
        client: MockClient(
          (_) async => http.Response('{"unexpected":"shape"}', 200),
        ),
      );

      await expectLater(
        service.getAnalysis(7),
        throwsA(isA<RepositoryApiException>()),
      );
      service.dispose();
    },
  );
}

Map<String, dynamic> _analysisJson() => {
  'id': 7,
  'repository_url': 'https://github.com/example/repo',
  'repository_name': 'repo',
  'repository_full_name': 'example/repo',
  'description': 'Example',
  'stars': 4,
  'forks': 1,
  'detected_technologies': [],
  'language_distribution': [],
  'code_health_score': 92,
  'code_metrics': {'analyzed_files': 1},
  'analysis_findings': [],
  'technical_debt_findings': [],
  'architecture_insights': [],
  'created_at': '2026-12-13T10:00:00Z',
};
