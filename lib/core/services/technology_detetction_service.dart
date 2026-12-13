import 'dart:convert';

import 'github_service.dart';

class LanguageDistribution {
  final String language;
  final int fileCount;
  final double percentage;

  const LanguageDistribution({
    required this.language,
    required this.fileCount,
    required this.percentage,
  });
}

class DetectedTechnology {
  final String name;
  final String category;
  final String evidence;
  final int matchedFiles;

  const DetectedTechnology({
    required this.name,
    required this.category,
    required this.evidence,
    required this.matchedFiles,
  });
}

class TechnologyDetectionService {
  static const Map<String, String> _sourceLanguages = {
    '.dart': 'Dart',
    '.py': 'Python',
    '.js': 'JavaScript',
    '.jsx': 'JavaScript',
    '.mjs': 'JavaScript',
    '.cjs': 'JavaScript',
    '.ts': 'TypeScript',
    '.tsx': 'TypeScript',
    '.java': 'Java',
    '.kt': 'Kotlin',
    '.kts': 'Kotlin',
    '.swift': 'Swift',
    '.go': 'Go',
    '.rs': 'Rust',
    '.php': 'PHP',
    '.cs': 'C#',
    '.c': 'C',
    '.h': 'C',
    '.cc': 'C++',
    '.cpp': 'C++',
    '.hpp': 'C++',
    '.rb': 'Ruby',
    '.sh': 'Shell',
    '.sql': 'SQL',
    '.html': 'HTML',
    '.htm': 'HTML',
    '.css': 'CSS',
    '.scss': 'CSS',
    '.sass': 'CSS',
    '.vue': 'Vue',
    '.svelte': 'Svelte',
  };

  static const Set<String> _excludedDirectories = {
    '.git',
    '.dart_tool',
    'build',
    'coverage',
    'dist',
    'generated',
    'node_modules',
    'out',
    'pods',
    'target',
    'vendor',
  };

  List<LanguageDistribution> languageDistribution(List<GitHubFileEntry> files) {
    final counts = <String, int>{};

    for (final file in files) {
      if (file.isFolder) continue;

      final path = file.path.toLowerCase().replaceAll('\\', '/');
      final segments = path.split('/');
      final name = segments.last;

      if (segments.any(_excludedDirectories.contains) ||
          name.endsWith('.g.dart') ||
          name.endsWith('.freezed.dart') ||
          name.endsWith('.min.js') ||
          name.endsWith('.min.css')) {
        continue;
      }

      final extension = name.contains('.') ? '.${name.split('.').last}' : '';
      final language = _sourceLanguages[extension];

      if (language != null) {
        counts.update(language, (count) => count + 1, ifAbsent: () => 1);
      }
    }

    final total = counts.values.fold<int>(0, (sum, count) => sum + count);
    if (total == 0) return const [];

    final distribution =
        counts.entries
            .map(
              (entry) => LanguageDistribution(
                language: entry.key,
                fileCount: entry.value,
                percentage: entry.value * 100 / total,
              ),
            )
            .toList()
          ..sort((a, b) {
            final countOrder = b.fileCount.compareTo(a.fileCount);
            return countOrder != 0
                ? countOrder
                : a.language.compareTo(b.language);
          });

    return distribution;
  }

