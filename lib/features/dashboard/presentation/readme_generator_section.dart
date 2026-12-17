import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_markdown/flutter_markdown.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/ai_repository_api_service.dart';
import '../../../core/services/documentation_analysis_service.dart';
import '../../../core/services/repository_api_service.dart';
import '../../../core/services/readme_download_service.dart';

class ReadmeGeneratorSection extends StatefulWidget {
  final Map<String, dynamic> contextData;
  final ValueChanged<String>? onReadmeChanged;
  final ValueChanged<bool>? onFallbackChanged;
  final String initialContent;
  final bool initialFallback;
  final AiRepositoryApiService? apiService;
  final List<ApiEndpointDocumentation> apiEndpoints;

  const ReadmeGeneratorSection({
    super.key,
    required this.contextData,
    this.onReadmeChanged,
    this.onFallbackChanged,
    this.initialContent = '',
    this.initialFallback = false,
    this.apiService,
    this.apiEndpoints = const [],
  });

  @override
  State<ReadmeGeneratorSection> createState() => _ReadmeGeneratorSectionState();
}

class _ReadmeGeneratorSectionState extends State<ReadmeGeneratorSection> {
  late final AiRepositoryApiService _apiService;
  bool _isGenerating = false;
  String? _errorMessage;
  String _readmeContent = '';
  bool _isFallback = false;
  late final TextEditingController _editorController;
  String _lastGeneratedContent = '';
  int _editorTab = 0;
  bool _dirty = false;

  @override
  void dispose() {
    _editorController.dispose();
    _apiService.dispose();
    super.dispose();
  }

  @override
  void initState() {
    super.initState();
    _apiService = widget.apiService ?? AiRepositoryApiService();
    _readmeContent = widget.initialContent;
    _editorController = TextEditingController(text: _readmeContent);
    _lastGeneratedContent = _readmeContent;
    _isFallback = widget.initialFallback;
  }

