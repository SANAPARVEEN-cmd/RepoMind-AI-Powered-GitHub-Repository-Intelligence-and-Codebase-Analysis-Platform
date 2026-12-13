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
    expect(result.codeHealthScore, isNotNull);

    print('Files: ${result.analyzedFiles}');
    print('Lines: ${result.totalLines}');
    print('TODOs: ${result.todoCount}');
    print('Health: ${result.codeHealthScore}');
  });
}
