import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:repomind/core/services/ai_repository_api_service.dart';
import 'package:repomind/core/services/documentation_analysis_service.dart';
import 'package:repomind/core/services/github_service.dart';
import 'package:repomind/features/dashboard/presentation/documentation_screen.dart';
import 'package:repomind/features/dashboard/presentation/documentation_sections.dart';
import 'package:repomind/features/dashboard/presentation/readme_generator_section.dart';

void main() {
  final repository = GitHubRepositoryData(
    name: 'sample',
    fullName: 'owner/sample',
    description: 'Repository used in a widget test.',
    htmlUrl: 'https://github.com/owner/sample',
    stars: 0,
    forks: 0,
    watchers: 0,
    openIssues: 0,
    language: 'Dart',
    defaultBranch: 'main',
    createdAt: null,
    updatedAt: null,
    files: const [
      GitHubFileEntry(path: 'lib', type: 'tree'),
      GitHubFileEntry(path: 'lib/main.dart', type: 'blob', size: 38),
      GitHubFileEntry(path: 'README.md', type: 'blob', size: 20),
    ],
    treeTruncated: false,
    sourceFiles: const {
      'lib/main.dart': 'void main() {\n  print("repository");\n}',
    },
  );

  testWidgets(
    'browses actual repository files and navigates documentation sections',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await tester.pumpWidget(
        MaterialApp(
          home: DocumentationScreen(
            repositoryName: repository.fullName,
            repository: repository,
            aiContext: const {
              'repository': {
                'name': 'sample',
                'full_name': 'owner/sample',
                'url': 'https://github.com/owner/sample',
                'description': 'Repository used in a widget test.',
                'stars': 0,
                'forks': 0,
              },
              'file_paths': ['lib/main.dart', 'README.md'],
              'detected_technologies': [],
            },
            onLoadSourceFile: (_) async => null,
          ),
        ),
      );

      await tester.tap(find.text('File Documentation').first);
      await tester.pumpAndSettle();
      expect(find.text('lib/main.dart'), findsWidgets);
      expect(find.textContaining('print("repository")'), findsOneWidget);

      await tester.enterText(
        find.byWidgetPredicate(
          (widget) =>
              widget is TextField &&
              widget.decoration?.hintText == 'Search repository files',
        ),
        'README',
      );
      await tester.pumpAndSettle();
      expect(find.text('README.md'), findsWidgets);

      await tester.tap(find.text('Classes & Functions').first);
      await tester.pumpAndSettle();
      expect(find.textContaining('main'), findsWidgets);

      await tester.tap(find.text('API Reference').first);
      await tester.pumpAndSettle();
      expect(
        find.text(
          'No API route declarations were detected in the fetched source files.',
        ),
        findsOneWidget,
      );

      await tester.tap(find.text('Architecture Guide').first);
      await tester.pumpAndSettle();
      expect(find.text('Repository architecture overview'), findsOneWidget);
      expect(find.text('Component relationship diagram'), findsOneWidget);
    },
  );

  testWidgets('explains when a selected repository file was not fetched', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    await tester.pumpWidget(
      MaterialApp(
        home: DocumentationScreen(
          repositoryName: repository.fullName,
          repository: repository,
          aiContext: const {
            'repository': {'name': 'sample'},
            'file_paths': ['lib/main.dart', 'README.md'],
          },
          onLoadSourceFile: (_) async => null,
        ),
      ),
    );
    await tester.tap(find.text('File Documentation').first);
    await tester.pumpAndSettle();
    await tester.tap(find.text('README.md').first);
    await tester.pumpAndSettle();

    expect(find.text('README.md'), findsWidgets);
    expect(
      find.textContaining('Source for this file was not fetched.'),
      findsOneWidget,
    );
    expect(find.text('Retry fetch'), findsNothing);
  });

  testWidgets('shows AI provider failure and offers a retry', (tester) async {
    var requests = 0;
    final api = AiRepositoryApiService(
      baseUri: Uri.parse('http://localhost:8000/api/'),
      client: MockClient((_) async {
        requests++;
        if (requests == 1) {
          return http.Response('{"detail":"Gemini temporarily unavailable."}', 503);
        }
        return http.Response(
          '{"purpose":"Recovered explanation.","responsibilities":[]}',
          200,
        );
      }),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiExplanationPanel(
              repository: repository,
              path: 'lib/main.dart',
              source: 'void main() {}',
              contextData: const {},
              feature: 'file_documentation',
              title: 'AI file explanation',
              apiService: api,
            ),
          ),
        ),
      ),
    );

    await tester.tap(find.text('Generate'));
    await tester.pumpAndSettle();
    expect(find.text('Gemini temporarily unavailable.'), findsOneWidget);
    expect(find.text('Retry'), findsOneWidget);
    expect(requests, 1);
    await tester.tap(find.text('Retry'));
    await tester.pumpAndSettle();
    expect(find.text('Recovered explanation.'), findsOneWidget);
    expect(requests, 2);
  });

  testWidgets('reuses cached AI documentation instead of requesting again', (
    tester,
  ) async {
    var requests = 0;
    AiRepositoryApiService createApi() => AiRepositoryApiService(
      baseUri: Uri.parse('http://localhost:8000/api/'),
      client: MockClient((_) async {
        requests++;
        return http.Response(
          '{"purpose":"Explains the selected source."}',
          200,
        );
      }),
    );

    Widget buildPanel(AiRepositoryApiService api) => MaterialApp(
      home: Scaffold(
        body: SingleChildScrollView(
          child: AiExplanationPanel(
            repository: repository,
            path: 'lib/cache_check.py',
            source: 'def cached(): return True',
            contextData: const {},
            feature: 'file_documentation',
            title: 'Cached AI explanation',
            apiService: api,
          ),
        ),
      ),
    );

    await tester.pumpWidget(buildPanel(createApi()));
    await tester.tap(find.text('Generate'));
    await tester.pumpAndSettle();
    expect(find.text('Explains the selected source.'), findsOneWidget);
    expect(requests, 1);

    await tester.pumpWidget(buildPanel(createApi()));
    await tester.pumpAndSettle();
    expect(find.text('Explains the selected source.'), findsOneWidget);
    expect(find.text('Cached'), findsOneWidget);
    expect(requests, 1);
  });

  testWidgets(
    'generates a repository-grounded README fallback when AI is unavailable',
    (tester) async {
      final api = AiRepositoryApiService(
        baseUri: Uri.parse('http://localhost:8000/api/'),
        client: MockClient(
          (_) async =>
              http.Response('{"detail":"AI provider unavailable."}', 503),
        ),
      );
      await tester.pumpWidget(
        MaterialApp(
          home: Scaffold(
            body: SingleChildScrollView(
              child: ReadmeGeneratorSection(
                contextData: const {
                  'repository': {
                    'name': 'sample-project',
                    'description': 'A verified repository description.',
                  },
                  'detected_technologies': [
                    {'name': 'Dart'},
                  ],
                  'file_paths': ['lib/main.dart'],
                },
                apiEndpoints: const [
                  ApiEndpointDocumentation(
                    method: 'GET',
                    route: '/health',
                    handler: 'health_check',
                    filePath: 'backend/urls.py',
                    line: 12,
                    evidence: 'path declaration',
                    certainty: 'Confirmed route declaration',
                  ),
                ],
                apiService: api,
              ),
            ),
          ),
        ),
      );

      await tester.tap(find.text('Generate README'));
      await tester.pumpAndSettle();
      expect(find.text('Deterministic fallback'), findsOneWidget);
      expect(find.textContaining('# sample-project'), findsOneWidget);
      expect(
        find.textContaining('A verified repository description.'),
        findsOneWidget,
      );
      expect(find.textContaining('GET /health'), findsOneWidget);
      expect(
        find.textContaining('Requires user input; usage was not verified.'),
        findsOneWidget,
      );
      expect(find.text('AI provider unavailable.'), findsOneWidget);
    },
  );

  testWidgets('keeps edited README content when regeneration fails', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(1400, 1100);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final api = AiRepositoryApiService(
      baseUri: Uri.parse('http://localhost:8000/api/'),
      client: MockClient(
        (_) async => http.Response(
          '{"detail":"Gemini cooling down; retry in 30 seconds."}',
          503,
        ),
      ),
    );
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: ReadmeGeneratorSection(
              contextData: const {
                'repository': {
                  'name': 'sample-project',
                  'description': 'A verified repository description.',
                },
                'file_paths': ['lib/main.dart'],
              },
              initialContent: '# Existing README',
              apiService: api,
            ),
          ),
        ),
      ),
    );

    await tester.enterText(find.byType(TextField).first, '# User-edited README');
    await tester.tap(find.text('Generate README'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Regenerate'));
    await tester.pumpAndSettle();

    final editor = tester.widget<TextField>(find.byType(TextField).first);
    expect(editor.controller!.text, '# User-edited README');
    expect(find.text('Gemini cooling down; retry in 30 seconds.'), findsOneWidget);
    expect(find.text('Edited README'), findsOneWidget);
  });
}
