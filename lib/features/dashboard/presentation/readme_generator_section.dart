import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/ai_repository_api_service.dart';
import '../../../core/services/repository_api_service.dart';

class ReadmeGeneratorSection extends StatefulWidget {
  final Map<String, dynamic> contextData;
  final ValueChanged<String>? onReadmeChanged;

  const ReadmeGeneratorSection({
    super.key,
    required this.contextData,
    this.onReadmeChanged,
  });

  @override
  State<ReadmeGeneratorSection> createState() => _ReadmeGeneratorSectionState();
}

class _ReadmeGeneratorSectionState extends State<ReadmeGeneratorSection> {
  final AiRepositoryApiService _apiService = AiRepositoryApiService();
  bool _isGenerating = false;
  String? _errorMessage;
  String _readmeContent = '';

  @override
  void dispose() {
    _apiService.dispose();
    super.dispose();
  }

  Future<void> _generateReadme() async {
    if (_isGenerating) return;
    setState(() {
      _isGenerating = true;
      _errorMessage = null;
    });

    try {
      final response = await _apiService.generate('readme', widget.contextData);
      final markdown = response['markdown'];
      if (markdown is! String || markdown.trim().isEmpty) {
        throw const RepositoryApiException(
          'The AI backend returned an empty README. Please retry.',
        );
      }
      if (!mounted) return;
      setState(() => _readmeContent = markdown);
      widget.onReadmeChanged?.call(markdown);
    } on RepositoryApiException catch (error) {
      if (mounted) setState(() => _errorMessage = error.message);
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  Future<void> _copyReadme() async {
    await Clipboard.setData(ClipboardData(text: _readmeContent));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('README copied to clipboard')));
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildHeader(),
        const SizedBox(height: 18),
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _sectionTitle('Repository-based generation'),
              const SizedBox(height: 8),
              const Text(
                'Uses detected technologies, file paths and bounded analysis context. Unsupported setup, usage, contribution and license details are marked for user input.',
                style: TextStyle(
                  color: AppColors.textSecondary,
                  fontSize: 12,
                  height: 1.6,
                ),
              ),
              const SizedBox(height: 16),
              SizedBox(
                width: double.infinity,
                child: ElevatedButton.icon(
                  onPressed: _isGenerating ? null : _generateReadme,
                  icon: _isGenerating
                      ? const SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: Colors.white,
                          ),
                        )
                      : const Icon(Icons.auto_awesome, size: 17),
                  label: Text(
                    _isGenerating ? 'Generating README...' : 'Generate README',
                  ),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppColors.primary,
                    foregroundColor: Colors.white,
                    padding: const EdgeInsets.symmetric(vertical: 15),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(10),
                    ),
                  ),
                ),
              ),
              if (_errorMessage != null) ...[
                const SizedBox(height: 12),
                Text(
                  _errorMessage!,
                  style: const TextStyle(color: AppColors.danger, fontSize: 12),
                ),
                TextButton.icon(
                  onPressed: _generateReadme,
                  icon: const Icon(Icons.refresh, size: 16),
                  label: const Text('Retry'),
                ),
              ],
            ],
          ),
        ),
        const SizedBox(height: 22),
        Row(
          children: [
            Expanded(child: _sectionTitle('Markdown Preview')),
            OutlinedButton.icon(
              onPressed: _readmeContent.isEmpty ? null : _copyReadme,
              icon: const Icon(Icons.copy, size: 15),
              label: const Text('Copy'),
              style: OutlinedButton.styleFrom(
                foregroundColor: AppColors.primaryLight,
                side: const BorderSide(color: AppColors.border),
                textStyle: const TextStyle(fontSize: 12),
              ),
            ),
          ],
        ),
        const SizedBox(height: 12),
        Container(
          width: double.infinity,
          padding: const EdgeInsets.all(16),
          decoration: BoxDecoration(
            color: AppColors.surfaceInput,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: AppColors.border),
          ),
          child: SelectableText(
            _readmeContent.isEmpty
                ? 'Your generated Markdown README will appear here.'
                : _readmeContent,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontSize: 12,
              height: 1.8,
              fontFamily: 'monospace',
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildHeader() {
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.all(10),
          decoration: BoxDecoration(
            color: AppColors.primary.withValues(alpha: 0.12),
            borderRadius: BorderRadius.circular(12),
          ),
          child: const Icon(
            Icons.description_outlined,
            color: AppColors.primaryLight,
            size: 22,
          ),
        ),
        const SizedBox(width: 12),
        const Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'README Generator',
                style: TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
              ),
              SizedBox(height: 4),
              Text(
                'Generate a repository-specific documentation draft',
                style: TextStyle(color: AppColors.textSecondary, fontSize: 12),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _panel({required Widget child}) => Container(
    width: double.infinity,
    padding: const EdgeInsets.all(18),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(14),
      border: Border.all(color: AppColors.border),
    ),
    child: child,
  );

  Widget _sectionTitle(String title) => Text(
    title,
    style: const TextStyle(
      color: AppColors.textPrimary,
      fontSize: 15,
      fontWeight: FontWeight.w700,
    ),
  );
}
