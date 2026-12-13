import 'package:path/path.dart' as p;

class CodeAnalysisIssue {
  final String title;
  final String description;
  final String filePath;
  final int lineNumber;
  final String severity;

  const CodeAnalysisIssue({
    required this.title,
    required this.description,
    required this.filePath,
    required this.lineNumber,
    required this.severity,
  });

  // Compatibility with RepositoryOverviewScreen.
  String get type => title.toLowerCase().replaceAll(' ', '_');

  String get message => description;
}

class CodeFileAnalysis {
  final String filePath;
  final int totalLines;
  final int codeLines;
  final int blankLines;
  final int commentLines;
  final int complexityIndicators;

  const CodeFileAnalysis({
    required this.filePath,
    required this.totalLines,
    required this.codeLines,
    required this.blankLines,
    required this.commentLines,
    required this.complexityIndicators,
  });
}

class CodeAnalysisResult {
  final int filesAnalyzed;
  final int totalLines;
  final int codeLines;
  final int blankLines;
  final int commentLines;
  final int todoCount;
  final int fixmeCount;
  final int largeFilesCount;
  final int possibleSecretsCount;
  final int healthScore;
  final List<CodeFileAnalysis> fileAnalyses;
  final List<CodeAnalysisIssue> issues;

  const CodeAnalysisResult({
    required this.filesAnalyzed,
    required this.totalLines,
    required this.codeLines,
    required this.blankLines,
    required this.commentLines,
    required this.todoCount,
    required this.fixmeCount,
    required this.largeFilesCount,
    required this.possibleSecretsCount,
    required this.healthScore,
    required this.fileAnalyses,
    required this.issues,
  });

  // Compatibility getters used by RepositoryOverviewScreen.

  int get analyzedFiles => filesAnalyzed;

  int? get codeHealthScore => hasSourceFiles ? healthScore : null;

  int get largeFileCount => largeFilesCount;

  int get possibleSecretCount => possibleSecretsCount;

  bool get hasSourceFiles => filesAnalyzed > 0;
}

class CodeAnalysisService {
  static const int _largeFileThreshold = 500;

  static final RegExp _todoPattern = RegExp(r'\bTODO\b', caseSensitive: false);

  static final RegExp _fixmePattern = RegExp(
    r'\bFIXME\b',
    caseSensitive: false,
  );

  static final RegExp _complexityPattern = RegExp(
    r'\b(if|else if|for|while|switch|case|catch)\b|&&|\|\||\?',
  );

  // Heuristic patterns. Matched values are never returned or logged.
  static final List<RegExp> _secretPatterns = [
    RegExp(
      r'''(api[_-]?key|secret[_-]?key|access[_-]?token)\s*[:=]\s*['"][^'"]{8,}['"]''',
      caseSensitive: false,
    ),
    RegExp(
      r'''(password|passwd)\s*[:=]\s*['"][^'"]{4,}['"]''',
      caseSensitive: false,
    ),
    RegExp(r'-----BEGIN (RSA |EC |OPENSSH )?PRIVATE KEY-----'),
    RegExp(r'\bgh[pousr]_[A-Za-z0-9]{30,}\b'),
  ];

