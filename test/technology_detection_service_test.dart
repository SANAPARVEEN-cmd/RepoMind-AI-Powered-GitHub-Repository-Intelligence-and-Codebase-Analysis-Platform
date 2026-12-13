import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/github_service.dart';
import 'package:repomind/core/services/technology_detetction_service.dart';

void main() {
  final service = TechnologyDetectionService();

  test(
    'calculates language distribution from eligible source file entries',
    () {
      final distribution = service.languageDistribution(const [
        GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
        GitHubFileEntry(path: 'lib/page.dart', type: 'blob'),
        GitHubFileEntry(path: 'web/app.ts', type: 'blob'),
        GitHubFileEntry(path: 'assets/config.json', type: 'blob'),
        GitHubFileEntry(path: 'build/generated.dart', type: 'blob'),
        GitHubFileEntry(path: 'lib', type: 'tree'),
        GitHubFileEntry(path: 'lib/main.g.dart', type: 'blob'),
      ]);

      expect(distribution.map((item) => (item.language, item.fileCount)), [
        ('Dart', 2),
        ('TypeScript', 1),
      ]);
      expect(distribution.first.percentage, closeTo(66.6667, 0.001));
      expect(distribution.last.percentage, closeTo(33.3333, 0.001));
    },
  );

  test('returns an empty language distribution without source files', () {
    expect(
      service.languageDistribution(const [
        GitHubFileEntry(path: 'README.md', type: 'blob'),
        GitHubFileEntry(path: 'package.json', type: 'blob'),
      ]),
      isEmpty,
    );
  });

  test('does not infer Flutter from Dart files and a generic pubspec', () {
    final technologies = service.detect(
      const [
        GitHubFileEntry(path: 'pubspec.yaml', type: 'blob'),
        GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
      ],
      configurationFiles: const {
        'pubspec.yaml':
            'name: dart_tool\n dev_dependencies:\n  flutter_lints: ^6.0.0',
      },
    );

    final names = technologies.map((technology) => technology.name).toSet();
    expect(names, contains('Dart'));
    expect(names, isNot(contains('Flutter')));
  });

  test('detects frameworks only from matching manifest evidence', () {
    final technologies = service.detect(
      const [
        GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
        GitHubFileEntry(path: 'sample/pubspec.yaml', type: 'blob'),
        GitHubFileEntry(path: 'package.json', type: 'blob'),
        GitHubFileEntry(path: 'requirements.txt', type: 'blob'),
        GitHubFileEntry(path: 'firebase.json', type: 'blob'),
      ],
      configurationFiles: const {
        'sample/pubspec.yaml': 'dependencies:\n  flutter:\n    sdk: flutter\n',
        'package.json': '{"dependencies":{"react":"^19.0.0"}}',
        'requirements.txt': 'Django==5.0\n',
      },
    );

    final names = technologies.map((technology) => technology.name).toSet();
    expect(names, containsAll(['Flutter', 'React', 'Django', 'Firebase']));
  });

  test('does not infer React, Django, or Firebase without evidence', () {
    final technologies = service.detect(const [
      GitHubFileEntry(path: 'lib/main.dart', type: 'blob'),
    ]);

    final names = technologies.map((technology) => technology.name).toSet();
    expect(names, isNot(contains('React')));
    expect(names, isNot(contains('Django')));
    expect(names, isNot(contains('Firebase')));
  });

  test('detects Django from a nested manage.py file', () {
    final technologies = service.detect(const [
      GitHubFileEntry(path: 'backend/project/manage.py', type: 'blob'),
    ]);

    expect(
      technologies.map((technology) => technology.name),
      contains('Django'),
    );
  });
}
