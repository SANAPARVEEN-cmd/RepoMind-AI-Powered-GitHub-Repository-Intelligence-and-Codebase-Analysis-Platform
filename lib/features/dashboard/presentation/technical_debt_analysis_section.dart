import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/code_analysis_service.dart';

class TechnicalDebtAnalysisSection extends StatelessWidget {
  final CodeAnalysisResult analysis;

  const TechnicalDebtAnalysisSection({super.key, required this.analysis});

  @override
  Widget build(BuildContext context) {
    final visibleIssues = analysis.issues.take(30).toList();
    final hiddenIssueCount = analysis.issues.length - visibleIssues.length;
    final criticalCount = _countSeverity('critical');
    final warningCount = _countSeverity('warning');
    final infoCount = _countSeverity('info');

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 28),
        const Text(
          'Technical Debt Analysis',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Maintainability concerns supported by the fetched source code.',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 16),
        _DebtPanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                analysis.hasSourceFiles
                    ? '${analysis.issues.length} detected findings'
                    : 'Findings unavailable',
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 15,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                analysis.hasSourceFiles
                    ? '$criticalCount critical · $warningCount warning · '
                          '$infoCount info'
                    : 'No source content was available to assess.',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (analysis.hasSourceFiles && analysis.issues.isEmpty)
          const _DebtPanel(
            child: Text(
              'No supported maintainability findings were detected in the fetched source files.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
                height: 1.5,
              ),
            ),
          )
        else
          ...visibleIssues.map(
            (issue) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _DebtFinding(issue: issue),
            ),
          ),
        if (hiddenIssueCount > 0)
          Padding(
            padding: const EdgeInsets.only(top: 2),
            child: Text(
              '$hiddenIssueCount additional findings not shown.',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
          ),
        const SizedBox(height: 12),
        const Text(
          'These findings are heuristic and limited to the source files fetched from GitHub.',
          style: TextStyle(
            color: AppColors.textMuted,
            fontSize: 10,
            height: 1.5,
          ),
        ),
      ],
    );
  }

  int _countSeverity(String severity) =>
      analysis.issues.where((issue) => issue.severity == severity).length;
}

class _DebtFinding extends StatelessWidget {
  final CodeAnalysisIssue issue;

  const _DebtFinding({required this.issue});

  @override
  Widget build(BuildContext context) {
    final color = switch (issue.severity) {
      'critical' => AppColors.danger,
      'warning' => AppColors.warning,
      _ => AppColors.info,
    };

    return _DebtPanel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Expanded(
                child: Text(
                  issue.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                issue.severity,
                style: TextStyle(
                  color: color,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 5),
          Text(
            '${issue.filePath}:${issue.lineNumber}',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
          const SizedBox(height: 7),
          Text(
            issue.description,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 8),
          Text(
            'Recommended improvement: ${_recommendation(issue.title)}',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 10,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  String _recommendation(String title) {
    if (title == 'TODO comment' || title == 'FIXME comment') {
      return 'resolve the note or create a tracked task with an owner.';
    }
    if (title == 'Possible hardcoded secret') {
      return 'verify the value, remove it from source, rotate it if genuine, and use secure secret storage.';
    }
    if (title == 'Large source file') {
      return 'consider separating cohesive responsibilities into focused modules.';
    }
    if (title == 'High control-flow density') {
      return 'review complex functions and split decision-heavy logic where it improves clarity.';
    }
    if (title == 'Empty or comment-only source file') {
      return 'add the intended implementation or remove the unused file.';
    }
    return 'review the affected source and make a targeted maintainability improvement.';
  }
}

class _DebtPanel extends StatelessWidget {
  final Widget child;

  const _DebtPanel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}