  CodeAnalysisResult analyze(Map<String, String> sourceFiles) {
    final fileAnalyses = <CodeFileAnalysis>[];
    final issues = <CodeAnalysisIssue>[];

    var totalLines = 0;
    var codeLines = 0;
    var blankLines = 0;
    var commentLines = 0;
    var todoCount = 0;
    var fixmeCount = 0;
    var largeFilesCount = 0;
    var possibleSecretsCount = 0;

    for (final entry in sourceFiles.entries) {
      final path = entry.key;
      final content = entry.value;
      final lines = content.isEmpty ? <String>[] : content.split('\n');

      if (lines.isNotEmpty && lines.last.isEmpty) {
        lines.removeLast();
      }

      var fileCodeLines = 0;
      var fileBlankLines = 0;
      var fileCommentLines = 0;
      var complexityIndicators = 0;
      var insideBlockComment = false;

      totalLines += lines.length;

      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        final trimmed = line.trim();
        final lineNumber = index + 1;

        if (trimmed.isEmpty) {
          blankLines++;
          fileBlankLines++;
          continue;
        }

        final commentResult = _isCommentLine(trimmed, insideBlockComment, path);

        insideBlockComment = commentResult.$2;

        if (commentResult.$1) {
          commentLines++;
          fileCommentLines++;
        } else {
          codeLines++;
          fileCodeLines++;

          complexityIndicators += _complexityPattern.allMatches(line).length;
        }

        final todos = _todoPattern.allMatches(line).length;
        final fixmes = _fixmePattern.allMatches(line).length;

        todoCount += todos;
        fixmeCount += fixmes;

        if (todos > 0) {
          issues.add(
            CodeAnalysisIssue(
              title: 'TODO comment',
              description: 'This line contains a TODO comment.',
              filePath: path,
              lineNumber: lineNumber,
              severity: 'info',
            ),
          );
        }

        if (fixmes > 0) {
          issues.add(
            CodeAnalysisIssue(
              title: 'FIXME comment',
              description: 'This line contains a FIXME comment.',
              filePath: path,
              lineNumber: lineNumber,
              severity: 'warning',
            ),
          );
        }

        if (_containsPossibleSecret(line)) {
          possibleSecretsCount++;

          issues.add(
            CodeAnalysisIssue(
              title: 'Possible hardcoded secret',
              description:
                  'This line may contain a credential or private key. '
                  'Review it and rotate the credential if it is genuine.',
              filePath: path,
              lineNumber: lineNumber,
              severity: 'critical',
            ),
          );
        }
      }

      if (lines.length > _largeFileThreshold) {
        largeFilesCount++;

        issues.add(
          CodeAnalysisIssue(
            title: 'Large source file',
            description:
                'This file contains ${lines.length} lines. '
                'Consider splitting it into smaller modules.',
            filePath: path,
            lineNumber: 1,
            severity: 'warning',
          ),
        );
      }

      fileAnalyses.add(
        CodeFileAnalysis(
          filePath: path,
          totalLines: lines.length,
          codeLines: fileCodeLines,
          blankLines: fileBlankLines,
          commentLines: fileCommentLines,
          complexityIndicators: complexityIndicators,
        ),
      );
    }

    final healthScore = _calculateHealthScore(
      largeFiles: largeFilesCount,
      todos: todoCount,
      fixmes: fixmeCount,
      possibleSecrets: possibleSecretsCount,
    );

    return CodeAnalysisResult(
      filesAnalyzed: fileAnalyses.length,
      totalLines: totalLines,
      codeLines: codeLines,
      blankLines: blankLines,
      commentLines: commentLines,
      todoCount: todoCount,
      fixmeCount: fixmeCount,
      largeFilesCount: largeFilesCount,
      possibleSecretsCount: possibleSecretsCount,
      healthScore: healthScore,
      fileAnalyses: fileAnalyses,
      issues: issues,
    );
  }

  bool _containsPossibleSecret(String line) {
    return _secretPatterns.any((pattern) => pattern.hasMatch(line));
  }

  int _calculateHealthScore({
    required int largeFiles,
    required int todos,
    required int fixmes,
    required int possibleSecrets,
  }) {
    var score = 100;

    score -= largeFiles * 5;
    score -= todos;
    score -= fixmes * 3;
    score -= possibleSecrets * 15;

    return score.clamp(0, 100).toInt();
  }

  (bool, bool) _isCommentLine(
    String line,
    bool insideBlockComment,
    String filePath,
  ) {
    final extension = p.extension(filePath).toLowerCase();

    if (insideBlockComment) {
      return (true, !line.contains('*/'));
    }

    if (line.startsWith('//') ||
        line.startsWith('/*') ||
        line.startsWith('*')) {
      return (true, line.startsWith('/*') && !line.contains('*/'));
    }

    if (extension == '.py' ||
        extension == '.sh' ||
        extension == '.rb' ||
        extension == '.yaml' ||
        extension == '.yml') {
      return (line.startsWith('#'), false);
    }

    if (extension == '.html' || extension == '.xml') {
      return (line.startsWith('<!--'), !line.contains('-->'));
    }

    return (false, false);
  }
}
