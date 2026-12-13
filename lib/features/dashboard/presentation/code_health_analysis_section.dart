import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/code_analysis_service.dart';

class CodeHealthAnalysisSection extends StatelessWidget {
  final CodeAnalysisResult analysis;

  const CodeHealthAnalysisSection({super.key, required this.analysis});

  @override
  Widget build(BuildContext context) {
    final score = analysis.codeHealthScore;
    final visibleIssues = analysis.issues.take(30).toList();
    final hiddenIssueCount = analysis.issues.length - visibleIssues.length;

    return Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Code Health Analysis',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 21,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          const Text(
            'Heuristic findings from source files fetched from this repository.',
            style: TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          _HealthPanel(
            child: Row(
              children: [
                SizedBox(
                  height: 88,
                  width: 88,
                  child: Stack(
                    fit: StackFit.expand,
                    children: [
                      CircularProgressIndicator(
                        value: score == null ? 0 : score / 100,
                        strokeWidth: 8,
                        strokeCap: StrokeCap.round,
                        backgroundColor: AppColors.border,
                        valueColor: AlwaysStoppedAnimation(_scoreColor(score)),
                      ),
                      Center(
                        child: Text(
                          score?.toString() ?? '--',
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontSize: 25,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 18),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        score == null ? 'Score unavailable' : 'Code health',
                        style: TextStyle(
                          color: _scoreColor(score),
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        score == null
                            ? 'No source files were available for analysis.'
                            : '${analysis.filesAnalyzed} files and '
                                  '${analysis.totalLines} lines analyzed.',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                          height: 1.5,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          const Text(
            'Score is a deterministic heuristic: large files −5, TODO −1, '
            'FIXME −3, possible secrets −15, high control-flow density −4 '
            'per file, and empty/comment-only files −3; clamped to 0–100. '
            'It is not a full static analysis.',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 10,
              height: 1.5,
            ),
          ),
          const SizedBox(height: 18),
          _HealthPanel(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Detected findings',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 13,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 12),
                if (!analysis.hasSourceFiles)
                  const Text(
                    'No source content was available. Findings and score are unavailable.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  )
                else if (analysis.issues.isEmpty)
                  const Text(
                    'No supported findings were detected in the fetched source files.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  )
                else
                  ...visibleIssues.map(
                    (issue) => Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: _IssueRow(issue: issue),
                    ),
                  ),
                if (hiddenIssueCount > 0)
                  Text(
                    '$hiddenIssueCount additional findings not shown.',
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10,
                    ),
                  ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Color _scoreColor(int? score) {
    if (score == null) return AppColors.textMuted;
    if (score >= 80) return AppColors.success;
    if (score >= 60) return AppColors.warning;
    return AppColors.danger;
  }
}

class _IssueRow extends StatelessWidget {
  final CodeAnalysisIssue issue;

  const _IssueRow({required this.issue});

  @override
  Widget build(BuildContext context) {
    final color = switch (issue.severity) {
      'critical' => AppColors.danger,
      'warning' => AppColors.warning,
      _ => AppColors.info,
    };

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(Icons.circle, size: 8, color: color),
        const SizedBox(width: 9),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                '${issue.title} · ${issue.severity}',
                style: TextStyle(
                  color: color,
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                '${issue.filePath}:${issue.lineNumber}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                issue.description,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _HealthPanel extends StatelessWidget {
  final Widget child;

  const _HealthPanel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}
