import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/ai_repository_api_service.dart';
import '../../../core/services/repository_api_service.dart';

class AiRepositoryInsightsSection extends StatefulWidget {
  final Map<String, dynamic> contextData;
  final int? analysisId;
  final Map<String, dynamic>? initialAIInsights;
  final String initialAIStatus;
  final String? initialAIError;

  const AiRepositoryInsightsSection({
    super.key,
    required this.contextData,
    this.analysisId,
    this.initialAIInsights,
    this.initialAIStatus = 'pending',
    this.initialAIError,
  });

  @override
  State<AiRepositoryInsightsSection> createState() =>
      _AiRepositoryInsightsSectionState();
}

class _AiRepositoryInsightsSectionState
    extends State<AiRepositoryInsightsSection> {
  static const Map<String, String> _features = {
    'summary': 'AI Summary',
    'code_insights': 'Code Insights',
    'recommendations': 'Recommendations',
    'architecture': 'Architecture',
  };

  final AiRepositoryApiService _apiService = AiRepositoryApiService();
  final Map<String, Map<String, dynamic>> _results = {};
  String _selectedFeature = 'code_insights';
  String? _loadingFeature;
  String? _errorMessage;
  late String _aiInsightsStatus;

  @override
  void initState() {
    super.initState();
    _aiInsightsStatus = widget.initialAIStatus;
    _errorMessage = widget.initialAIError;
    _setInitialCodeInsights(widget.initialAIInsights);
  }

  @override
  void didUpdateWidget(covariant AiRepositoryInsightsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.initialAIInsights != widget.initialAIInsights ||
        oldWidget.initialAIStatus != widget.initialAIStatus ||
        oldWidget.initialAIError != widget.initialAIError) {
      _aiInsightsStatus = widget.initialAIStatus;
      _errorMessage = widget.initialAIError;
      _setInitialCodeInsights(widget.initialAIInsights);
    }
  }

  void _setInitialCodeInsights(Map<String, dynamic>? insights) {
    if (insights != null && insights.isNotEmpty) {
      _results['code_insights'] = insights;
    } else {
      _results.remove('code_insights');
    }
  }

  @override
  void dispose() {
    _apiService.dispose();
    super.dispose();
  }

  Future<void> _selectFeature(String feature) async {
    if (_loadingFeature != null) return;
    setState(() {
      _selectedFeature = feature;
      _errorMessage = null;
    });
    if (!_results.containsKey(feature) &&
        !(feature == 'code_insights' && _aiInsightsStatus == 'pending')) {
      await _generate(feature);
    }
  }

  Future<void> _generate(String feature) async {
    if (_loadingFeature != null) return;
    setState(() {
      _selectedFeature = feature;
      _loadingFeature = feature;
      _errorMessage = null;
    });
    try {
      final response = feature == 'code_insights' && widget.analysisId != null
          ? await _apiService.retryAnalysis(
              widget.analysisId!,
              widget.contextData,
            )
          : await _apiService.generate(feature, widget.contextData);
      if (!mounted) return;
      final result = feature == 'code_insights' && widget.analysisId != null
          ? Map<String, dynamic>.from(response['ai_insights'] as Map)
          : response;
      setState(() {
        _results[feature] = result;
        if (feature == 'code_insights') {
          _aiInsightsStatus =
              response['ai_insights_status']?.toString() ??
              (result['provider'] == 'Deterministic Analysis'
                  ? 'unavailable'
                  : 'completed');
          _errorMessage =
              response['ai_insights_error']?.toString() ??
              result['fallback_message']?.toString();
        }
      });
    } on RepositoryApiException catch (error) {
      if (mounted) {
        setState(() {
          _errorMessage = error.message;
          if (feature == 'code_insights') {
            _aiInsightsStatus = 'unavailable';
          }
        });
      }
    } finally {
      if (mounted) setState(() => _loadingFeature = null);
    }
  }

  @override
  Widget build(BuildContext context) {
    final result = _results[_selectedFeature];
    final isLoading =
        _loadingFeature == _selectedFeature ||
        (_selectedFeature == 'code_insights' &&
            _aiInsightsStatus == 'pending' &&
            result == null);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const SizedBox(height: 28),
        const Text(
          'AI Repository Insights',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 18,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        const Text(
          'Source-aware AI findings are saved with this analysis; other explanations remain on demand.',
          style: TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            height: 1.5,
          ),
        ),
        const SizedBox(height: 16),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: _features.entries
              .map((entry) {
                final selected = _selectedFeature == entry.key;
                return OutlinedButton(
                  onPressed: _loadingFeature == null
                      ? () => _selectFeature(entry.key)
                      : null,
                  style: OutlinedButton.styleFrom(
                    foregroundColor: selected
                        ? AppColors.primaryLight
                        : AppColors.textSecondary,
                    side: BorderSide(
                      color: selected ? AppColors.primary : AppColors.border,
                    ),
                    backgroundColor: selected
                        ? AppColors.primary.withValues(alpha: 0.12)
                        : AppColors.surface,
                  ),
                  child: Text(entry.value),
                );
              })
              .toList(growable: false),
        ),
        const SizedBox(height: 14),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                _features[_selectedFeature]!,
                style: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 10),
              if (isLoading)
                const LinearProgressIndicator(
                  color: AppColors.primaryLight,
                  backgroundColor: AppColors.surfaceInput,
                ),
              if (_errorMessage != null &&
                  result != null &&
                  result['provider'] != 'Deterministic Analysis')
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 12,
                      ),
                    ),
                    TextButton.icon(
                      onPressed: () => _generate(_selectedFeature),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                ),
              if (result == null && _errorMessage != null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _errorMessage!,
                      style: const TextStyle(
                        color: AppColors.danger,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => _generate(_selectedFeature),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry'),
                    ),
                  ],
                )
              else if (result == null &&
                  !isLoading &&
                  _selectedFeature == 'code_insights' &&
                  _aiInsightsStatus == 'unavailable' &&
                  _errorMessage == null)
                Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      _errorMessage ?? 'AI insights are unavailable. Deterministic analysis is still available.',
                      style: const TextStyle(
                        color: AppColors.warning,
                        fontSize: 12,
                      ),
                    ),
                    const SizedBox(height: 8),
                    TextButton.icon(
                      onPressed: () => _generate(_selectedFeature),
                      icon: const Icon(Icons.refresh, size: 16),
                      label: const Text('Retry AI analysis'),
                    ),
                  ],
                )
              else if (result == null && !isLoading && _errorMessage == null)
                const Text(
                  'Choose an insight above to request an AI explanation.',
                  style: TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                )
              else if (result != null && _selectedFeature == 'code_insights')
                _buildCodeInsights(result)
              else if (result != null)
                SelectableText(
                  _formatValue(result),
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                    height: 1.65,
                  ),
                ),
            ],
          ),
        ),
        const SizedBox(height: 10),
        const Text(
          'AI-generated observations cite selected source snippets. Potential issues may need developer verification; deterministic findings remain separate.',
          style: TextStyle(color: AppColors.textMuted, fontSize: 10),
        ),
      ],
    );
  }

  Widget _buildCodeInsights(Map<String, dynamic> result) {
    final findings = result['source_findings'] is List
        ? (result['source_findings'] as List)
        : const [];
    final deterministic = result['insights'] is List
        ? (result['insights'] as List)
        : const [];
    final recommendations = result['recommendations'] is List
        ? (result['recommendations'] as List)
        : const [];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Text(
          'AI repository explanation',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 5),
        Text(
          '${result['provider'] ?? 'Provider information unavailable'} · '
          '${result['provider'] == 'Deterministic Analysis' ? 'AI unavailable; deterministic fallback' : 'AI analysis complete'}',
          style: const TextStyle(
            color: AppColors.textMuted,
            fontSize: 11,
            fontWeight: FontWeight.w600,
          ),
        ),
        if (result['provider'] == 'Deterministic Analysis') ...[
          const SizedBox(height: 6),
          Text(
            result['fallback_message']?.toString() ?? 'AI providers are unavailable; deterministic findings are shown.',
            style: const TextStyle(
              color: AppColors.warning,
              fontSize: 11,
              height: 1.5,
            ),
          ),
          if (_errorMessage != null &&
              _errorMessage != result['fallback_message'])
            Text(
              _errorMessage!,
              style: const TextStyle(
                color: AppColors.danger,
                fontSize: 11,
                height: 1.5,
              ),
            ),
          TextButton.icon(
            onPressed: _loadingFeature == null
                ? () => _generate('code_insights')
                : null,
            icon: const Icon(Icons.refresh, size: 16),
            label: const Text('Retry AI analysis'),
          ),
        ],
        const SizedBox(height: 5),
        SelectableText(
          result['repository_explanation']?.toString() ??
              'No repository explanation was returned.',
          style: const TextStyle(
            color: AppColors.textSecondary,
            fontSize: 12,
            height: 1.6,
          ),
        ),
        const SizedBox(height: 14),
        const Text(
          'Source-code findings',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 13,
            fontWeight: FontWeight.w700,
          ),
        ),
        const SizedBox(height: 7),
        if (findings.isEmpty)
          const Text(
            'No additional source-code findings were supported by the selected snippets.',
            style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
          )
        else
          ...findings.whereType<Map>().map(_buildSourceFinding),
        if (deterministic.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'Deterministic findings explained by AI',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          ...deterministic.whereType<Map>().map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: SelectableText(
                '${item['title'] ?? 'Finding'} · ${item['file_path'] ?? ''}:'
                '${item['line_number'] ?? ''}\n'
                'Severity: ${item['severity'] ?? 'info'}\n'
                '${item['explanation'] ?? ''}\n'
                'Impact: ${item['why_it_matters'] ?? ''}\n'
                'Suggested fix: ${item['recommended_fix'] ?? ''}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
        if (recommendations.isNotEmpty) ...[
          const SizedBox(height: 14),
          const Text(
            'AI recommendations',
            style: TextStyle(
              color: AppColors.textPrimary,
              fontSize: 13,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 7),
          ...recommendations.whereType<Map>().map(
            (item) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: SelectableText(
                '${item['title'] ?? 'Recommendation'}\n'
                '${item['explanation'] ?? ''}\n'
                'Suggested action: ${item['suggested_action'] ?? ''}\n'
                'Evidence: ${(item['evidence'] as List? ?? const []).join('; ')}',
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  height: 1.5,
                ),
              ),
            ),
          ),
        ],
      ],
    );
  }

  Widget _buildSourceFinding(Map finding) {
    final severity = finding['severity']?.toString() ?? 'info';
    final color = severity == 'critical'
        ? AppColors.danger
        : severity == 'warning'
        ? AppColors.warning
        : AppColors.cyan;
    final status = finding['evidence_status'] == 'observation'
        ? 'Observed'
        : 'Potential · verify';

    return Container(
      width: double.infinity,
      margin: const EdgeInsets.only(bottom: 10),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.surfaceInput,
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  finding['title']?.toString() ?? 'Code finding',
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              Text(
                severity.toUpperCase(),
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
            '${finding['file_path'] ?? ''}:${finding['line_number'] ?? ''} · $status',
            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
          const SizedBox(height: 7),
          SelectableText(
            '${finding['description'] ?? ''}\n'
            'Why it matters: ${finding['why_it_matters'] ?? ''}\n'
            'Evidence: ${finding['evidence'] ?? ''}\n'
            'Suggested improvement: ${finding['recommended_improvement'] ?? ''}',
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 11,
              height: 1.5,
            ),
          ),
        ],
      ),
    );
  }

  String _formatValue(Object? value, [int depth = 0]) {
    final indentation = '  ' * depth;
    if (value is Map) {
      return value.entries
          .map(
            (entry) =>
                '$indentation${_label(entry.key.toString())}\n'
                '${_formatValue(entry.value, depth + 1)}',
          )
          .join('\n');
    }
    if (value is List) {
      if (value.isEmpty) return '${indentation}None reported.';
      return value
          .map((item) => '$indentation• ${_formatValue(item, depth + 1)}')
          .join('\n');
    }
    return '$indentation${value ?? ''}';
  }

  String _label(String value) => value
      .split('_')
      .map(
        (word) => word.isEmpty
            ? word
            : '${word[0].toUpperCase()}${word.substring(1)}',
      )
      .join(' ');
}