  List<DetectedTechnology> detect(
    List<GitHubFileEntry> files, {
    Map<String, String> configurationFiles = const {},
  }) {
    final paths = files
        .where((file) => !file.isFolder)
        .map((file) => file.path.toLowerCase())
        .toSet();

    final results = <DetectedTechnology>[];

    void add(String name, String category, String evidence, int matches) {
      if (matches > 0 && !results.any((item) => item.name == name)) {
        results.add(
          DetectedTechnology(
            name: name,
            category: category,
            evidence: evidence,
            matchedFiles: matches,
          ),
        );
      }
    }

    bool has(String path) => paths.contains(path.toLowerCase());

    int count(List<String> extensions) => paths
        .where(
          (path) => extensions.any((extension) => path.endsWith(extension)),
        )
        .length;

    String content(String name) =>
        configurationFiles.entries
            .where((entry) => entry.key.toLowerCase() == name.toLowerCase())
            .map((entry) => entry.value)
            .firstOrNull ??
        '';

    // Programming languages.
    final dart = count(['.dart']);
    final python = count(['.py']);
    final js = count(['.js', '.jsx', '.mjs', '.cjs']);
    final ts = count(['.ts', '.tsx']);
    final java = count(['.java']);
    final kotlin = count(['.kt', '.kts']);
    final swift = count(['.swift']);
    final go = count(['.go']);
    final rust = count(['.rs']);
    final php = count(['.php']);
    final html = count(['.html', '.htm']);
    final css = count(['.css', '.scss', '.sass']);

    add('Dart', 'Languages', '.dart source files', dart);
    add('Python', 'Languages', '.py source files', python);
    add('JavaScript', 'Languages', 'JavaScript source files', js);
    add('TypeScript', 'Languages', 'TypeScript source files', ts);
    add('Java', 'Languages', '.java source files', java);
    add('Kotlin', 'Languages', 'Kotlin source files', kotlin);
    add('Swift', 'Languages', '.swift source files', swift);
    add('Go', 'Languages', '.go source files', go);
    add('Rust', 'Languages', '.rs source files', rust);
    add('PHP', 'Languages', '.php source files', php);
    add('HTML', 'Languages', 'HTML files', html);
    add('CSS', 'Languages', 'Stylesheet files', css);

    // Configuration file contents.
    final packageJson = _decodeJson(content('package.json'));
    final pubspecs = configurationFiles.entries
        .where(
          (entry) =>
              entry.key.toLowerCase() == 'pubspec.yaml' ||
              entry.key.toLowerCase().endsWith('/pubspec.yaml'),
        )
        .map((entry) => entry.value)
        .toList();
    final requirements = content('requirements.txt');
    final pyproject = content('pyproject.toml');
    final composer = _decodeJson(content('composer.json'));

    final packageDependencies = <String>{};

    for (final section in [
      'dependencies',
      'devDependencies',
      'peerDependencies',
      'optionalDependencies',
    ]) {
      final value = packageJson[section];

      if (value is Map) {
        packageDependencies.addAll(
          value.keys.map((key) => key.toString().toLowerCase()),
        );
      }
    }

    // Flutter and Dart packages.
    final flutterManifests = pubspecs
        .where(
          (pubspec) =>
              pubspec.contains(RegExp(r'^[ \t]+flutter\s*:', multiLine: true)),
        )
        .length;

    if (flutterManifests > 0) {
      add(
        'Flutter',
        'Frameworks & Platforms',
        'Flutter dependency found in $flutterManifests pubspec.yaml '
            'manifest${flutterManifests == 1 ? '' : 's'}',
        flutterManifests,
      );
    }

    // JavaScript ecosystem.
    if (has('package.json')) {
      add(
        'Node.js ecosystem',
        'Frameworks & Platforms',
        'package.json found',
        1,
      );
    }

    if (packageDependencies.contains('react')) {
      add(
        'React',
        'Frameworks & Platforms',
        'react dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('next')) {
      add(
        'Next.js',
        'Frameworks & Platforms',
        'next dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('vue')) {
      add(
        'Vue.js',
        'Frameworks & Platforms',
        'vue dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('@angular/core')) {
      add(
        'Angular',
        'Frameworks & Platforms',
        '@angular/core dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('vite')) {
      add('Vite', 'Build Tools', 'vite dependency in package.json', 1);
    }

    if (packageDependencies.contains('tailwindcss')) {
      add(
        'Tailwind CSS',
        'Styling',
        'tailwindcss dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('express')) {
      add(
        'Express.js',
        'Frameworks & Platforms',
        'express dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('typescript')) {
      add(
        'TypeScript',
        'Languages',
        'typescript dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('firebase')) {
      add(
        'Firebase',
        'Backend Platforms',
        'firebase dependency in package.json',
        1,
      );
    }

    if (packageDependencies.contains('@supabase/supabase-js')) {
      add(
        'Supabase',
        'Backend Platforms',
        '@supabase/supabase-js dependency in package.json',
        1,
      );
    }

    // Python ecosystem.
    final pythonDependencies = '$requirements\n$pyproject'.toLowerCase();

    final hasDjangoManageScript = paths.any(
      (path) => path.split('/').last == 'manage.py',
    );

    if (hasDjangoManageScript || pythonDependencies.contains('django')) {
      add(
        'Django',
        'Frameworks & Platforms',
        hasDjangoManageScript
            ? 'manage.py found'
            : 'Django dependency found in Python configuration',
        1,
      );
    }

    if (pythonDependencies.contains('fastapi')) {
      add(
        'FastAPI',
        'Frameworks & Platforms',
        'FastAPI dependency found in Python configuration',
        1,
      );
    }

    if (pythonDependencies.contains('flask')) {
      add(
        'Flask',
        'Frameworks & Platforms',
        'Flask dependency found in Python configuration',
        1,
      );
    }

    if (has('requirements.txt') || has('pyproject.toml') || has('pipfile')) {
      add(
        'Python environment',
        'Package Management',
        'Python dependency configuration found',
        1,
      );
    }

    // Other ecosystems.
    if (has('pom.xml')) {
      add('Maven', 'Build Tools', 'pom.xml', 1);
    }

    if (has('build.gradle') || has('build.gradle.kts')) {
      add('Gradle', 'Build Tools', 'Gradle configuration', 1);
    }

    if (has('cargo.toml')) {
      add('Cargo', 'Build Tools', 'Cargo.toml', 1);
    }

    if (has('go.mod')) {
      add('Go Modules', 'Package Management', 'go.mod', 1);
    }

    if (has('composer.json')) {
      add('Composer', 'Package Management', 'composer.json', 1);
    }

    if (composer.containsKey('laravel/framework')) {
      add(
        'Laravel',
        'Frameworks & Platforms',
        'laravel/framework dependency in composer.json',
        1,
      );
    }

    if (paths.any((path) => path.split('/').last == 'dockerfile')) {
      add('Docker', 'DevOps', 'Dockerfile', 1);
    }

    if (paths.any((path) => path.startsWith('.github/workflows/'))) {
      add('GitHub Actions', 'CI/CD', 'GitHub workflow files', 1);
    }

    if (has('firebase.json') || has('.firebaserc')) {
      add('Firebase', 'Backend Platforms', 'Firebase configuration files', 1);
    }

    if (has('supabase/config.toml')) {
      add('Supabase', 'Backend Platforms', 'Supabase config file', 1);
    }

    return results;
  }

  Map<String, dynamic> _decodeJson(String value) {
    if (value.isEmpty) return {};

    try {
      final decoded = jsonDecode(value);

      if (decoded is Map<String, dynamic>) {
        return decoded;
      }
    } catch (_) {
      // Invalid or unavailable JSON should not stop analysis.
    }

    return {};
  }
}
