import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/features/dashboard/presentation/ai_repository_insights_section.dart';

void main() {
  testWidgets('shows provider, fallback status, and source evidence', (
    tester,
  ) async {
    await tester.pumpWidget(
      const MaterialApp(
        home: Scaffold(
          body: SingleChildScrollView(
            child: AiRepositoryInsightsSection(
              contextData: {},
              initialAIStatus: 'unavailable',
              initialAIError: 'AI providers were unavailable.',
              initialAIInsights: {
                'provider': 'Deterministic Analysis',
                'analysis_status': 'fallback',
                'fallback_message':
                    'These findings come from deterministic analysis.',
                'repository_explanation': 'One source file was analyzed.',
                'insights': [],
                'source_findings': [
                  {
                    'title': 'TODO comment',
                    'description': 'A TODO marker was detected.',
                    'file_path': 'lib/main.dart',
                    'line_number': 12,
                    'severity': 'warning',
                    'evidence_status': 'observation',
                    'why_it_matters': 'Work remains unfinished.',
                    'recommended_improvement': 'Resolve or track it.',
                    'evidence': '// TODO: finish this',
                  },
                ],
                'recommendations': [],
              },
            ),
          ),
        ),
      ),
    );

    expect(find.textContaining('Deterministic Analysis'), findsOneWidget);
    expect(
      find.textContaining('AI unavailable; deterministic fallback'),
      findsOneWidget,
    );
    expect(find.textContaining('lib/main.dart:12'), findsOneWidget);
    expect(
      find.textContaining('These findings come from deterministic analysis.'),
      findsOneWidget,
    );
    expect(
      find.textContaining('AI providers were unavailable.'),
      findsOneWidget,
    );
    expect(find.text('Retry AI analysis'), findsOneWidget);
  });
}
