import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:repomind/core/services/ai_repository_api_service.dart';
import 'package:repomind/core/services/repository_api_service.dart';

void main() {
  const baseUri = 'http://localhost:8000/api/';

  test('posts repository context to the requested AI endpoint', () async {
    final service = AiRepositoryApiService(
      baseUri: Uri.parse(baseUri),
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.toString(), '${baseUri}ai/summary/');
        expect((jsonDecode(request.body) as Map<String, dynamic>)['context'], {
          'repository': {'name': 'sample'},
        });
        return http.Response('{"purpose":"A sample app."}', 200);
      }),
    );

    final result = await service.generate('summary', const {
      'repository': {'name': 'sample'},
    });

    expect(result['purpose'], 'A sample app.');
    service.dispose();
  });

  test('retries persisted AI analysis with transient source context', () async {
    final service = AiRepositoryApiService(
      baseUri: Uri.parse(baseUri),
      client: MockClient((request) async {
        expect(request.method, 'POST');
        expect(
          request.url.toString(),
          '${baseUri}analyses/12/ai-insights/retry/',
        );
        expect((jsonDecode(request.body) as Map<String, dynamic>)['context'], {
          'repository': {'name': 'sample'},
        });
        return http.Response(
          jsonEncode({
            'ai_insights': {'source_findings': [], 'provider': 'Gemini AI'},
            'ai_insights_status': 'completed',
          }),
          200,
        );
      }),
    );

    final result = await service.retryAnalysis(12, const {
      'repository': {'name': 'sample'},
    });

    expect(result['ai_insights_status'], 'completed');
    expect(result['ai_insights']['provider'], 'Gemini AI');
    service.dispose();
  });

  test(
    'surfaces backend AI configuration errors with their status code',
    () async {
      final service = AiRepositoryApiService(
        baseUri: Uri.parse(baseUri),
        client: MockClient(
          (_) async => http.Response(
            jsonEncode({'detail': 'Set GEMINI_API_KEY on Django.'}),
            503,
          ),
        ),
      );

      await expectLater(
        service.generate('summary', const {
          'repository': {'name': 'sample'},
        }),
        throwsA(
          isA<RepositoryApiException>()
              .having((error) => error.statusCode, 'statusCode', 503)
              .having(
                (error) => error.message,
                'message',
                'Set GEMINI_API_KEY on Django.',
              ),
        ),
      );
      service.dispose();
    },
  );

  test('explains how to restore an unreachable backend connection', () async {
    final service = AiRepositoryApiService(
      baseUri: Uri.parse(baseUri),
      client: MockClient(
        (_) async => throw http.ClientException('Failed to fetch'),
      ),
    );

    await expectLater(
      service.generate('summary', const {
        'repository': {'name': 'sample'},
      }),
      throwsA(
        isA<RepositoryApiException>().having(
          (error) => error.message,
          'message',
          allOf(
            contains('http://localhost:8000'),
            contains('python backend\\manage.py runserver 0.0.0.0:8000'),
            contains('Failed to fetch'),
          ),
        ),
      ),
    );
    service.dispose();
  });
}