  Future<void> _generateReadme() async {
    if (_isGenerating) return;
    if (_dirty) {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Replace edited README?'),
          content: const Text(
            'Your manual edits have not been preserved as a generated version. '
            'Continue and save the edits in the restore history?',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            ElevatedButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Regenerate'),
            ),
          ],
        ),
      );
      if (confirmed != true) return;
    }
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
      final completeMarkdown = _appendApiReference(markdown);
      final isFallback =
          response['provider'] == 'Deterministic Analysis';
      setState(() {
        if (_readmeContent.isNotEmpty) _lastGeneratedContent = _readmeContent;
        _readmeContent = completeMarkdown;
        _editorController.text = completeMarkdown;
        _dirty = false;
        _isFallback = isFallback;
        _errorMessage = isFallback
            ? response['fallback_message']?.toString()
            : null;
      });
      widget.onReadmeChanged?.call(completeMarkdown);
      widget.onFallbackChanged?.call(isFallback);
    } on RepositoryApiException catch (error) {
      if (mounted) {
        if (_readmeContent.isNotEmpty) {
          setState(() => _errorMessage = error.message);
          return;
        }
        final fallback = _appendApiReference(
          DocumentationAnalysisService.buildDeterministicReadme(
            widget.contextData,
          ),
        );
        setState(() {
          _errorMessage = error.message;
          _readmeContent = fallback;
          _editorController.text = fallback;
          _dirty = false;
          _isFallback = true;
        });
        widget.onReadmeChanged?.call(fallback);
        widget.onFallbackChanged?.call(true);
      }
    } finally {
      if (mounted) setState(() => _isGenerating = false);
    }
  }

  String _appendApiReference(String markdown) {
    if (widget.apiEndpoints.isEmpty) return markdown;
    final lines = [
      '',
      '## API endpoints detected in fetched source',
      '',
      ...widget.apiEndpoints.map(
        (endpoint) =>
            '- **${endpoint.method} ${endpoint.route}** — `${endpoint.filePath}:${endpoint.line}` (${endpoint.handler})',
      ),
    ];
    return '$markdown\n${lines.join('\n')}';
  }

  Future<void> _copyReadme() async {
    await Clipboard.setData(ClipboardData(text: _readmeContent));
    if (!mounted) return;
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('README copied to clipboard')));
  }

  Future<void> _downloadReadme() async {
    final path = await downloadReadme(_readmeContent);
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          path == null
              ? 'Could not start the README download.'
              : 'README.md ${path == 'README.md' ? 'download started' : 'saved'}',
        ),
      ),
    );
  }

  Future<void> _clearReadme() async {
    if (_readmeContent.isEmpty) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Clear README editor?'),
        content: const Text('The current Markdown content will be removed.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          ElevatedButton(
            onPressed: () => Navigator.pop(context, true),
            style: ElevatedButton.styleFrom(backgroundColor: AppColors.danger),
            child: const Text('Clear'),
          ),
        ],
      ),
    );
    if (confirmed != true) return;
    setState(() {
      if (_readmeContent.isNotEmpty) _lastGeneratedContent = _readmeContent;
      _readmeContent = '';
      _editorController.clear();
      _dirty = false;
      _isFallback = false;
    });
    widget.onReadmeChanged?.call('');
  }

  void _restoreReadme() {
    if (_lastGeneratedContent.isEmpty) return;
    setState(() {
      _readmeContent = _lastGeneratedContent;
      _editorController.text = _lastGeneratedContent;
      _dirty = false;
    });
    widget.onReadmeChanged?.call(_lastGeneratedContent);
  }

  Widget _buildReadmeWorkspace() {
    final editor = TextField(
      controller: _editorController,
      keyboardType: TextInputType.multiline,
      maxLines: null,
      expands: true,
      onChanged: (value) {
        setState(() {
          _readmeContent = value;
          _dirty = true;
        });
        widget.onReadmeChanged?.call(value);
      },
      style: const TextStyle(
        color: AppColors.textPrimary,
        fontFamily: 'monospace',
        fontSize: 12,
        height: 1.55,
      ),
      decoration: const InputDecoration(
        hintText: '# Repository title\n\nStart editing Markdown...',
        border: InputBorder.none,
        contentPadding: EdgeInsets.all(16),
      ),
    );

    final preview = Container(
      width: double.infinity,
      height: double.infinity,
      padding: const EdgeInsets.all(16),
      child: _readmeContent.isEmpty
          ? const Text(
              'Your Markdown preview will appear here.',
              style: TextStyle(color: AppColors.textMuted),
            )
          : Markdown(
              data: _readmeContent,
              padding: EdgeInsets.zero,
              selectable: true,
              styleSheet: MarkdownStyleSheet(
                p: const TextStyle(
                  color: AppColors.textSecondary,
                  height: 1.6,
                ),
                h1: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 24,
                  fontWeight: FontWeight.w800,
                ),
                h2: const TextStyle(
                  color: AppColors.textPrimary,
                  fontSize: 19,
                  fontWeight: FontWeight.w700,
                ),
                code: const TextStyle(
                  fontFamily: 'monospace',
                  color: AppColors.primaryLight,
                ),
                codeblockDecoration: BoxDecoration(
                  color: AppColors.surfaceInput,
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: AppColors.border),
                ),
              ),
            ),
    );

    return LayoutBuilder(
      builder: (context, constraints) {
        final showSplit = _editorTab == 2 && constraints.maxWidth >= 850;
        final height = showSplit ? 520.0 : 480.0;
        return Container(
          height: height,
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: AppColors.border),
          ),
          child: showSplit
              ? Row(
                  children: [
                    Expanded(child: editor),
                    Container(width: 1, color: AppColors.border),
                    Expanded(child: preview),
                  ],
                )
              : _editorTab == 1
                  ? preview
                  : editor,
        );
      },
    );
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
            Expanded(child: _sectionTitle('Markdown Editor')),
            Text(
              _dirty
                  ? 'Edited README'
                  : _isFallback
                  ? 'Deterministic fallback'
                  : 'AI draft',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
          ],
        ),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            ChoiceChip(
              label: const Text('Edit'),
              selected: _editorTab == 0,
              onSelected: (_) => setState(() => _editorTab = 0),
            ),
            ChoiceChip(
              label: const Text('Preview'),
              selected: _editorTab == 1,
              onSelected: (_) => setState(() => _editorTab = 1),
            ),
            ChoiceChip(
              label: const Text('Split'),
              selected: _editorTab == 2,
              onSelected: (_) => setState(() => _editorTab = 2),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _buildReadmeWorkspace(),
        const SizedBox(height: 10),
        Wrap(
          spacing: 8,
          runSpacing: 8,
          children: [
            OutlinedButton.icon(
              onPressed: _readmeContent.isEmpty ? null : _copyReadme,
              icon: const Icon(Icons.copy, size: 15),
              label: const Text('Copy Markdown'),
            ),
            OutlinedButton.icon(
              onPressed: _readmeContent.isEmpty ? null : _downloadReadme,
              icon: const Icon(Icons.download_rounded, size: 15),
              label: const Text('Download README.md'),
            ),
            OutlinedButton.icon(
              onPressed: _lastGeneratedContent.isEmpty ? null : _restoreReadme,
              icon: const Icon(Icons.restore_rounded, size: 15),
              label: const Text('Restore'),
            ),
            OutlinedButton.icon(
              onPressed: _readmeContent.isEmpty ? null : _clearReadme,
              icon: const Icon(Icons.delete_outline, size: 15),
              label: const Text('Clear'),
            ),
          ],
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
