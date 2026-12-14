import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:repomind/core/services/github_service.dart';
import 'package:repomind/core/services/repository_analysis_workflow_service.dart';
import 'package:repomind/core/services/repository_api_service.dart';

void main() {
  test(
    'runs one existing-source analysis submission including AI context',
    () async {
      final events = <String>[];
      final service = RepositoryAnalysisWorkflowService(
        RepositoryApiService(
          baseUri: Uri.parse('http://localhost:8000/api/'),
          client: MockClient((request) async {
            events.add('submitted');
            final body = jsonDecode(request.body) as Map<String, dynamic>;
            expect(body['ai_context'], isA<Map<String, dynamic>>());
            final aiContext = body['ai_context'] as Map<String, dynamic>;
            expect(aiContext['source_context'], isNotEmpty);
            expect(
              (aiContext['source_context'] as List).first['file_path'],
              'lib/main.dart',
            );
            return http.Response(
              jsonEncode({
                'id': 42,
                'repository_url': 'https://github.com/example/sample',
                'repository_name': 'sample',
                'repository_full_name': 'example/sample',
                'description': 'A sample repository.',
                'stars': 1,
                'forks': 0,
                'detected_technologies': [],
                'language_distribution': [],
                'code_health_score': 100,
                'code_metrics': {},
                'analysis_findings': [],
                'technical_debt_findings': [],
                'architecture_insights': [],
                'ai_insights': {
                  'repository_explanation': 'A sample app.',
                  'source_findings': [],
                },
                'ai_insights_status': 'completed',
                'ai_insights_error': '',
                'created_at': '2026-12-14T00:00:00Z',
              }),
              201,
            );
          }),
        ),
      );

      final result = await service.analyzeAndSave(
        GitHubRepositoryData(
          name: 'sample',
          fullName: 'example/sample',
          description: 'A sample repository.',
          htmlUrl: 'https://github.com/example/sample',
          stars: 1,
          forks: 0,
          watchers: 0,
          openIssues: 0,
          language: 'Dart',
          defaultBranch: 'main',
          createdAt: null,
          updatedAt: null,
          files: const [
            GitHubFileEntry(path: 'lib/main.dart', type: 'blob', size: 20),
          ],
          treeTruncated: false,
          sourceFiles: const {'lib/main.dart': 'void main() {}\n'},
        ),
        onDeterministicAnalysisComplete: (_) => events.add('deterministic'),
      );

      expect(events, ['deterministic', 'submitted']);
      expect(result.analysisRecord?.aiInsightsStatus, 'completed');
      expect(result.saveError, isNull);
    },
  );
}
