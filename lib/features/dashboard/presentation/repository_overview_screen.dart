import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/github_service.dart';
import '../../../core/services/architecture_analysis_service.dart';
import '../../../core/services/repository_api_service.dart';
import '../../../core/services/technology_detetction_service.dart';
import '../../../core/services/code_analysis_service.dart';
import '../../../core/services/ai_repository_context.dart';

import '../../dashboard/presentation/repository_structure_tab.dart';
import '../../dashboard/presentation/code_health_analysis_section.dart';
import '../../dashboard/presentation/technical_debt_analysis_section.dart';
import '../../dashboard/presentation/architecture_analysis_section.dart';
import '../../dashboard/presentation/readme_generator_section.dart';
import '../../dashboard/presentation/ai_repository_insights_section.dart';
import '../../dashboard/presentation/documentation_screen.dart';

enum _AnalysisSaveState { saving, saved, failed }

class RepositoryOverviewScreen extends StatefulWidget {
  final String repositoryUrl;
  final GitHubRepositoryData? repositoryData;

  const RepositoryOverviewScreen({
    super.key,
    required this.repositoryUrl,
    this.repositoryData,
  });

  @override
  State<RepositoryOverviewScreen> createState() =>
      _RepositoryOverviewScreenState();
}

class _RepositoryOverviewScreenState extends State<RepositoryOverviewScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  final GitHubService _githubService = GitHubService();
  final RepositoryApiService _repositoryApiService = RepositoryApiService();

  late Future<GitHubRepositoryData> _repositoryFuture;
  _AnalysisSaveState _analysisSaveState = _AnalysisSaveState.saving;
  String? _analysisSaveMessage;
  RepositoryAnalysisRecord? _savedAnalysis;

  @override
  void initState() {
    super.initState();

    _tabController = TabController(length: 3, vsync: this);

    _repositoryFuture = widget.repositoryData == null
        ? _githubService.fetchRepository(widget.repositoryUrl)
        : Future.value(widget.repositoryData);
    _saveAnalysisAfterLoad(_repositoryFuture);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _githubService.dispose();
    _repositoryApiService.dispose();
    super.dispose();
  }

  Future<void> _saveAnalysisAfterLoad(
    Future<GitHubRepositoryData> repositoryFuture,
  ) async {
    late final GitHubRepositoryData repository;
    try {
      repository = await repositoryFuture;
    } on Exception {
      return;
    }

    if (mounted) {
      setState(() {
        _analysisSaveMessage =
            'Running deterministic code, technology and architecture analysis...';
      });
      await Future<void>.delayed(Duration.zero);
    }
    final codeAnalysis = CodeAnalysisService().analyze(repository.sourceFiles);
    final technologies = TechnologyDetectionService().detect(
      repository.files,
      configurationFiles: repository.configurationFiles,
    );
    final languages = TechnologyDetectionService().languageDistribution(
      repository.files,
    );
    final issues = codeAnalysis.issues
        .map(
          (issue) => {
            'title': issue.title,
            'description': issue.description,
            'file_path': issue.filePath,
            'line_number': issue.lineNumber,
            'severity': issue.severity,
          },
        )
        .toList(growable: false);

    final payload = <String, dynamic>{
      'repository_url': repository.htmlUrl,
      'repository_name': repository.name,
      'repository_full_name': repository.fullName,
      'description': repository.description,
      'stars': repository.stars,
      'forks': repository.forks,
      'detected_technologies': technologies
          .map(
            (technology) => {
              'name': technology.name,
              'category': technology.category,
              'evidence': technology.evidence,
              'matched_files': technology.matchedFiles,
            },
          )
          .toList(growable: false),
      'language_distribution': languages
          .map(
            (language) => {
              'language': language.language,
              'file_count': language.fileCount,
              'percentage': language.percentage,
            },
          )
          .toList(growable: false),
      'code_health_score': codeAnalysis.codeHealthScore,
      'code_metrics': {
        'analyzed_files': codeAnalysis.analyzedFiles,
        'total_lines': codeAnalysis.totalLines,
        'code_lines': codeAnalysis.codeLines,
        'blank_lines': codeAnalysis.blankLines,
        'comment_lines': codeAnalysis.commentLines,
        'todo_count': codeAnalysis.todoCount,
        'fixme_count': codeAnalysis.fixmeCount,
        'large_files_count': codeAnalysis.largeFilesCount,
        'possible_secrets_count': codeAnalysis.possibleSecretsCount,
        'file_analyses': codeAnalysis.fileAnalyses
            .map(
              (file) => {
                'file_path': file.filePath,
                'total_lines': file.totalLines,
                'code_lines': file.codeLines,
                'blank_lines': file.blankLines,
                'comment_lines': file.commentLines,
                'complexity_indicators': file.complexityIndicators,
              },
            )
            .toList(growable: false),
      },
      'analysis_findings': issues,
      'technical_debt_findings': issues,
      'architecture_insights': ArchitectureAnalysisService()
          .analyze(repository)
          .map(
            (insight) => {
              'title': insight.title,
              'status': insight.status,
              'description': insight.description,
              'evidence': insight.evidence,
            },
          )
          .toList(growable: false),
      'ai_context': AiRepositoryContext.fromRepository(
        repository: repository,
        analysis: codeAnalysis,
      ),
    };

    if (mounted) {
      setState(() {
        _analysisSaveMessage =
            'Deterministic analysis complete; generating AI insights and saving history...';
      });
    }

    try {
      final saved = await _repositoryApiService.saveAnalysis(payload);
      if (!mounted) return;
      setState(() {
        _savedAnalysis = saved;
        _analysisSaveState = _AnalysisSaveState.saved;
        _analysisSaveMessage = saved.aiInsightsStatus == 'completed'
            ? 'Analysis and AI insights saved (ID ${saved.id}).'
            : 'Deterministic analysis saved (ID ${saved.id}); AI insights are unavailable.';
      });
    } on RepositoryApiException catch (error) {
      if (!mounted) return;
      setState(() {
        _savedAnalysis = null;
        _analysisSaveState = _AnalysisSaveState.failed;
        _analysisSaveMessage = 'Analysis could not be saved: ${error.message}';
      });
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _savedAnalysis = null;
        _analysisSaveState = _AnalysisSaveState.failed;
        _analysisSaveMessage = 'Analysis could not be saved: $error';
      });
    }
  }

  void _retryRepositoryLoad() {
    final repositoryFuture = _githubService.fetchRepository(
      widget.repositoryUrl,
    );
    setState(() {
      _repositoryFuture = repositoryFuture;
      _analysisSaveState = _AnalysisSaveState.saving;
      _analysisSaveMessage = null;
      _savedAnalysis = null;
    });
    _saveAnalysisAfterLoad(repositoryFuture);
  }

  Widget _buildRepositoryError(String message) {
    return Center(
      child: Padding(
        padding: const EdgeInsets.all(24),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Icon(
              Icons.cloud_off_rounded,
              color: AppColors.danger,
              size: 48,
            ),
            const SizedBox(height: 16),
            const Text(
              'Repository Loading Failed',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 18,
                fontWeight: FontWeight.bold,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              message,
              textAlign: TextAlign.center,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 20),
            ElevatedButton.icon(
              onPressed: () {
                _retryRepositoryLoad();
              },
              icon: const Icon(Icons.refresh),
              label: const Text('Try Again'),
            ),
          ],
        ),
      ),
    );
  }

  void _copyRepositoryUrl() {
    Clipboard.setData(ClipboardData(text: widget.repositoryUrl));

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        content: Text('Repository URL copied'),
        behavior: SnackBarBehavior.floating,
      ),
    );
  }

  void _showMetricDetails(String title, String description) {
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        return Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 32),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 12),
              Text(
                description,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 14,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 20),
              const Text(
                'Repository metrics are fetched directly from GitHub.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 11),
              ),
            ],
          ),
        );
      },
    );
  }

  Widget _buildResponsivePage(Widget child) {
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 1100),
        child: SizedBox(width: double.infinity, child: child),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Repository Overview'),
        actions: [
          IconButton(
            onPressed: _copyRepositoryUrl,
            tooltip: 'Copy repository URL',
            icon: const Icon(Icons.copy_rounded),
          ),
          const SizedBox(width: 8),
        ],
        bottom: TabBar(
          controller: _tabController,
          indicatorColor: AppColors.primaryLight,
          indicatorWeight: 3,
          labelColor: AppColors.primaryLight,
          unselectedLabelColor: AppColors.textMuted,
          tabs: const [
            Tab(
              icon: Icon(Icons.dashboard_outlined, size: 18),
              text: 'Overview',
            ),
            Tab(
              icon: Icon(Icons.folder_open_outlined, size: 18),
              text: 'Files',
            ),
            Tab(
              icon: Icon(Icons.auto_awesome_outlined, size: 18),
              text: 'Insights',
            ),
          ],
        ),
      ),
      body: SafeArea(
        child: FutureBuilder<GitHubRepositoryData>(
          future: _repositoryFuture,
          builder: (context, snapshot) {
            if (snapshot.connectionState == ConnectionState.waiting) {
              return const Center(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    CircularProgressIndicator(color: AppColors.primaryLight),
                    SizedBox(height: 16),
                    Text(
                      'Fetching repository from GitHub...',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              );
            }

            if (snapshot.hasError) {
              return _buildRepositoryError(snapshot.error.toString());
            }

            final data = snapshot.data;

            if (data == null) {
              return _buildRepositoryError('No repository data was returned.');
            }

            // REAL CODE ANALYSIS
            // Uses source code fetched from GitHub.
            final codeAnalysis = CodeAnalysisService().analyze(
              data.sourceFiles,
            );

            return Column(
              children: [
                _buildAnalysisSaveStatus(),
                Expanded(
                  child: TabBarView(
                    controller: _tabController,
                    children: [
                      _buildResponsivePage(
                        _buildOverviewTab(data, codeAnalysis),
                      ),
                      _buildResponsivePage(
                        RepositoryStructureTab(
                          repositoryName: data.fullName,
                          files: data.files,
                          treeTruncated: data.treeTruncated,
                        ),
                      ),
                      _buildResponsivePage(
                        _InsightsTab(
                          data: data,
                          analysis: codeAnalysis,
                          analysisRecord: _savedAnalysis,
                          isSaving: _analysisSaveState == _AnalysisSaveState.saving,
                          saveError: _analysisSaveState == _AnalysisSaveState.failed
                              ? _analysisSaveMessage
                              : null,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Widget _buildAnalysisSaveStatus() {
    final message =
        _analysisSaveMessage ??
        (_analysisSaveState == _AnalysisSaveState.saving
            ? 'Saving analysis to backend...'
            : null);
    if (message == null) return const SizedBox.shrink();

    final isSaved = _analysisSaveState == _AnalysisSaveState.saved;
    final color = isSaved ? AppColors.success : AppColors.warning;
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
      color: color.withValues(alpha: 0.12),
      child: Row(
        children: [
          Icon(
            isSaved
                ? Icons.check_circle_outline_rounded
                : Icons.info_outline_rounded,
            color: color,
            size: 18,
          ),
          const SizedBox(width: 9),
          Expanded(
            child: Text(message, style: TextStyle(color: color, fontSize: 12)),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // OVERVIEW TAB
  // --------------------------------------------------

  Widget _buildOverviewTab(
    GitHubRepositoryData data,
    CodeAnalysisResult codeAnalysis,
  ) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        _buildRepositoryHeader(data),

        const SizedBox(height: 16),

        _buildDocumentationButton(data, codeAnalysis),

        const SizedBox(height: 24),

        _sectionHeading('Repository Metrics', 'Tap a metric to learn more'),

        const SizedBox(height: 12),

        LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 700;

            return GridView.count(
              crossAxisCount: isDesktop ? 4 : 2,
              shrinkWrap: true,
              physics: const NeverScrollableScrollPhysics(),
              crossAxisSpacing: 12,
              mainAxisSpacing: 12,
              childAspectRatio: isDesktop ? 2.0 : 1.65,
              children: [
                _MetricCard(
                  icon: Icons.star_outline_rounded,
                  label: 'Stars',
                  value: data.stars.toString(),
                  color: const Color(0xFFFBBF24),
                  onTap: () => _showMetricDetails(
                    'Stars',
                    'Stars represent how many GitHub users '
                        'have shown interest in this repository.',
                  ),
                ),
                _MetricCard(
                  icon: Icons.call_split_rounded,
                  label: 'Forks',
                  value: data.forks.toString(),
                  color: AppColors.cyan,
                  onTap: () => _showMetricDetails(
                    'Forks',
                    'Forks are copies of a repository that users '
                        'can independently modify.',
                  ),
                ),
                _MetricCard(
                  icon: Icons.visibility_outlined,
                  label: 'Watchers',
                  value: data.watchers.toString(),
                  color: AppColors.primaryLight,
                  onTap: () => _showMetricDetails(
                    'Watchers',
                    'Watchers receive notifications about activity '
                        'in a GitHub repository.',
                  ),
                ),
                _MetricCard(
                  icon: Icons.insert_drive_file_outlined,
                  label: 'Files',
                  value: data.files
                      .where((file) => !file.isFolder)
                      .length
                      .toString(),
                  color: AppColors.success,
                  onTap: () {
                    _tabController.animateTo(1);
                  },
                ),
              ],
            );
          },
        ),

        const SizedBox(height: 26),

        _sectionHeading(
          'Technology Stack',
          'Automatically detected from repository files',
        ),

        const SizedBox(height: 12),

        _buildTechnologyStack(data),

        const SizedBox(height: 26),

        _sectionHeading(
          'Language Distribution',
          'Share of recognized source files by extension',
        ),

        const SizedBox(height: 12),

        _buildLanguageDistribution(data.files),

        const SizedBox(height: 26),

        _sectionHeading('Code Health', 'Calculated from fetched source code'),

        const SizedBox(height: 12),

        _buildCodeHealth(codeAnalysis),

        const SizedBox(height: 18),

        _buildCodeMetrics(codeAnalysis),

        const SizedBox(height: 18),

        _buildCodeIssues(codeAnalysis),

        const SizedBox(height: 26),

        _sectionHeading('Analysis Coverage', 'Results from repository data'),

        const SizedBox(height: 12),

        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(
                    Icons.auto_awesome_rounded,
                    color: AppColors.primaryLight,
                    size: 20,
                  ),
                  const SizedBox(width: 9),
                  const Text(
                    'Fetched repository data',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              Text(
                'Analysis used ${data.files.where((file) => !file.isFolder).length} '
                'repository file entries, ${data.configurationFiles.length} '
                'configuration files and ${data.sourceFiles.length} fetched '
                'source files. Source analysis is bounded and may not cover '
                'the entire repository.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 13,
                  height: 1.7,
                ),
              ),
              const SizedBox(height: 12),
              TextButton.icon(
                onPressed: () => _tabController.animateTo(2),
                icon: const Icon(Icons.arrow_forward_rounded, size: 16),
                label: const Text('Explore repository analysis'),
              ),
            ],
          ),
        ),

        const SizedBox(height: 20),
      ],
    );
  }

  // --------------------------------------------------
  // TECHNOLOGY STACK
  // --------------------------------------------------

  Widget _buildTechnologyStack(GitHubRepositoryData data) {
    final technologies = TechnologyDetectionService().detect(
      data.files,
      configurationFiles: data.configurationFiles,
    );

    if (technologies.isEmpty) {
      return _Panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Text(
              'No recognizable technologies found',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
            const SizedBox(height: 7),
            const Text(
              'The repository file tree did not contain enough recognizable '
              'configuration or source files to identify its technology stack.',
              style: TextStyle(
                color: AppColors.textSecondary,
                fontSize: 11,
                height: 1.5,
              ),
            ),
            const SizedBox(height: 10),
            Text(
              'Default branch: ${data.defaultBranch}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
          ],
        ),
      );
    }

    final categories = <String, List<DetectedTechnology>>{};

    for (final technology in technologies) {
      categories.putIfAbsent(technology.category, () => []).add(technology);
    }

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome_rounded,
                color: AppColors.success,
                size: 17,
              ),
              const SizedBox(width: 8),
              Text(
                '${technologies.length} technologies detected',
                style: const TextStyle(
                  color: AppColors.success,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
          const SizedBox(height: 14),

          ...categories.entries.map((entry) {
            return Padding(
              padding: const EdgeInsets.only(bottom: 13),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    entry.key,
                    style: const TextStyle(
                      color: AppColors.textMuted,
                      fontSize: 10,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.5,
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: entry.value
                        .map((technology) => _TechChip(label: technology.name))
                        .toList(),
                  ),
                ],
              ),
            );
          }),

          const Divider(color: AppColors.border, height: 18),

          const Text(
            'Detection evidence',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),

          const SizedBox(height: 8),

          ...technologies.map(
            (technology) => Padding(
              padding: const EdgeInsets.only(bottom: 7),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.check_circle_outline_rounded,
                    color: AppColors.success,
                    size: 14,
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      '${technology.name}: ${technology.evidence}',
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 10,
                        height: 1.4,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),

          const SizedBox(height: 4),

          const Text(
            'Detected from repository paths and fetched configuration manifests.',
            style: TextStyle(
              color: AppColors.textMuted,
              fontSize: 10,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildLanguageDistribution(List<GitHubFileEntry> files) {
    final distribution = TechnologyDetectionService().languageDistribution(
      files,
    );

    if (distribution.isEmpty) {
      return const _Panel(
        child: Text(
          'No supported source files were found in the repository file tree.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 11),
        ),
      );
    }

    const colors = [
      AppColors.primaryLight,
      AppColors.cyan,
      AppColors.success,
      AppColors.warning,
      AppColors.info,
      AppColors.danger,
    ];

    return _Panel(
      child: Column(
        children: distribution.asMap().entries.map((entry) {
          final item = entry.value;
          final color = colors[entry.key % colors.length];

          return Padding(
            padding: const EdgeInsets.only(bottom: 13),
            child: Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: Text(
                        item.language,
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontSize: 11,
                        ),
                      ),
                    ),
                    Text(
                      '${item.percentage.toStringAsFixed(1)}% · ${item.fileCount} files',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 10,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 7),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: item.percentage / 100,
                    minHeight: 6,
                    backgroundColor: AppColors.border,
                    valueColor: AlwaysStoppedAnimation(color),
                  ),
                ),
              ],
            ),
          );
        }).toList(),
      ),
    );
  }

  // --------------------------------------------------
  // REPOSITORY HEADER
  // --------------------------------------------------

  Widget _buildRepositoryHeader(GitHubRepositoryData data) {
    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Container(
                height: 50,
                width: 50,
                decoration: BoxDecoration(
                  color: AppColors.primary.withValues(alpha: 0.14),
                  borderRadius: BorderRadius.circular(15),
                ),
                child: const Icon(
                  Icons.code_rounded,
                  color: AppColors.primaryLight,
                  size: 27,
                ),
              ),
              const SizedBox(width: 13),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      data.fullName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 5),
                    Text(
                      data.description.isEmpty
                          ? 'No repository description provided.'
                          : data.description,
                      maxLines: 2,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                      ),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _copyRepositoryUrl,
                icon: const Icon(
                  Icons.link_rounded,
                  color: AppColors.textSecondary,
                ),
                tooltip: 'Copy URL',
              ),
            ],
          ),

          const SizedBox(height: 16),

          Container(
            padding: const EdgeInsets.all(11),
            decoration: BoxDecoration(
              color: AppColors.surfaceInput,
              borderRadius: BorderRadius.circular(10),
              border: Border.all(color: AppColors.border),
            ),
            child: Row(
              children: [
                const Icon(
                  Icons.link_rounded,
                  color: AppColors.textMuted,
                  size: 16,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    widget.repositoryUrl,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              const Icon(
                Icons.check_circle_outline_rounded,
                color: AppColors.success,
                size: 15,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Live GitHub data · Branch: ${data.defaultBranch}'
                  '${data.treeTruncated ? ' · File tree is truncated by GitHub' : ''}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 10,
                  ),
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // DOCUMENTATION BUTTON
  // --------------------------------------------------

  Widget _buildDocumentationButton(
    GitHubRepositoryData repository,
    CodeAnalysisResult analysis,
  ) {
    final aiContext = AiRepositoryContext.fromRepository(
      repository: repository,
      analysis: analysis,
    );
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) => DocumentationScreen(
              repositoryName: repository.fullName,
              aiContext: aiContext,
            ),
          ),
        );
      },
      child: Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: AppColors.surface,
          borderRadius: BorderRadius.circular(14),
          border: Border.all(color: AppColors.border),
        ),
        child: Row(
          children: [
            Container(
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppColors.primary.withValues(alpha: 0.13),
                borderRadius: BorderRadius.circular(11),
              ),
              child: const Icon(
                Icons.menu_book_rounded,
                color: AppColors.primaryLight,
                size: 23,
              ),
            ),
            const SizedBox(width: 14),
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    'Repository Documentation',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 14,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  SizedBox(height: 5),
                  Text(
                    'Explore README, code documentation and architecture.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.arrow_forward_ios_rounded,
              color: AppColors.textMuted,
              size: 15,
            ),
          ],
        ),
      ),
    );
  }

  // --------------------------------------------------
  // REAL CODE HEALTH
  // --------------------------------------------------

  Widget _buildCodeHealth(CodeAnalysisResult analysis) {
    final score = analysis.codeHealthScore;

    final scoreColor = score == null
        ? AppColors.textMuted
        : score >= 80
        ? AppColors.success
        : score >= 60
        ? AppColors.warning
        : AppColors.danger;

    final description = !analysis.hasSourceFiles
        ? 'No source files were available for analysis.'
        : score! >= 80
        ? 'Good results in the analyzed source files.'
        : score >= 60
        ? 'Some areas need attention.'
        : 'Several potential quality concerns were detected.';

    return _Panel(
      child: Row(
        children: [
          SizedBox(
            height: 92,
            width: 92,
            child: Stack(
              fit: StackFit.expand,
              children: [
                CircularProgressIndicator(
                  value: score == null ? 0 : score / 100,
                  strokeWidth: 8,
                  strokeCap: StrokeCap.round,
                  backgroundColor: AppColors.border,
                  valueColor: AlwaysStoppedAnimation(scoreColor),
                ),
                Center(
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        score?.toString() ?? '--',
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 25,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        '/100',
                        style: TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),

          const SizedBox(width: 20),

          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  score == null
                      ? 'Analysis unavailable'
                      : score >= 80
                      ? 'Good code health'
                      : score >= 60
                      ? 'Needs improvement'
                      : 'Poor code health',
                  style: TextStyle(
                    color: scoreColor,
                    fontSize: 15,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  description,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.5,
                  ),
                ),
                const SizedBox(height: 7),
                Text(
                  '${analysis.analyzedFiles} source files analyzed',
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

  // --------------------------------------------------
  // REAL SOURCE CODE METRICS
  // --------------------------------------------------

  Widget _buildCodeMetrics(CodeAnalysisResult analysis) {
    Widget metric(String label, String value, IconData icon) {
      return Expanded(
        child: Container(
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: AppColors.surfaceInput,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Icon(icon, color: AppColors.primaryLight, size: 18),
              const SizedBox(height: 9),
              Text(
                value,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 4),
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                ),
              ),
            ],
          ),
        ),
      );
    }

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Source Code Metrics',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),

          const SizedBox(height: 14),

          Row(
            children: [
              metric(
                'Analyzed files',
                analysis.analyzedFiles.toString(),
                Icons.insert_drive_file_outlined,
              ),
              const SizedBox(width: 10),
              metric(
                'Total lines',
                analysis.totalLines.toString(),
                Icons.format_list_numbered,
              ),
            ],
          ),

          const SizedBox(height: 10),

          Row(
            children: [
              metric(
                'Code lines',
                analysis.codeLines.toString(),
                Icons.code_rounded,
              ),
              const SizedBox(width: 10),
              metric(
                'Blank lines',
                analysis.blankLines.toString(),
                Icons.space_bar_rounded,
              ),
            ],
          ),

          const SizedBox(height: 14),

          const Divider(color: AppColors.border),

          const SizedBox(height: 8),

          _metricText('Comment lines', analysis.commentLines),
          _metricText('TODO items', analysis.todoCount),
          _metricText('FIXME items', analysis.fixmeCount),
          _metricText('Large files', analysis.largeFileCount),
          _metricText('Possible secrets', analysis.possibleSecretCount),
        ],
      ),
    );
  }

  Widget _metricText(String label, int value) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 5),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            label,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
            ),
          ),
          Text(
            value.toString(),
            style: const TextStyle(
              color: AppColors.textPrimary,
              fontSize: 12,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // REAL CODE ISSUES
  // --------------------------------------------------

  Widget _buildCodeIssues(CodeAnalysisResult analysis) {
    if (!analysis.hasSourceFiles) {
      return const _Panel(
        child: Text(
          'No source code was fetched. Try another public repository.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
      );
    }

    if (analysis.issues.isEmpty) {
      return const _Panel(
        child: Row(
          children: [
            Icon(Icons.check_circle_outline, color: AppColors.success),
            SizedBox(width: 10),
            Expanded(
              child: Text(
                'No issues detected by the current analysis rules.',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ),
          ],
        ),
      );
    }

    return _Panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const Text(
            'Detected Code Issues',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),

          const SizedBox(height: 12),

          ...analysis.issues.take(10).map((issue) {
            final color = issue.severity == 'critical'
                ? AppColors.danger
                : issue.severity == 'warning'
                ? AppColors.warning
                : AppColors.cyan;

            return Padding(
              padding: const EdgeInsets.only(bottom: 13),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(Icons.error_outline_rounded, color: color, size: 18),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          issue.type.replaceAll('_', ' ').toUpperCase(),
                          style: TextStyle(
                            color: color,
                            fontSize: 10,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          issue.message,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                            fontSize: 11,
                            height: 1.5,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${issue.filePath} : line ${issue.lineNumber}',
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
          }),

          if (analysis.issues.length > 10)
            Text(
              'Showing 10 of ${analysis.issues.length} detected issues.',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
        ],
      ),
    );
  }

  // --------------------------------------------------
  // SECTION HEADING
  // --------------------------------------------------

  Widget _sectionHeading(String title, String subtitle) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 16,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          subtitle,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
        ),
      ],
    );
  }
}

