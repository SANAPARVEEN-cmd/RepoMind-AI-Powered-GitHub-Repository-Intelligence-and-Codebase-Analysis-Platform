import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/ai_repository_context.dart';
import 'package:repomind/core/services/code_analysis_service.dart';
import 'package:repomind/core/services/github_service.dart';

void main() {
  test('selects bounded source excerpts and preserves line references', () {
    final repository = GitHubRepositoryData(
      name: 'sample',
      fullName: 'example/sample',
      description: 'Sample project',
      htmlUrl: 'https://github.com/example/sample',
      stars: 2,
      forks: 0,
      watchers: 1,
      openIssues: 0,
      language: 'Dart',
      defaultBranch: 'main',
      createdAt: null,
      updatedAt: null,
      files: const [
        GitHubFileEntry(path: 'pubspec.yaml', type: 'blob'),
        GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
      ],
      treeTruncated: false,
      configurationFiles: const {'pubspec.yaml': 'name: sample'},
      sourceFiles: const {
        'lib/main.dart':
            '// TODO: finish this flow\n'
            'const api_key = "fake-placeholder-secret";\n'
            'void main() {}\n',
      },
    );
    final analysis = CodeAnalysisResult(
      filesAnalyzed: 1,
      totalLines: 3,
      codeLines: 2,
      blankLines: 0,
      commentLines: 1,
      todoCount: 1,
      fixmeCount: 0,
      largeFilesCount: 0,
      possibleSecretsCount: 1,
      healthScore: 80,
      fileAnalyses: const [],
      issues: const [
        CodeAnalysisIssue(
          title: 'TODO comment',
          description: 'This line contains a TODO comment.',
          filePath: 'lib/main.dart',
          lineNumber: 1,
          severity: 'info',
        ),
      ],
    );

    final context = AiRepositoryContext.fromRepository(
      repository: repository,
      analysis: analysis,
    );
    final sourceContext =
        context['source_context'] as List<Map<String, dynamic>>;

    expect(context['file_paths'], contains('lib/main.dart'));
    expect(context['analysis_findings'], hasLength(1));
    expect(sourceContext, hasLength(1));
    expect(sourceContext.single['line_start'], 1);
    expect(sourceContext.single['snippet'], contains('void main()'));
    expect(
      (sourceContext.single['snippet'] as String).length,
      lessThanOrEqualTo(1400),
    );
  });
}
