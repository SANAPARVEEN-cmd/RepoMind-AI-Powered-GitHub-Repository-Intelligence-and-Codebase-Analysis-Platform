import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/repository_api_service.dart';

class RepositoryHistoryScreen extends StatefulWidget {
  final int refreshToken;

  const RepositoryHistoryScreen({super.key, this.refreshToken = 0});

  @override
  State<RepositoryHistoryScreen> createState() =>
      _RepositoryHistoryScreenState();
}

class _RepositoryHistoryScreenState extends State<RepositoryHistoryScreen> {
  final RepositoryApiService _apiService = RepositoryApiService();
  final TextEditingController _searchController = TextEditingController();
  late Future<List<RepositoryAnalysisRecord>> _historyFuture;
  String _searchQuery = '';
  String _statusFilter = 'All';
  String _sortMode = 'Newest';

  @override
  void initState() {
    super.initState();
    _historyFuture = _apiService.getAnalyses();
  }

  @override
  void didUpdateWidget(covariant RepositoryHistoryScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.refreshToken != widget.refreshToken) _reload();
  }

  @override
  void dispose() {
    _searchController.dispose();
    _apiService.dispose();
    super.dispose();
  }

  void _reload() {
    setState(() {
      _historyFuture = _apiService.getAnalyses();
    });
  }

  Future<void> _deleteAnalysis(RepositoryAnalysisRecord analysis) async {
    final shouldDelete = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Delete analysis?'),
        content: Text(
          'Delete the saved analysis for ${analysis.repositoryFullName}?',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          TextButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    if (shouldDelete != true || !mounted) return;

    try {
      await _apiService.deleteAnalysis(analysis.id);
      if (!mounted) return;
      _reload();
      ScaffoldMessenger.of(context)
          .showSnackBar(const SnackBar(content: Text('Analysis deleted.')));
    } on RepositoryApiException catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete analysis: ${error.message}')),
      );
    } on Exception catch (error) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not delete analysis: $error')),
      );
    }
  }

  List<RepositoryAnalysisRecord> _filterAndSort(
    List<RepositoryAnalysisRecord> records,
  ) {
    final query = _searchQuery.toLowerCase();
    final filtered = records.where((record) {
      final fullName = record.repositoryFullName.toLowerCase();
      final owner = fullName.contains('/') ? fullName.split('/').first : '';
      final matchesSearch =
          query.isEmpty || fullName.contains(query) || owner.contains(query);
      final status = record.aiInsightsStatus.toLowerCase();
      final matchesStatus =
          _statusFilter == 'All' ||
          (_statusFilter == 'Completed' && status == 'completed') ||
          (_statusFilter == 'Pending' && status == 'pending') ||
          (_statusFilter == 'Unavailable' && status == 'unavailable');
      return matchesSearch && matchesStatus;
    }).toList();

    filtered.sort((a, b) {
      if (_sortMode == 'Oldest') return a.createdAt.compareTo(b.createdAt);
      if (_sortMode == 'Health') {
        final av = a.codeHealthScore;
        final bv = b.codeHealthScore;
        if (av == null && bv == null) return b.createdAt.compareTo(a.createdAt);
        if (av == null) return 1;
        if (bv == null) return -1;
        return bv.compareTo(av);
      }
      return b.createdAt.compareTo(a.createdAt);
    });
    return filtered;
  }

  void _showDetails(int id) {
    final detailFuture = _apiService.getAnalysis(id);
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppColors.surface,
      builder: (context) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(20),
          child: FutureBuilder<RepositoryAnalysisRecord>(
            future: detailFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const SizedBox(
                  height: 180,
                  child: Center(child: CircularProgressIndicator()),
                );
              }
              if (snapshot.hasError) {
                return SizedBox(
                  height: 180,
                  child: Center(
                    child: Text('Could not load analysis: ${snapshot.error}'),
                  ),
                );
              }

              final analysis = snapshot.data;
              if (analysis == null) {
                return const SizedBox(
                  height: 180,
                  child: Center(child: Text('No analysis details returned.')),
                );
              }

              return SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      analysis.repositoryFullName,
                      style: const TextStyle(
                        color: AppColors.textPrimary,
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 8),
                    Text(
                      analysis.description.isEmpty
                          ? 'No description'
                          : analysis.description,
                      style: const TextStyle(color: AppColors.textSecondary),
                    ),
                    const SizedBox(height: 14),
                    Text(
                      'Code health: ${analysis.codeHealthScore?.toString() ?? 'Unavailable'}'
                      '${analysis.codeHealthScore == null ? '' : '/100'}',
                    ),
                    Text(
                      'Findings: ${analysis.analysisFindings.length} · '
                      'Technical debt: ${analysis.technicalDebtFindings.length}',
                    ),
                    Text(
                      'Architecture insights: ${analysis.architectureInsights.length}',
                    ),
                    const SizedBox(height: 12),
                    const Text(
                      'Detected technologies',
                      style: TextStyle(fontWeight: FontWeight.w700),
                    ),
                    Text(
                      analysis.detectedTechnologies
                          .map((item) => item['name'])
                          .whereType<String>()
                          .join(', ')
                          .ifEmpty('None detected'),
                    ),
                    const SizedBox(height: 12),
                    ...analysis.analysisFindings.map(
                      (finding) => ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(finding['title'] as String? ?? 'Finding'),
                        subtitle: Text(finding['description'] as String? ?? ''),
                        trailing: Text(finding['severity'] as String? ?? ''),
                      ),
                    ),
                  ],
                ),
              );
            },
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(20, 12, 12, 8),
          child: Row(
            children: [
              const Expanded(
                child: Text(
                  'Analysis History',
                  style: TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 21,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              IconButton(
                onPressed: _reload,
                tooltip: 'Refresh history',
                icon: const Icon(Icons.refresh_rounded),
              ),
            ],
          ),
        ),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 4, 16, 8),
          child: Column(
            children: [
              TextField(
                controller: _searchController,
                onChanged: (value) =>
                    setState(() => _searchQuery = value.trim()),
                decoration: const InputDecoration(
                  hintText: 'Search repository or owner...',
                  prefixIcon: Icon(Icons.search_rounded),
                ),
              ),
              const SizedBox(height: 8),
              Row(
                children: [
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _statusFilter,
                      items: const ['All', 'Completed', 'Pending', 'Unavailable']
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _statusFilter = value ?? 'All'),
                      decoration: const InputDecoration(
                        labelText: 'AI status',
                        isDense: true,
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: DropdownButtonFormField<String>(
                      initialValue: _sortMode,
                      items: const ['Newest', 'Oldest', 'Health']
                          .map(
                            (value) => DropdownMenuItem(
                              value: value,
                              child: Text(value),
                            ),
                          )
                          .toList(),
                      onChanged: (value) =>
                          setState(() => _sortMode = value ?? 'Newest'),
                      decoration: const InputDecoration(
                        labelText: 'Sort',
                        isDense: true,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        Expanded(
          child: FutureBuilder<List<RepositoryAnalysisRecord>>(
            future: _historyFuture,
            builder: (context, snapshot) {
              if (snapshot.connectionState == ConnectionState.waiting) {
                return const Center(child: CircularProgressIndicator());
              }
              if (snapshot.hasError) {
                return Center(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          'Could not load history: ${snapshot.error}',
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            color: AppColors.textSecondary,
                          ),
                        ),
                        const SizedBox(height: 12),
                        TextButton.icon(
                          onPressed: _reload,
                          icon: const Icon(Icons.refresh_rounded),
                          label: const Text('Try again'),
                        ),
                      ],
                    ),
                  ),
                );
              }

              final history = _filterAndSort(
                snapshot.data ?? const <RepositoryAnalysisRecord>[],
              );
              if (history.isEmpty) {
                return Center(
                  child: Text(
                    snapshot.data?.isEmpty == true
                        ? 'No saved analyses yet. Analyze a GitHub repository to get started.'
                        : 'No analyses match the current search and filters.',
                    textAlign: TextAlign.center,
                    style: const TextStyle(color: AppColors.textSecondary),
                  ),
                );
              }

              return RefreshIndicator(
                onRefresh: () async => _reload(),
                child: ListView.builder(
                  physics: const AlwaysScrollableScrollPhysics(),
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  itemCount: history.length,
                  itemBuilder: (context, index) {
                    final analysis = history[index];
                    final technologies = analysis.detectedTechnologies
                        .map((item) => item['name'])
                        .whereType<String>()
                        .take(3)
                        .join(', ');
                    return Card(
                      color: AppColors.surface,
                      child: ListTile(
                        onTap: () => _showDetails(analysis.id),
                        title: Text(
                          analysis.repositoryFullName,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                        ),
                        subtitle: Text(
                          '${technologies.isEmpty ? 'No technologies detected' : technologies}\n'
                          'Code health: ${analysis.codeHealthScore?.toString() ?? 'Unavailable'}'
                          '${analysis.codeHealthScore == null ? '' : '/100'}',
                        ),
                        isThreeLine: true,
                        trailing: IconButton(
                          onPressed: () => _deleteAnalysis(analysis),
                          tooltip: 'Delete analysis',
                          icon: const Icon(
                            Icons.delete_outline_rounded,
                            color: AppColors.danger,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              );
            },
          ),
        ),
      ],
    );
  }
}

extension on String {
  String ifEmpty(String fallback) => isEmpty ? fallback : this;
}
