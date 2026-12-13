import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/code_analysis_service.dart';
import 'package:repomind/core/services/github_service.dart';
import 'package:repomind/core/services/technology_detetction_service.dart';

void main() {
  test(
    'imports and analyzes the live flutter/samples repository',
    () async {
      final github = GitHubService();
      addTearDown(github.dispose);

      final repository = await github.fetchRepository(
        'https://github.com/flutter/samples',
      );

      expect(repository.name, 'samples');
      expect(repository.fullName, 'flutter/samples');
      expect(repository.description.trim(), isNotEmpty);
      expect(repository.htmlUrl, 'https://github.com/flutter/samples');
      expect(repository.stars, greaterThan(0));
      expect(repository.forks, greaterThan(0));
      expect(repository.watchers, greaterThan(0));
      expect(repository.language, isNotNull);
      expect(repository.defaultBranch, isNotEmpty);
      expect(repository.createdAt, isNotNull);
      expect(repository.updatedAt, isNotNull);
      expect(repository.files, isNotEmpty);
      expect(repository.treeTruncated, isFalse);
      expect(repository.configurationFiles, contains('pubspec.yaml'));
      expect(repository.sourceFiles, isNotEmpty);

      final filePaths = repository.files
          .where((file) => !file.isFolder)
          .map((file) => file.path.toLowerCase())
          .toSet();
      final technologies = TechnologyDetectionService().detect(
        repository.files,
        configurationFiles: repository.configurationFiles,
      );
      final technologyNames = technologies.map((item) => item.name).toSet();
      final packageJson = _decodeJson(
        repository.configurationFiles['package.json'] ?? '',
      );
      final packageDependencies = _dependencyNames(packageJson);
      final pythonConfiguration = repository.configurationFiles.entries
          .where(
            (entry) => const {
              'requirements.txt',
              'pyproject.toml',
              'pipfile',
            }.contains(entry.key.toLowerCase()),
          )
          .map((entry) => entry.value.toLowerCase())
          .join('\n');

      expect(
        technologyNames.contains('Dart'),
        filePaths.any((path) => path.endsWith('.dart')),
      );
      expect(
        technologyNames.contains('Flutter'),
        repository.configurationFiles.entries.any(
          (entry) =>
              (entry.key == 'pubspec.yaml' ||
                  entry.key.endsWith('/pubspec.yaml')) &&
              entry.value.contains(
                RegExp(r'^[ \t]+flutter\s*:', multiLine: true),
              ),
        ),
      );
      expect(
        technologyNames.contains('JavaScript'),
        filePaths.any(
          (path) => const ['.js', '.jsx', '.mjs', '.cjs'].any(path.endsWith),
        ),
      );
      expect(
        technologyNames.contains('React'),
        packageDependencies.contains('react'),
      );
      expect(
        technologyNames.contains('Python'),
        filePaths.any((path) => path.endsWith('.py')),
      );
      expect(
        technologyNames.contains('Django'),
        filePaths.contains('manage.py') ||
            pythonConfiguration.contains('django'),
      );
      expect(
        technologyNames.contains('Firebase'),
        filePaths.contains('firebase.json') ||
            filePaths.contains('.firebaserc') ||
            packageDependencies.contains('firebase'),
      );

      final codeAnalysis = CodeAnalysisService().analyze(
        repository.sourceFiles,
      );

      expect(codeAnalysis.filesAnalyzed, repository.sourceFiles.length);
      expect(
        codeAnalysis.totalLines,
        codeAnalysis.fileAnalyses.fold<int>(
          0,
          (total, file) => total + file.totalLines,
        ),
      );
      expect(
        codeAnalysis.codeLines +
            codeAnalysis.blankLines +
            codeAnalysis.commentLines,
        codeAnalysis.totalLines,
      );
      expect(codeAnalysis.codeHealthScore, isNotNull);

      final analysesByPath = {
        for (final file in codeAnalysis.fileAnalyses) file.filePath: file,
      };
      for (final issue in codeAnalysis.issues) {
        final file = analysesByPath[issue.filePath];
        expect(file, isNotNull);
        expect(issue.lineNumber, greaterThan(0));
        expect(issue.lineNumber, lessThanOrEqualTo(file!.totalLines));
        expect(['info', 'warning', 'critical'], contains(issue.severity));
      }

      debugPrint(
        jsonEncode({
          'repository': repository.fullName,
          'stars': repository.stars,
          'forks': repository.forks,
          'watchers': repository.watchers,
          'language': repository.language,
          'defaultBranch': repository.defaultBranch,
          'createdAt': repository.createdAt?.toIso8601String(),
          'updatedAt': repository.updatedAt?.toIso8601String(),
          'treeEntries': repository.files.length,
          'treeTruncated': repository.treeTruncated,
          'configurationFiles': repository.configurationFiles.keys.toList(),
          'sourceFilesFetched': repository.sourceFiles.length,
          'technologies': technologyNames.toList()..sort(),
          'analysis': {
            'files': codeAnalysis.filesAnalyzed,
            'totalLines': codeAnalysis.totalLines,
            'codeLines': codeAnalysis.codeLines,
            'blankLines': codeAnalysis.blankLines,
            'commentLines': codeAnalysis.commentLines,
            'todoCount': codeAnalysis.todoCount,
            'fixmeCount': codeAnalysis.fixmeCount,
            'largeFiles': codeAnalysis.largeFilesCount,
            'possibleSecrets': codeAnalysis.possibleSecretsCount,
            'healthScore': codeAnalysis.healthScore,
            'issues': codeAnalysis.issues.length,
          },
        }),
      );
    },
    skip: Platform.environment['RUN_GITHUB_LIVE_TESTS'] == '1'
        ? false
        : 'Set RUN_GITHUB_LIVE_TESTS=1 to make live GitHub API requests.',
    timeout: const Timeout(Duration(minutes: 5)),
  );
}

Map<String, dynamic> _decodeJson(String content) {
  if (content.isEmpty) return {};
  final decoded = jsonDecode(content);
  return decoded is Map<String, dynamic> ? decoded : {};
}

Set<String> _dependencyNames(Map<String, dynamic> packageJson) {
  final dependencies = <String>{};

  for (final section in [
    'dependencies',
    'devDependencies',
    'peerDependencies',
    'optionalDependencies',
  ]) {
    final value = packageJson[section];
    if (value is Map) {
      dependencies.addAll(
        value.keys.map((key) => key.toString().toLowerCase()),
      );
    }
  }

  return dependencies;
}
