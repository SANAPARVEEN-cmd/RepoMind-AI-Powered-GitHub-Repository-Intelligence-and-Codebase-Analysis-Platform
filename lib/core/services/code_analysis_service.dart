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
  static const int _complexityWarningThreshold = 20;

  static const Set<String> _sourceExtensions = {
    '.c',
    '.cc',
    '.cpp',
    '.cs',
    '.dart',
    '.go',
    '.h',
    '.hpp',
    '.java',
    '.js',
    '.jsx',
    '.kt',
    '.kts',
    '.mjs',
    '.cjs',
    '.php',
    '.py',
    '.rb',
    '.rs',
    '.sass',
    '.scss',
    '.sh',
    '.sql',
    '.swift',
    '.ts',
    '.tsx',
    '.vue',
    '.svelte',
    '.css',
    '.html',
    '.htm',
  };

  static const Set<String> _excludedDirectories = {
    '.dart_tool',
    '.git',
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

  static final RegExp _todoPattern = RegExp(r'\bTODO\b', caseSensitive: false);

  static final RegExp _fixmePattern = RegExp(
    r'\bFIXME\b',
    caseSensitive: false,
  );

  static final RegExp _complexityPattern = RegExp(
    r'\b(if|for|while|switch|catch)\b|&&|\|\|',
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
    final issueKeys = <String>{};

    void addIssue(CodeAnalysisIssue issue) {
      final key =
          '${issue.filePath}:${issue.lineNumber}:${issue.title.toLowerCase()}';
      if (issueKeys.add(key)) issues.add(issue);
    }

    for (final entry in sourceFiles.entries) {
      final path = entry.key;
      final content = entry.value;
      if (!_isSourceFile(path) || content.contains('\u0000')) continue;

      final lines = content.isEmpty ? <String>[] : content.split('\n');

      if (lines.isNotEmpty && lines.last.isEmpty) {
        lines.removeLast();
      }

      var fileCodeLines = 0;
      var fileBlankLines = 0;
      var fileCommentLines = 0;
      var complexityIndicators = 0;
      var firstComplexityLine = 0;
      var hasCode = false;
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

          final lineComplexity = _complexityPattern.allMatches(line).length;
          complexityIndicators += lineComplexity;
          if (lineComplexity > 0 && firstComplexityLine == 0) {
            firstComplexityLine = lineNumber;
          }
          hasCode = true;
        }

        final hasCommentText =
            commentResult.$1 || _hasInlineComment(line, path);
        final todos = hasCommentText ? _todoPattern.allMatches(line).length : 0;
        final fixmes = hasCommentText
            ? _fixmePattern.allMatches(line).length
            : 0;

        todoCount += todos;
        fixmeCount += fixmes;

        if (todos > 0) {
          addIssue(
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
          addIssue(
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

          addIssue(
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

        addIssue(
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

      if (!hasCode) {
        addIssue(
          CodeAnalysisIssue(
            title: 'Empty or comment-only source file',
            description:
                'No executable source lines were found in this file. '
                'Confirm that the file is intentional or remove it.',
            filePath: path,
            lineNumber: 1,
            severity: 'warning',
          ),
        );
      }

      if (complexityIndicators >= _complexityWarningThreshold) {
        addIssue(
          CodeAnalysisIssue(
            title: 'High control-flow density',
            description:
                'This file contains $complexityIndicators control-flow and '
                'boolean-operator indicators. This is a heuristic signal, '
                'not a full complexity measurement; consider reviewing the '
                'largest functions.',
            filePath: path,
            lineNumber: firstComplexityLine,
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
      complexFiles: fileAnalyses
          .where(
            (file) => file.complexityIndicators >= _complexityWarningThreshold,
          )
          .length,
      suspiciousFiles: issues
          .where((issue) => issue.title == 'Empty or comment-only source file')
          .length,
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
    required int complexFiles,
    required int suspiciousFiles,
  }) {
    var score = 100;

    score -= largeFiles * 5;
    score -= todos;
    score -= fixmes * 3;
    score -= possibleSecrets * 15;
    score -= complexFiles * 4;
    score -= suspiciousFiles * 3;

    return score.clamp(0, 100).toInt();
  }

  bool _isSourceFile(String path) {
    final normalizedPath = path.toLowerCase().replaceAll('\\', '/');
    final segments = normalizedPath.split('/');
    final name = segments.last;
    final extension = name.contains('.') ? '.${name.split('.').last}' : '';

    return _sourceExtensions.contains(extension) &&
        !segments.any(_excludedDirectories.contains) &&
        !name.endsWith('.g.dart') &&
        !name.endsWith('.freezed.dart') &&
        !name.endsWith('.min.js') &&
        !name.endsWith('.min.css');
  }

  bool _hasInlineComment(String line, String filePath) {
    final extension = p.extension(filePath).toLowerCase();
    final markers =
        extension == '.py' || extension == '.sh' || extension == '.rb'
        ? const ['#']
        : extension == '.html' || extension == '.htm'
        ? const ['<!--']
        : const ['//', '/*'];

    return markers.any((marker) {
      final commentStart = line.indexOf(marker);
      if (commentStart < 0) return false;
      final comment = line.substring(commentStart);
      return _todoPattern.hasMatch(comment) || _fixmePattern.hasMatch(comment);
    });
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
