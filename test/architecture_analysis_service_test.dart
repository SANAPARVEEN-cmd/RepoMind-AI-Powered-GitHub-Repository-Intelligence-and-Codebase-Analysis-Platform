import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/architecture_analysis_service.dart';
import 'package:repomind/core/services/github_service.dart';

void main() {
  test('reports architecture only when repository evidence exists', () {
    final repository = GitHubRepositoryData(
      name: 'sample',
      fullName: 'owner/sample',
      description: '',
      htmlUrl: 'https://github.com/owner/sample',
      stars: 0,
      forks: 0,
      watchers: 0,
      openIssues: 0,
      language: null,
      defaultBranch: 'main',
      createdAt: null,
      updatedAt: null,
      files: const [
        GitHubFileEntry(path: 'pubspec.yaml', type: 'blob'),
        GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
        GitHubFileEntry(
          path: 'lib/features/home/home_screen.dart',
          type: 'blob',
        ),
        GitHubFileEntry(path: 'lib/services/api.dart', type: 'blob'),
        GitHubFileEntry(path: 'firebase.json', type: 'blob'),
      ],
      treeTruncated: false,
      configurationFiles: const {
        'pubspec.yaml':
            'dependencies:\n  flutter:\n    sdk: flutter\n  http: ^1.0.0\n',
      },
      sourceFiles: const {'lib/services/api.dart': 'client.get("/items");'},
    );

    final insights = ArchitectureAnalysisService().analyze(repository);

    expect(
      insights.map((insight) => insight.title),
      containsAll([
        'Flutter application',
        'API integration',
        'Firebase integration',
        'Feature-oriented folders',
      ]),
    );
    expect(
      insights
          .singleWhere((insight) => insight.title == 'API integration')
          .status,
      'Possible',
    );
    expect(
      insights
          .singleWhere((insight) => insight.title == 'Firebase integration')
          .evidence,
      contains('configuration file'),
    );
    expect(
      insights.map((insight) => insight.title),
      isNot(contains('React frontend indicator')),
    );
  });

  test('returns no invented insights for an empty repository', () {
    final repository = GitHubRepositoryData(
      name: 'empty',
      fullName: 'owner/empty',
      description: '',
      htmlUrl: 'https://github.com/owner/empty',
      stars: 0,
      forks: 0,
      watchers: 0,
      openIssues: 0,
      language: null,
      defaultBranch: 'main',
      createdAt: null,
      updatedAt: null,
      files: const [],
      treeTruncated: false,
    );

    expect(ArchitectureAnalysisService().analyze(repository), isEmpty);
  });
}
