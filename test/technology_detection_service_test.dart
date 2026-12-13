import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/github_service.dart';
import 'package:repomind/core/services/technology_detetction_service.dart';

void main() {
  final service = TechnologyDetectionService();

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