// --------------------------------------------------
// AI INSIGHTS TAB
// --------------------------------------------------

class _InsightsTab extends StatelessWidget {
  final GitHubRepositoryData data;
  final CodeAnalysisResult analysis;
  final RepositoryAnalysisRecord? analysisRecord;
  final bool isSaving;
  final String? saveError;

  const _InsightsTab({
    required this.data,
    required this.analysis,
    required this.analysisRecord,
    required this.isSaving,
    required this.saveError,
  });

  @override
  Widget build(BuildContext context) {
    final aiContext = AiRepositoryContext.fromRepository(
      repository: data,
      analysis: analysis,
    );
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Repository Analysis',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Findings are derived from available repository files and configuration.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 20),

        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.10),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(
              color: AppColors.primary.withValues(alpha: 0.25),
            ),
          ),
          child: Row(
            children: [
              Icon(
                Icons.auto_awesome_rounded,
                color: AppColors.primaryLight,
                size: 24,
              ),
              SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Analysis coverage',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      '${data.sourceFiles.length} source files fetched from '
                      '${data.fullName}. Results are heuristic and may not '
                      'represent files that were not downloaded.',
                      style: TextStyle(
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

        CodeHealthAnalysisSection(analysis: analysis),
        TechnicalDebtAnalysisSection(analysis: analysis),
        ArchitectureAnalysisSection(repository: data),
        AiRepositoryInsightsSection(
          contextData: aiContext,
          analysisId: analysisRecord?.id,
          initialAIInsights: analysisRecord?.aiInsights,
          initialAIStatus: analysisRecord?.aiInsightsStatus ??
              (isSaving ? 'pending' : 'unavailable'),
          initialAIError: analysisRecord?.aiInsightsError ?? saveError,
        ),

        const SizedBox(height: 28),

        ReadmeGeneratorSection(contextData: aiContext),
      ],
    );
  }
}

// --------------------------------------------------
// REUSABLE UI COMPONENTS
// --------------------------------------------------

class _MetricCard extends StatelessWidget {
  final IconData icon;
  final String label;
  final String value;
  final Color color;
  final VoidCallback onTap;

  const _MetricCard({
    required this.icon,
    required this.label,
    required this.value,
    required this.color,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(15),
      child: InkWell(
        borderRadius: BorderRadius.circular(15),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(13),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(icon, color: color, size: 20),
              const SizedBox(height: 9),
              Text(
                value,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 20,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 3),
              Text(
                label,
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _TechChip extends StatelessWidget {
  final String label;

  const _TechChip({required this.label});

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.25)),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: AppColors.primaryLight,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    );
  }
}

class _Panel extends StatelessWidget {
  final Widget child;

  const _Panel({required this.child});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}
