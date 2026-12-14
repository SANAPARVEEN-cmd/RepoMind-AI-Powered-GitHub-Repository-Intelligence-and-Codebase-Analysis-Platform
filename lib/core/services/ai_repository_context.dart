import 'dart:math' as math;

import 'architecture_analysis_service.dart';
import 'code_analysis_service.dart';
import 'github_service.dart';
import 'technology_detetction_service.dart';

class AiRepositoryContext {
  static const int _maxSourceCandidates = 10;
  static const int _maxCandidateCharacters = 1400;

  static Map<String, dynamic> fromRepository({
    required GitHubRepositoryData repository,
    required CodeAnalysisResult analysis,
  }) {
    final detector = TechnologyDetectionService();
    final technologies = detector.detect(
      repository.files,
      configurationFiles: repository.configurationFiles,
    );
    final architecture = ArchitectureAnalysisService().analyze(repository);
    final issuePaths = <String, CodeAnalysisIssue>{};
    for (final issue in analysis.issues) {
      issuePaths.putIfAbsent(issue.filePath, () => issue);
    }

    final issuePathsSet = issuePaths.keys.toSet();
    final sourceEntries = repository.sourceFiles.entries.toList()
      ..sort((left, right) {
        final scoreComparison = _sourcePriority(
          right.key,
          issuePathsSet,
        ).compareTo(
          _sourcePriority(left.key, issuePathsSet),
        );
        return scoreComparison != 0
            ? scoreComparison
            : left.key.compareTo(right.key);
      });
    final sourceContext = <Map<String, dynamic>>[];
    for (final entry in sourceEntries.take(_maxSourceCandidates)) {
      final lines = entry.value.split('\n');
      final issue = issuePaths[entry.key];
      final start = issue == null
          ? 0
          : math.max(0, issue.lineNumber - 11);
      final end = math.min(lines.length, start + 40);
      final snippet = lines.sublist(start, end).join('\n');
      if (snippet.trim().isEmpty) continue;
      sourceContext.add({
        'file_path': entry.key,
        'line_start': start + 1,
        'snippet': snippet.substring(
          0,
          math.min(snippet.length, _maxCandidateCharacters),
        ),
      });
    }

    final configurationContext = repository.configurationFiles.entries
        .take(4)
        .map(
          (entry) => {
            'file_path': entry.key,
            'snippet': entry.value.substring(
              0,
              math.min(entry.value.length, 1000),
            ),
          },
        )
        .toList(growable: false);

    return {
      'repository': {
        'name': repository.name,
        'full_name': repository.fullName,
        'url': repository.htmlUrl,
        'description': repository.description,
        'stars': repository.stars,
        'forks': repository.forks,
      },
      'detected_technologies': technologies
          .take(30)
          .map(
            (technology) => {
              'name': technology.name,
              'category': technology.category,
              'evidence': technology.evidence,
              'matched_files': technology.matchedFiles,
            },
          )
          .toList(growable: false),
      'language_distribution': detector
          .languageDistribution(repository.files)
          .map(
            (language) => {
              'language': language.language,
              'file_count': language.fileCount,
              'percentage': language.percentage,
            },
          )
          .toList(growable: false),
      'file_paths': repository.files
          .take(80)
          .map((file) => file.path)
          .toList(growable: false),
      'code_metrics': {
        'analyzed_files': analysis.filesAnalyzed,
        'total_lines': analysis.totalLines,
        'code_lines': analysis.codeLines,
        'todo_count': analysis.todoCount,
        'fixme_count': analysis.fixmeCount,
        'large_files_count': analysis.largeFilesCount,
        'possible_secrets_count': analysis.possibleSecretsCount,
        'health_score': analysis.healthScore,
      },
      'analysis_findings': analysis.issues
          .take(60)
          .map(_findingToJson)
          .toList(growable: false),
      'technical_debt_findings': analysis.issues
          .take(60)
          .map(_findingToJson)
          .toList(growable: false),
      'architecture_insights': architecture
          .map(
            (insight) => {
              'title': insight.title,
              'status': insight.status,
              'description': insight.description,
              'evidence': insight.evidence,
            },
          )
          .toList(growable: false),
      'source_context': sourceContext,
      'configuration_context': configurationContext,
    };
  }

  static Map<String, dynamic> _findingToJson(CodeAnalysisIssue issue) => {
    'title': issue.title,
    'description': issue.description,
    'file_path': issue.filePath,
    'line_number': issue.lineNumber,
    'severity': issue.severity,
  };

  static int _sourcePriority(String path, Set<String> issuePaths) {
    final normalized = path.toLowerCase().replaceAll('\\', '/');
    final basename = normalized.split('/').last;
    var score = issuePaths.contains(path) ? 100 : 0;
    if (const {
      'main.dart',
      'main.py',
      'main.js',
      'main.ts',
      'index.js',
      'index.ts',
      'index.tsx',
      'app.js',
      'app.ts',
      'app.tsx',
      'server.js',
      'server.ts',
      'manage.py',
    }.contains(basename)) {
      score += 60;
    }
    if (RegExp(r'(service|api|client|auth)').hasMatch(normalized)) {
      score += 40;
    }
    if (RegExp(r'(controller|repository|route)').hasMatch(normalized)) {
      score += 25;
    }
    if (RegExp(r'(test|spec|fixture|mock)').hasMatch(normalized)) {
      score -= 20;
    }
    return score;
  }
}
