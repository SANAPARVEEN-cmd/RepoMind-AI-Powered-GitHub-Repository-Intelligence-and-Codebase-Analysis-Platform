import 'dart:convert';

import 'github_service.dart';

class ArchitectureInsight {
  final String title;
  final String status;
  final String description;
  final String evidence;

  const ArchitectureInsight({
    required this.title,
    required this.status,
    required this.description,
    required this.evidence,
  });
}

class ArchitectureAnalysisService {
  List<ArchitectureInsight> analyze(GitHubRepositoryData repository) {
    final paths = repository.files
        .where((file) => !file.isFolder)
        .map((file) => file.path.toLowerCase().replaceAll('\\', '/'))
        .toSet();
    final configs = {
      for (final entry in repository.configurationFiles.entries)
        entry.key.toLowerCase().replaceAll('\\', '/'): entry.value,
    };
    final sourceFiles = {
      for (final entry in repository.sourceFiles.entries)
        entry.key.toLowerCase().replaceAll('\\', '/'): entry.value,
    };
    final findings = <ArchitectureInsight>[];

    void add(String title, String status, String description, String evidence) {
      findings.add(
        ArchitectureInsight(
          title: title,
          status: status,
          description: description,
          evidence: evidence,
        ),
      );
    }

    final dartFiles = paths.where((path) => path.endsWith('.dart')).length;
    final pubspecs = configs.entries
        .where((entry) => entry.key.endsWith('pubspec.yaml'))
        .toList();
    final flutterDependency = RegExp(
      r'^\s+flutter:\s*\r?\n\s+sdk:\s*flutter\s*$',
      multiLine: true,
    );
    final hasFlutterDependency = pubspecs.any(
      (entry) => flutterDependency.hasMatch(entry.value),
    );

    if (hasFlutterDependency && dartFiles > 0) {
      add(
        'Flutter application',
        'Confirmed',
        'Dart source files and a pubspec manifest declaring the Flutter SDK are present.',
        pubspecs
            .where((entry) => flutterDependency.hasMatch(entry.value))
            .map((entry) => entry.key)
            .join(', '),
      );
    } else if (hasFlutterDependency) {
      add(
        'Flutter dependency',
        'Possible',
        'A pubspec manifest declares the Flutter SDK, but no Dart source file was found.',
        pubspecs
            .where((entry) => flutterDependency.hasMatch(entry.value))
            .map((entry) => entry.key)
            .join(', '),
      );
    } else if (dartFiles > 0 && pubspecs.isNotEmpty) {
      add(
        'Dart application',
        'Confirmed',
        'Dart source files and a pubspec manifest are present.',
        '$dartFiles .dart files; ${pubspecs.first.key}',
      );
    } else if (dartFiles > 0) {
      add(
        'Dart source',
        'Possible',
        'Dart files are present, but no pubspec manifest was fetched.',
        '$dartFiles .dart files',
      );
    }

    final packageJsonEntry = configs.entries
        .where((entry) => entry.key == 'package.json')
        .firstOrNull;
    final packageJson = _decodeJson(packageJsonEntry?.value ?? '');
    final dependencies = <String>{};
    for (final section in [
      'dependencies',
      'devDependencies',
      'peerDependencies',
      'optionalDependencies',
    ]) {
      final values = packageJson[section];
      if (values is Map) {
        dependencies.addAll(
          values.keys.map((value) => value.toString().toLowerCase()),
        );
      }
    }

    if (dependencies.contains('react')) {
      add(
        'React frontend indicator',
        'Possible',
        'React is declared in the package manifest; its use in an application entry point was not verified.',
        'package.json: react dependency',
      );
    }

    final pythonConfig = configs.entries
        .where(
          (entry) =>
              entry.key.endsWith('requirements.txt') ||
              entry.key.endsWith('pyproject.toml') ||
              entry.key.endsWith('pipfile'),
        )
        .map((entry) => '${entry.key}\n${entry.value.toLowerCase()}')
        .join('\n');
    final manageScripts = paths
        .where((path) => path.split('/').last == 'manage.py')
        .toList();
    if (manageScripts.isNotEmpty || pythonConfig.contains('django')) {
      add(
        'Django backend',
        manageScripts.isNotEmpty ? 'Confirmed' : 'Possible',
        manageScripts.isNotEmpty ? 'A manage.py entry point is present.' : 'Django is declared in Python dependency configuration; runtime use was not verified.',
        manageScripts.isNotEmpty
            ? manageScripts.join(', ')
            : 'Django dependency in Python configuration',
      );
    }

    final allSource = sourceFiles.values.join('\n');
    final hasConfirmedApiCalls = RegExp(
      r'\b(?:axios|fetch|Dio)\s*\(|\bhttp\.(?:get|post|put|patch|delete)\s*\(',
      caseSensitive: false,
    ).hasMatch(allSource);
    final hasPossibleApiCalls = RegExp(
      r'\b(?:client|httpClient|apiClient)\.(?:get|post|put|patch|delete)\s*\(',
      caseSensitive: false,
    ).hasMatch(allSource);
    final allConfiguration = configs.values.join('\n').toLowerCase();
    final hasApiDependency =
        dependencies.contains('axios') ||
        dependencies.contains('dio') ||
        dependencies.contains('http') ||
        pythonConfig.contains('requests') ||
        pythonConfig.contains('httpx') ||
        RegExp(
          r'^\s*(?:http|dio|requests|httpx)\s*[:=]',
          multiLine: true,
        ).hasMatch(allConfiguration);
    if (hasConfirmedApiCalls || hasPossibleApiCalls || hasApiDependency) {
      add(
        'API integration',
        hasConfirmedApiCalls ? 'Confirmed' : 'Possible',
        hasConfirmedApiCalls
            ? 'Fetched source contains recognizable HTTP client call patterns.'
            : hasPossibleApiCalls
            ? 'Fetched source contains a generic client HTTP-method pattern that may indicate an API call.'
            : 'A common HTTP client dependency is declared, but no call site was verified in fetched source.',
        hasConfirmedApiCalls
            ? 'HTTP call pattern in fetched source'
            : hasPossibleApiCalls
            ? 'Generic client HTTP-method pattern in fetched source'
            : 'HTTP client dependency in configuration',
      );
    }

    final hasFirebaseConfig = paths.any(
      (path) =>
          path == 'firebase.json' ||
          path.endsWith('/firebase.json') ||
          path == '.firebaserc' ||
          path.endsWith('/.firebaserc'),
    );
    final hasFirebaseDependency =
        dependencies.contains('firebase') ||
        dependencies.contains('firebase_core') ||
        dependencies.contains('firebase_auth') ||
        dependencies.contains('cloud_firestore') ||
        configs.keys.any(
          (path) =>
              path.endsWith('pubspec.yaml') &&
              RegExp(
                r'^\s+(firebase_core|firebase_auth|cloud_firestore):',
                multiLine: true,
              ).hasMatch(configs[path]!),
        );
    final hasFirebaseSource = RegExp(
      r'''(?:package:firebase_|from\s+['"]firebase|require\(['"]firebase)''',
      caseSensitive: false,
    ).hasMatch(allSource);
    if (hasFirebaseConfig || hasFirebaseDependency || hasFirebaseSource) {
      add(
        'Firebase integration',
        hasFirebaseConfig ? 'Confirmed' : 'Possible',
        hasFirebaseConfig
            ? 'A Firebase configuration file is present in the repository.'
            : 'A Firebase dependency or import is present; runtime integration was not verified.',
        hasFirebaseConfig
            ? 'Firebase configuration file in repository tree'
            : hasFirebaseDependency
            ? 'Firebase dependency in configuration'
            : 'Firebase import in fetched source',
      );
    }

    final databaseDependencies = <String, String>{
      'sqflite': 'SQLite (sqflite)',
      'drift': 'SQLite (Drift)',
      'hive': 'Hive',
      'isar': 'Isar',
      'cloud_firestore': 'Cloud Firestore',
      'mongoose': 'MongoDB (Mongoose)',
      'mongodb': 'MongoDB',
      'pg': 'PostgreSQL',
      'psycopg': 'PostgreSQL',
      'sqlalchemy': 'SQLAlchemy',
      'mysql': 'MySQL',
      'prisma': 'Prisma',
    };
    final dependencyConfig = configs.values.join('\n').toLowerCase();
    for (final entry in databaseDependencies.entries) {
      if (dependencies.contains(entry.key) ||
          RegExp('\\b${RegExp.escape(entry.key)}\\b').hasMatch(pythonConfig) ||
          RegExp('\\b${RegExp.escape(entry.key)}\\b')
              .hasMatch(dependencyConfig)) {
        add(
          'Database: ${entry.value}',
          'Possible',
          'A database client or ORM dependency/configuration indicator is present; active usage was not verified.',
          '${entry.key} dependency/configuration indicator',
        );
      }
    }

    final pathSegments = paths
        .expand((path) => path.split('/').take(path.split('/').length - 1))
        .toSet();
    if (pathSegments.contains('features') || pathSegments.contains('modules')) {
      final folders = [
        if (pathSegments.contains('features')) 'features/',
        if (pathSegments.contains('modules')) 'modules/',
      ];
      add(
        'Feature-oriented folders',
        'Observed',
        'Repository paths group implementation under feature/module directories.',
        folders.join(', '),
      );
    }

    const layerFolders = {
      'presentation',
      'domain',
      'data',
      'services',
      'repositories',
      'models',
      'controllers',
    };
    final observedLayers = pathSegments.intersection(layerFolders).toList()
      ..sort();
    if (observedLayers.isNotEmpty) {
      add(
        'Layer-oriented folders',
        observedLayers.length >= 2 ? 'Observed' : 'Possible',
        observedLayers.length >= 2
            ? 'Multiple common layer folders are present; this indicates organization by responsibility, not proven dependency direction.'
            : 'One common layer folder is present, which may indicate responsibility-based organization.',
        observedLayers.map((folder) => '$folder/').join(', '),
      );
    }

    return findings;
  }

  Map<String, dynamic> _decodeJson(String content) {
    if (content.isEmpty) return {};

    try {
      final value = jsonDecode(content);
      return value is Map<String, dynamic> ? value : {};
    } on FormatException {
      return {};
    }
  }
}
