import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/architecture_analysis_service.dart';
import '../../../core/services/github_service.dart';

class ArchitectureAnalysisSection extends StatelessWidget {
  final GitHubRepositoryData repository;

  const ArchitectureAnalysisSection({super.key, required this.repository});

  @override
  Widget build(BuildContext context) {
    final insights = ArchitectureAnalysisService().analyze(repository);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 28),
        const Text(
          'Architecture Analysis',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Evidence-based framework, integration and folder-structure indicators.',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 14),
        _ArchitecturePanel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text(
                'Detected evidence',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              if (insights.isEmpty)
                const Text(
                  'No framework, integration, or common architecture-folder evidence was found in the repository data.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 11,
                    height: 1.5,
                  ),
                )
              else
                ...insights.map(
                  (insight) => Padding(
                    padding: const EdgeInsets.only(bottom: 14),
                    child: _ArchitectureFinding(insight: insight),
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        Text(
          'Inspected ${repository.files.where((file) => !file.isFolder).length} file paths, '
          '${repository.configurationFiles.length} configuration files and '
          '${repository.sourceFiles.length} fetched source files. '
          'This does not inspect the full dependency graph or all repository code.',
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 10,
            height: 1.5,
          ),
        ),
      ],
    );
  }
}

class _ArchitectureFinding extends StatelessWidget {
  final ArchitectureInsight insight;

  const _ArchitectureFinding({required this.insight});

  @override
  Widget build(BuildContext context) {
    final confirmed =
        insight.status == 'Confirmed' || insight.status == 'Observed';
    final color = confirmed ? AppColors.success : AppColors.warning;

    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(
          confirmed ? Icons.check_circle_outline : Icons.help_outline,
          color: color,
          size: 17,
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      insight.title,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                  Text(
                    insight.status,
                    style: TextStyle(
                      color: color,
                      fontSize: 9,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Text(
                insight.description,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 11,
                  height: 1.4,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                'Evidence: ${insight.evidence}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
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

class _ArchitecturePanel extends StatelessWidget {
  final Widget child;

  const _ArchitecturePanel({required this.child});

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
