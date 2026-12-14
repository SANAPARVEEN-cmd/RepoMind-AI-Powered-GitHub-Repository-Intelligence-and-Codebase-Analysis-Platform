import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/github_service.dart';
import 'package:repomind/features/dashboard/presentation/repository_structure_tab.dart';

void main() {
  testWidgets('opens fetched source code with line numbers', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepositoryStructureTab(
            repositoryName: 'example/repo',
            files: const [
              GitHubFileEntry(
                path: 'lib/main.dart',
                type: 'blob',
                size: 32,
              ),
            ],
            sourceFiles: const {
              'lib/main.dart': 'void main() {\n  runApp(const App());\n}',
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('main.dart'));
    await tester.tap(find.text('main.dart'));
    await tester.pumpAndSettle();

    expect(find.text('lib/main.dart'), findsOneWidget);
    expect(find.textContaining('1  void main() {'), findsOneWidget);
    expect(find.textContaining('2    runApp(const App());'), findsOneWidget);
  });

  testWidgets('explains when a listed file was not fetched', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepositoryStructureTab(
            repositoryName: 'example/repo',
            files: const [
              GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
            ],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('main.dart'));
    await tester.tap(find.text('main.dart'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('its contents were not fetched for this analysis'),
      findsOneWidget,
    );
  });

  testWidgets('fetches a missing supported source file on demand', (
    tester,
  ) async {
    var loadCount = 0;
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: RepositoryStructureTab(
            repositoryName: 'example/repo',
            files: const [
              GitHubFileEntry(
                path: 'lib/other.dart',
                type: 'blob',
                size: 20,
              ),
            ],
            onLoadSourceFile: (path) async {
              expect(path, 'lib/other.dart');
              loadCount++;
              return 'void other() {}';
            },
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.ensureVisible(find.text('other.dart'));
    await tester.tap(find.text('other.dart'));
    await tester.pumpAndSettle();

    expect(loadCount, 1);
    expect(find.text('lib/other.dart'), findsOneWidget);
    expect(find.textContaining('void other() {}'), findsOneWidget);
  });
}
