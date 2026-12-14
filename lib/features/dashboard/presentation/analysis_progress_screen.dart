import 'package:flutter/material.dart';

import '../../dashboard/presentation/repository_overview_screen.dart';
import '../../../core/constants/app_colors.dart';
import '../../../core/widgets/app_card.dart';
import '../../../core/services/github_service.dart';
import '../../../core/services/repository_api_service.dart';
import '../../../core/services/repository_analysis_workflow_service.dart';
import '../../../core/services/technology_detetction_service.dart';

class AnalysisProgressScreen extends StatefulWidget {
  final String repositoryUrl;

  const AnalysisProgressScreen({super.key, required this.repositoryUrl});

  @override
  State<AnalysisProgressScreen> createState() => _AnalysisProgressScreenState();
}

class _AnalysisProgressScreenState extends State<AnalysisProgressScreen> {
  final GitHubService _githubService = GitHubService();
  final RepositoryApiService _repositoryApiService = RepositoryApiService();

  final List<_StageStatus> _statuses = [
    _StageStatus.pending,
    _StageStatus.pending,
    _StageStatus.pending,
    _StageStatus.pending,
    _StageStatus.pending,
  ];

  final List<String> _subtitles = [
    'Waiting for validation',
    'Waiting for GitHub API',
    'Waiting for repository files',
    'Waiting for technology detection',
    'Waiting for deterministic analysis',
  ];

  GitHubRepositoryData? _repositoryData;

  List<DetectedTechnology> _technologies = [];
  RepositoryAnalysisRecord? _analysisRecord;
  String? _analysisSaveError;

  bool _isAnalyzing = true;
  String? _errorMessage;

  String get _repositoryName {
    final uri = Uri.tryParse(widget.repositoryUrl);

    if (uri != null && uri.pathSegments.length >= 2) {
      return '${uri.pathSegments[0]}/${uri.pathSegments[1]}';
    }

    return 'GitHub Repository';
  }

  @override
  void initState() {
    super.initState();
    _runAnalysis();
  }

  @override
  void dispose() {
    _githubService.dispose();
    _repositoryApiService.dispose();
    super.dispose();
  }

  Future<void> _runAnalysis() async {
    if (!mounted) return;

    setState(() {
      _isAnalyzing = true;
      _errorMessage = null;
      _repositoryData = null;
      _technologies = [];
      _analysisRecord = null;
      _analysisSaveError = null;

      for (var i = 0; i < _statuses.length; i++) {
        _statuses[i] = _StageStatus.pending;
      }

      _subtitles[0] = 'Validating repository URL';
      _subtitles[1] = 'Waiting for GitHub API';
      _subtitles[2] = 'Waiting for repository files';
      _subtitles[3] = 'Waiting for technology detection';
      _subtitles[4] = 'Waiting for deterministic analysis';
    });

    var currentStage = 0;

    try {
      // STAGE 1: Validate URL.
      final uri = Uri.tryParse(widget.repositoryUrl.trim());

      if (uri == null ||
          uri.scheme != 'https' ||
          (uri.host != 'github.com' && uri.host != 'www.github.com') ||
          uri.pathSegments.length != 2) {
        throw const GitHubApiException(
          'Please enter a valid GitHub repository URL.',
        );
      }

      if (mounted) {
        setState(() {
          _statuses[0] = _StageStatus.completed;
          _subtitles[0] = 'GitHub repository URL validated';
          _statuses[1] = _StageStatus.running;
          _subtitles[1] = 'Connecting to GitHub API...';
        });
      }

      // STAGE 2: Fetch repository metadata and file tree.
      currentStage = 1;

      final repository = await _githubService.fetchRepository(
        widget.repositoryUrl,
      );

      if (!mounted) return;

      setState(() {
        _repositoryData = repository;

        _statuses[1] = _StageStatus.completed;
        _subtitles[1] = 'Retrieved ${repository.fullName} successfully';

        // The GitHub service fetches metadata and the file tree
        // together, so this stage completes after that operation.
        _statuses[2] = _StageStatus.completed;
        _subtitles[2] =
            '${repository.files.length} repository entries retrieved';
      });

      // STAGE 3: Run deterministic analysis and prepare the AI context.
      currentStage = 3;

      setState(() {
        _statuses[3] = _StageStatus.running;
        _subtitles[3] = 'Analyzing source files and dependencies...';
      });

      final result =
          await RepositoryAnalysisWorkflowService(_repositoryApiService)
              .analyzeAndSave(
                repository,
                onDeterministicAnalysisComplete: (technologyCount) {
                  if (!mounted) return;
                  currentStage = 4;
                  setState(() {
                    _statuses[3] = _StageStatus.completed;
                    _subtitles[3] =
                        'Deterministic analysis complete; $technologyCount technologies detected';
                    _statuses[4] = _StageStatus.running;
                    _subtitles[4] = 'Sending selected source excerpts to Gemini...';
                  });
                },
              );

      if (!mounted) return;

      setState(() {
        _technologies = result.technologies;
        _analysisRecord = result.analysisRecord;
        _analysisSaveError = result.saveError;

        final aiCompleted =
            result.analysisRecord?.aiInsightsStatus == 'completed';
        _statuses[4] = aiCompleted
            ? _StageStatus.completed
            : _StageStatus.unavailable;
        _subtitles[4] = aiCompleted
            ? 'AI insights generated and saved to analysis history'
            : result.analysisRecord != null
            ? result.analysisRecord!.aiInsightsError.isNotEmpty
                  ? result.analysisRecord!.aiInsightsError
                  : 'AI insights are unavailable; deterministic results were saved'
            : 'AI insights could not be saved: ${result.saveError ?? 'Backend unavailable'}';
        _isAnalyzing = false;
      });
    } catch (error) {
      if (!mounted) return;

      setState(() {
        _statuses[currentStage] = _StageStatus.failed;
        _subtitles[currentStage] = 'Analysis failed';

        _errorMessage = error is GitHubApiException
            ? error.message
            : 'Something went wrong. Please try again.';

        _isAnalyzing = false;
      });
    }
  }

