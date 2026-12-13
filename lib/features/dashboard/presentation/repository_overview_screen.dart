import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/github_service.dart';
import '../../../core/services/technology_detetction_service.dart';
import '../../../core/services/code_analysis_service.dart';

import '../../dashboard/presentation/repository_structure_tab.dart';
import '../../dashboard/presentation/code_health_analysis_section.dart';
import '../../dashboard/presentation/technical_debt_analysis_section.dart';
import '../../dashboard/presentation/architecture_analysis_section.dart';
import '../../dashboard/presentation/ai_repository_insights_section.dart';
import '../../dashboard/presentation/readme_generator_section.dart';
import '../../dashboard/presentation/documentation_screen.dart';

class RepositoryOverviewScreen extends StatefulWidget {
  final String repositoryUrl;

  const RepositoryOverviewScreen({super.key, required this.repositoryUrl});

  @override
  State<RepositoryOverviewScreen> createState() =>
      _RepositoryOverviewScreenState();
}

class _RepositoryOverviewScreenState extends State<RepositoryOverviewScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;

  final GitHubService _githubService = GitHubService();

  late Future<GitHubRepositoryData> _repositoryFuture;

  String get repositoryName {
    final uri = Uri.tryParse(widget.repositoryUrl);
    final segments = uri?.pathSegments ?? [];

    if (segments.length >= 2) {
      return '${segments[0]}/${segments[1]}';
    }

    return 'GitHub Repository';
  }

  @override
  void initState() {
    super.initState();

    _tabController = TabController(length: 3, vsync: this);

    _repositoryFuture = _githubService.fetchRepository(widget.repositoryUrl);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _githubService.dispose();
    super.dispose();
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
                setState(() {
                  _repositoryFuture = _githubService.fetchRepository(
                    widget.repositoryUrl,
                  );
                });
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

            return TabBarView(
              controller: _tabController,
              children: [
                _buildResponsivePage(_buildOverviewTab(data, codeAnalysis)),
                _buildResponsivePage(
                  RepositoryStructureTab(
                    repositoryName: data.fullName,
                    files: data.files,
                    treeTruncated: data.treeTruncated,
                  ),
                ),
                _buildResponsivePage(const _InsightsTab()),
              ],
            );
          },
        ),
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

        _buildDocumentationButton(),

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

        _sectionHeading('Code Health', 'Calculated from fetched source code'),

        const SizedBox(height: 12),

        _buildCodeHealth(codeAnalysis),

        const SizedBox(height: 18),

        _buildCodeMetrics(codeAnalysis),

        const SizedBox(height: 18),

        _buildCodeIssues(codeAnalysis),

        const SizedBox(height: 26),

        _sectionHeading('Repository Activity', 'Sample distribution'),

        const SizedBox(height: 12),

        _buildActivity(),

        const SizedBox(height: 26),

        _sectionHeading('Repository Summary', 'Prototype insight'),

        const SizedBox(height: 12),

        _Panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Row(
                children: [
                  Icon(
                    Icons.auto_awesome_rounded,
                    color: AppColors.primaryLight,
                    size: 20,
                  ),
                  SizedBox(width: 9),
                  Text(
                    'AI Overview',
                    style: TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              const Text(
                'This section will provide a clear explanation '
                'of the repository purpose, architecture, '
                'technologies and important implementation details.',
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
                label: const Text('Explore AI Insights'),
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
            'Detected from file names and extensions. '
            'Dependency-level verification will be added when '
            'repository file contents are inspected.',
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
                  color: AppColors.primary.withOpacity(0.14),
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

  Widget _buildDocumentationButton() {
    return InkWell(
      borderRadius: BorderRadius.circular(14),
      onTap: () {
        Navigator.push(
          context,
          MaterialPageRoute(
            builder: (context) =>
                DocumentationScreen(repositoryName: repositoryName),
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
                color: AppColors.primary.withOpacity(0.13),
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
                          '${issue.filePath}'
                          '${issue.lineNumber != null ? ' : line ${issue.lineNumber}' : ''}',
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
  // REPOSITORY ACTIVITY
  // --------------------------------------------------

  Widget _buildActivity() {
    final activities = [
      ('Dart', 0.65, AppColors.primaryLight),
      ('Kotlin', 0.20, AppColors.cyan),
      ('Swift', 0.10, AppColors.success),
      ('Other', 0.05, AppColors.warning),
    ];

    return _Panel(
      child: Column(
        children: activities.map((item) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: Column(
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  children: [
                    Text(
                      item.$1,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 12,
                      ),
                    ),
                    Text(
                      '${(item.$2 * 100).round()}%',
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 8),
                ClipRRect(
                  borderRadius: BorderRadius.circular(20),
                  child: LinearProgressIndicator(
                    value: item.$2,
                    minHeight: 7,
                    backgroundColor: AppColors.border,
                    valueColor: AlwaysStoppedAnimation(item.$3),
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
  const _InsightsTab();

  static const List<_Insight> insights = [
    _Insight(
      title: 'Architecture Overview',
      subtitle: 'Understand how the project is organized',
      icon: Icons.account_tree_outlined,
      content:
          'This section will explain the repository architecture, '
          'major modules, component relationships and application flow.',
    ),
    _Insight(
      title: 'Technology Analysis',
      subtitle: 'Understand the technologies used',
      icon: Icons.memory_rounded,
      content:
          'RepoMind will identify programming languages, frameworks, '
          'libraries and dependencies from repository files.',
    ),
    _Insight(
      title: 'Code Quality',
      subtitle: 'Discover maintainability concerns',
      icon: Icons.health_and_safety_outlined,
      content:
          'This analysis will highlight potential code smells, '
          'complexity, duplication and maintainability concerns.',
    ),
    _Insight(
      title: 'Technical Debt',
      subtitle: 'Identify areas that need improvement',
      icon: Icons.build_circle_outlined,
      content:
          'This section will explain possible technical debt, '
          'outdated dependencies and areas that may require refactoring.',
    ),
    _Insight(
      title: 'Recommendations',
      subtitle: 'Explore suggested improvements',
      icon: Icons.lightbulb_outline_rounded,
      content:
          'RepoMind will provide actionable recommendations to improve '
          'the repository structure, code quality and documentation.',
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'AI Insights',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Explore different dimensions of repository intelligence.',
          style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 20),

        Container(
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.10),
            borderRadius: BorderRadius.circular(15),
            border: Border.all(color: AppColors.primary.withOpacity(0.25)),
          ),
          child: const Row(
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
                      'Intelligence Center',
                      style: TextStyle(
                        color: AppColors.textPrimary,
                        fontWeight: FontWeight.w700,
                        fontSize: 14,
                      ),
                    ),
                    SizedBox(height: 5),
                    Text(
                      'AI-powered insights will be available after '
                      'backend integration.',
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

        const CodeHealthAnalysisSection(),

        const SizedBox(height: 28),

        const Text(
          'Analysis Categories',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontWeight: FontWeight.w700,
            fontSize: 15,
          ),
        ),

        const SizedBox(height: 12),

        ...insights.map((insight) {
          return Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _InsightTile(insight: insight),
          );
        }),

        const TechnicalDebtAnalysisSection(),
        const ArchitectureAnalysisSection(),
        const AiRepositoryInsightsSection(),

        const SizedBox(height: 28),

        const ReadmeGeneratorSection(),
      ],
    );
  }
}

class _Insight {
  final String title;
  final String subtitle;
  final String content;
  final IconData icon;

  const _Insight({
    required this.title,
    required this.subtitle,
    required this.content,
    required this.icon,
  });
}

class _InsightTile extends StatelessWidget {
  final _Insight insight;

  const _InsightTile({required this.insight});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(15),
        border: Border.all(color: AppColors.border),
      ),
      child: ExpansionTile(
        tilePadding: const EdgeInsets.symmetric(horizontal: 15, vertical: 5),
        childrenPadding: const EdgeInsets.fromLTRB(15, 0, 15, 16),
        iconColor: AppColors.primaryLight,
        collapsedIconColor: AppColors.textMuted,
        leading: Container(
          height: 40,
          width: 40,
          decoration: BoxDecoration(
            color: AppColors.primary.withOpacity(0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(insight.icon, color: AppColors.primaryLight, size: 20),
        ),
        title: Text(
          insight.title,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w600,
          ),
        ),
        subtitle: Padding(
          padding: const EdgeInsets.only(top: 4),
          child: Text(
            insight.subtitle,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
        ),
        children: [
          Align(
            alignment: Alignment.centerLeft,
            child: Text(
              insight.content,
              style: const TextStyle(
                color: AppColors.textSecondary,
                fontSize: 12,
                height: 1.6,
              ),
            ),
          ),
          const SizedBox(height: 10),
          const Align(
            alignment: Alignment.centerLeft,
            child: Text(
              'Prototype content · AI analysis pending',
              style: TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
          ),
        ],
      ),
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
        color: AppColors.primary.withOpacity(0.10),
        borderRadius: BorderRadius.circular(20),
        border: Border.all(color: AppColors.primary.withOpacity(0.25)),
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
  final EdgeInsetsGeometry padding;

  const _Panel({required this.child, this.padding = const EdgeInsets.all(16)});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: padding,
      decoration: BoxDecoration(
        color: AppColors.surface,
        borderRadius: BorderRadius.circular(16),
        border: Border.all(color: AppColors.border),
      ),
      child: child,
    );
  }
}
