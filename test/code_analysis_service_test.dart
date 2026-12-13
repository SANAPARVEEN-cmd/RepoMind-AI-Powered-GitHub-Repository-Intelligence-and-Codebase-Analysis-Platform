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
}
