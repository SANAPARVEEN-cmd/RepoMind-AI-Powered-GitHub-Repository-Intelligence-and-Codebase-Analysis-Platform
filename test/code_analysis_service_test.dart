import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/code_analysis_service.dart';

void main() {
  test('analyzes source code and detects issues', () {
    final service = CodeAnalysisService();

    final result = service.analyze({
      'lib/main.dart': '''
// Main application
void main() {
  // TODO: improve startup
  const apiKey = "example_placeholder_key";
  print("Hello");
}
''',
      'lib/example.py': '''
# Python example
def hello():
    print("Hello")
''',
    });

    expect(result.hasSourceFiles, isTrue);
    expect(result.analyzedFiles, 2);
    expect(result.todoCount, 1);
    expect(result.possibleSecretCount, 1);
    expect(result.codeHealthScore, isNotNull);
  });

  test('counts CRLF lines and reports issue locations and severity', () {
    final result = CodeAnalysisService().analyze({
      'lib/example.dart':
          '// TODO: finish this\r\n'
          '\r\n'
          'void main() {\r\n'
          '  // FIXME: investigate\r\n'
          '  const apiKey = "sample-value-long-enough";\r\n'
          '}\r\n',
    });

    expect(result.totalLines, 6);
    expect(result.codeLines, 3);
    expect(result.blankLines, 1);
    expect(result.commentLines, 2);
    expect(result.todoCount, 1);
    expect(result.fixmeCount, 1);
    expect(result.possibleSecretsCount, 1);
    expect(result.healthScore, 81);
    expect(
      result.issues.map(
        (issue) => (issue.title, issue.lineNumber, issue.severity),
      ),
      containsAll([
        ('TODO comment', 1, 'info'),
        ('FIXME comment', 4, 'warning'),
        ('Possible hardcoded secret', 5, 'critical'),
      ]),
    );
  });

  test('does not count a trailing newline as an extra line', () {
    final result = CodeAnalysisService().analyze({
      'lib/example.dart': 'first();\nsecond();\n',
    });

    expect(result.totalLines, 2);
    expect(result.fileAnalyses.single.totalLines, 2);
  });

  test('applies the large-file threshold to logical lines', () {
    final service = CodeAnalysisService();
    final belowThreshold = service.analyze({
      'below.dart': '${List.filled(500, 'line').join('\n')}\n',
    });
    final aboveThreshold = service.analyze({
      'above.dart': List.filled(501, 'line').join('\n'),
    });

    expect(belowThreshold.largeFilesCount, 0);
    expect(aboveThreshold.largeFilesCount, 1);
    expect(aboveThreshold.issues.single.lineNumber, 1);
  });

  test('returns an unavailable score when no source files are analyzed', () {
    final result = CodeAnalysisService().analyze({});

    expect(result.hasSourceFiles, isFalse);
    expect(result.codeHealthScore, isNull);
    expect(result.healthScore, 100);
    expect(result.totalLines, 0);
  });

  test('reports an empty fetched source file at line one', () {
    final result = CodeAnalysisService().analyze({'lib/empty.dart': ''});

    expect(result.filesAnalyzed, 1);
    expect(result.totalLines, 0);
    expect(result.issues.single.title, 'Empty or comment-only source file');
    expect(result.issues.single.filePath, 'lib/empty.dart');
    expect(result.issues.single.lineNumber, 1);
  });

  test('counts TODO and FIXME markers in comments, not string literals', () {
    final result = CodeAnalysisService().analyze({
      'lib/notes.dart':
          'const label = "TODO: not a comment";\n'
          'run(); // TODO: follow up\n'
          '/* FIXME: inspect */',
    });

    expect(result.todoCount, 1);
    expect(result.fixmeCount, 1);
    expect(
      result.issues.map((issue) => (issue.title, issue.lineNumber)),
      containsAll([('TODO comment', 2), ('FIXME comment', 3)]),
    );
  });

  test(
    'ignores non-source and generated files and flags supported concerns',
    () {
      final result = CodeAnalysisService().analyze({
        'README.md': 'TODO: this is documentation, not source',
        'build/generated.dart': 'TODO: generated code',
        'lib/empty.dart': ' // only a comment\n',
        'lib/complex.dart': List.filled(
          20,
          'if (one && two) { call(); }',
        ).join('\n'),
      });

      expect(result.filesAnalyzed, 2);
      expect(result.todoCount, 0);
      expect(
        result.issues.map((issue) => issue.title),
        containsAll([
          'Empty or comment-only source file',
          'High control-flow density',
        ]),
      );
      expect(
        result.issues.map((issue) => issue.severity),
        everyElement(anyOf('warning', 'critical', 'info')),
      );
      expect(result.issues.every((issue) => issue.lineNumber > 0), isTrue);
    },
  );
}