  void _openOverview() {
    if (_repositoryData == null) return;

    Navigator.pushReplacement(
      context,
      MaterialPageRoute(
        builder: (context) => RepositoryOverviewScreen(
          repositoryUrl: widget.repositoryUrl,
          repositoryData: _repositoryData,
          analysisRecord: _analysisRecord,
          initialSaveError: _analysisSaveError,
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Repository Analysis')),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(20),
          children: [
            const SizedBox(height: 12),

            // Header
            Center(
              child: Container(
                height: 72,
                width: 72,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.12),
                  borderRadius: BorderRadius.circular(22),
                  border: Border.all(
                    color: AppColors.primary.withValues(alpha: 0.25),
                  ),
                ),
                child: const Icon(
                  Icons.auto_awesome_rounded,
                  size: 34,
                  color: AppColors.primaryLight,
                ),
              ),
            ),

            const SizedBox(height: 22),

            Text(
              _isAnalyzing
                  ? 'Analyzing your repository'
                  : _errorMessage != null
                  ? 'Repository analysis failed'
                  : 'Repository analysis completed',
              textAlign: TextAlign.center,
              style: const TextStyle(
                fontSize: 23,
                fontWeight: FontWeight.w800,
                color: AppColors.textPrimary,
              ),
            ),

            const SizedBox(height: 10),

            Text(
              _repositoryName,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 14,
              ),
            ),

            const SizedBox(height: 24),

            // Dynamic status banner
            _buildStatusBanner(),

            const SizedBox(height: 24),

            // Analysis pipeline
            AppCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      const Expanded(
                        child: Text(
                          'Analysis Pipeline',
                          style: TextStyle(
                            fontSize: 17,
                            fontWeight: FontWeight.w700,
                            color: AppColors.textPrimary,
                          ),
                        ),
                      ),
                      if (_isAnalyzing)
                        const SizedBox(
                          height: 18,
                          width: 18,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: AppColors.primary,
                          ),
                        )
                      else
                        Text(
                          _errorMessage == null ? 'Finished' : 'Failed',
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                          ),
                        ),
                    ],
                  ),

                  const SizedBox(height: 24),

                  _buildStage(
                    index: 0,
                    icon: Icons.link_rounded,
                    title: 'Repository URL validated',
                    isLast: false,
                  ),

                  _buildStage(
                    index: 1,
                    icon: Icons.cloud_download_outlined,
                    title: 'Fetching repository metadata',
                    isLast: false,
                  ),

                  _buildStage(
                    index: 2,
                    icon: Icons.folder_open_outlined,
                    title: 'Exploring repository structure',
                    isLast: false,
                  ),

                  _buildStage(
                    index: 3,
                    icon: Icons.code_rounded,
                    title: 'Detecting technologies',
                    isLast: false,
                  ),

                  _buildStage(
                    index: 4,
                    icon: Icons.psychology_outlined,
                    title: 'Generating AI insights',
                    isLast: true,
                  ),
                ],
              ),
            ),

            // Actual repository summary
            if (_repositoryData != null) ...[
              const SizedBox(height: 20),
              _buildRepositorySummary(),
            ],

            // Error message
            if (_errorMessage != null) ...[
              const SizedBox(height: 20),
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(
                  color: AppColors.danger.withValues(alpha: 0.08),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: AppColors.danger.withValues(alpha: 0.3),
                  ),
                ),
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    const Icon(
                      Icons.error_outline_rounded,
                      color: AppColors.danger,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Text(
                        _errorMessage!,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 12,
                          height: 1.5,
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ],

            const SizedBox(height: 24),

            const Text(
              'Repository URL',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),

            const SizedBox(height: 8),

            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(
                color: AppColors.surfaceInput,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(color: AppColors.border),
              ),
              child: SelectableText(
                widget.repositoryUrl,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 12,
                ),
              ),
            ),

            const SizedBox(height: 28),

            // Retry button
            if (_errorMessage != null)
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isAnalyzing ? null : _runAnalysis,
                  icon: const Icon(Icons.refresh_rounded),
                  label: const Text('Retry Analysis'),
                ),
              ),

            // Overview button
            if (_repositoryData != null) ...[
              SizedBox(
                width: double.infinity,
                child: FilledButton.icon(
                  onPressed: _isAnalyzing ? null : _openOverview,
                  icon: const Icon(Icons.analytics_outlined),
                  label: const Text('Open Repository Overview'),
                ),
              ),
            ],

            const SizedBox(height: 12),

            SizedBox(
              width: double.infinity,
              child: OutlinedButton.icon(
                onPressed: _isAnalyzing ? null : () => Navigator.pop(context),
                icon: const Icon(Icons.arrow_back_rounded),
                label: const Text('Back to Dashboard'),
              ),
            ),

            const SizedBox(height: 20),
          ],
        ),
      ),
    );
  }

  Widget _buildStatusBanner() {
    final bool failed = _errorMessage != null;

    final Color color = failed
        ? AppColors.danger
        : _isAnalyzing
        ? AppColors.cyan
        : AppColors.success;

    final String message = failed
        ? 'Repository analysis encountered an error.'
        : _isAnalyzing
        ? 'Please wait while RepoMind analyzes your repository.'
        : 'Repository data and technology detection completed.';

    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      decoration: BoxDecoration(
        color: color.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(12),
        border: Border.all(color: color.withValues(alpha: 0.25)),
      ),
      child: Row(
        children: [
          Icon(
            failed
                ? Icons.error_outline_rounded
                : _isAnalyzing
                ? Icons.sync_rounded
                : Icons.check_circle_outline_rounded,
            color: color,
            size: 20,
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              message,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.5,
              ),
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildRepositorySummary() {
    final repository = _repositoryData!;

    return AppCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Repository Summary',
            style: TextStyle(
              fontSize: 16,
              fontWeight: FontWeight.w700,
              color: AppColors.textPrimary,
            ),
          ),
          const SizedBox(height: 16),

          _summaryRow(
            Icons.folder_outlined,
            'Repository files',
            '${repository.files.length}',
          ),

          _summaryRow(
            Icons.star_outline_rounded,
            'Stars',
            '${repository.stars}',
          ),

          _summaryRow(Icons.call_split_rounded, 'Forks', '${repository.forks}'),

          _summaryRow(
            Icons.code_rounded,
            'Detected technologies',
            '${_technologies.length}',
          ),

          const SizedBox(height: 12),

          if (_technologies.isNotEmpty) ...[
            const Text(
              'Detected Stack',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                fontWeight: FontWeight.w600,
              ),
            ),
            const SizedBox(height: 10),
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: _technologies.map((technology) {
                return Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 10,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(20),
                  ),
                  child: Text(
                    technology.name,
                    style: const TextStyle(
                      color: AppColors.primaryLight,
                      fontSize: 11,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                );
              }).toList(),
            ),
          ],
        ],
      ),
    );
  }

  Widget _summaryRow(IconData icon, String label, String value) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 13),
      child: Row(
        children: [
          Icon(icon, size: 18, color: AppColors.textMuted),
          const SizedBox(width: 10),
          Expanded(
            child: Text(
              label,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
              ),
            ),
          ),
          Text(
            value,
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontWeight: FontWeight.w700,
              fontSize: 12,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildStage({
    required int index,
    required IconData icon,
    required String title,
    required bool isLast,
  }) {
    final status = _statuses[index];

    final bool completed = status == _StageStatus.completed;
    final bool running = status == _StageStatus.running;
    final bool failed = status == _StageStatus.failed;
    final bool unavailable = status == _StageStatus.unavailable;

    final Color statusColor = completed
        ? AppColors.success
        : running
        ? AppColors.cyan
        : failed
        ? AppColors.danger
        : unavailable
        ? AppColors.textMuted
        : AppColors.textMuted;

    Widget leading;

    if (running) {
      leading = SizedBox(
        width: 22,
        height: 22,
        child: CircularProgressIndicator(strokeWidth: 2, color: statusColor),
      );
    } else {
      leading = Icon(
        completed
            ? Icons.check_circle_rounded
            : failed
            ? Icons.error_rounded
            : unavailable
            ? Icons.remove_circle_outline_rounded
            : icon,
        color: statusColor,
        size: 22,
      );
    }

    final String statusLabel = completed
        ? 'Completed'
        : running
        ? 'Running'
        : failed
        ? 'Failed'
        : unavailable
        ? 'Unavailable'
        : 'Waiting';

    return Padding(
      padding: EdgeInsets.only(bottom: isLast ? 0 : 22),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          leading,
          const SizedBox(width: 14),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w600,
                    color: completed || running
                        ? AppColors.textPrimary
                        : AppColors.textSecondary,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  _subtitles[index],
                  style: const TextStyle(
                    fontSize: 11,
                    color: AppColors.textMuted,
                    height: 1.4,
                  ),
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Text(
            statusLabel,
            style: TextStyle(
              color: statusColor,
              fontSize: 10,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

enum _StageStatus { pending, running, completed, failed, unavailable }
