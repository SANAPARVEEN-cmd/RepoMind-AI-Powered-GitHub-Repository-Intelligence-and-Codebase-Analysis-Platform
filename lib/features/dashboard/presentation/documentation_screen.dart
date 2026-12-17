import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/documentation_analysis_service.dart';
import '../../../core/services/github_service.dart';
import 'documentation_sections.dart';
import 'readme_generator_section.dart';

class DocumentationScreen extends StatefulWidget {
  final String repositoryName;
  final Map<String, dynamic> aiContext;
  final GitHubRepositoryData repository;
  final Future<String?> Function(String path) onLoadSourceFile;

  const DocumentationScreen({
    super.key,
    required this.repositoryName,
    required this.aiContext,
    required this.repository,
    required this.onLoadSourceFile,
  });

  @override
  State<DocumentationScreen> createState() => _DocumentationScreenState();
}

class _DocumentationScreenState extends State<DocumentationScreen> {
  int _selectedIndex = 0;
  String _readmeContent = '';
  bool _readmeIsFallback = false;
  String? _selectedFilePath;
  final Map<String, String> _loadedSources = {};

  @override
  void initState() {
    super.initState();
    _loadedSources.addAll(widget.repository.sourceFiles);
    _loadedSources.addAll(widget.repository.configurationFiles);
  }

  final List<_DocumentationItem> _items = [
    _DocumentationItem(
      title: 'README',
      subtitle: 'Project introduction and setup',
      icon: Icons.menu_book_outlined,
    ),
    _DocumentationItem(
      title: 'File Documentation',
      subtitle: 'Understand source files',
      icon: Icons.folder_open_outlined,
    ),
    _DocumentationItem(
      title: 'Classes & Functions',
      subtitle: 'Code elements and methods',
      icon: Icons.data_object,
    ),
    _DocumentationItem(
      title: 'API Reference',
      subtitle: 'Endpoints and responses',
      icon: Icons.api_outlined,
    ),
    _DocumentationItem(
      title: 'Architecture Guide',
      subtitle: 'Project structure and flow',
      icon: Icons.account_tree_outlined,
    ),
  ];

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppColors.background,
      drawer: MediaQuery.of(context).size.width < 850
          ? Drawer(
              backgroundColor: AppColors.surface,
              child: SafeArea(child: _buildSidebar()),
            )
          : null,
      appBar: AppBar(
        backgroundColor: AppColors.background,
        elevation: 0,
        leading: MediaQuery.of(context).size.width < 850
            ? Builder(
                builder: (context) => IconButton(
                  icon: const Icon(Icons.menu),
                  onPressed: () => Scaffold.of(context).openDrawer(),
                ),
              )
            : IconButton(
                icon: const Icon(Icons.arrow_back),
                onPressed: () => Navigator.pop(context),
              ),
        title: Text(
          widget.repositoryName,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 15,
            fontWeight: FontWeight.w600,
          ),
        ),
        actions: [
          IconButton(
            tooltip: 'Copy documentation',
            onPressed: _copyCurrentDocumentation,
            icon: const Icon(
              Icons.copy_outlined,
              color: AppColors.textSecondary,
              size: 19,
            ),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, constraints) {
            final isDesktop = constraints.maxWidth >= 850;

            return Row(
              children: [
                if (isDesktop) SizedBox(width: 255, child: _buildSidebar()),
                Expanded(child: _buildContent()),
              ],
            );
          },
        ),
      ),
    );
  }

  // DOCUMENTATION SIDEBAR

  Widget _buildSidebar() {
    return Container(
      decoration: BoxDecoration(
        color: AppColors.surface,
        border: Border(right: BorderSide(color: AppColors.border)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Container(
                      padding: const EdgeInsets.all(9),
                      decoration: BoxDecoration(
                        color: AppColors.primary.withValues(alpha: 0.13),
                        borderRadius: BorderRadius.circular(10),
                      ),
                      child: const Icon(
                        Icons.menu_book_outlined,
                        color: AppColors.primaryLight,
                        size: 21,
                      ),
                    ),
                    const SizedBox(width: 11),
                    const Expanded(
                      child: Text(
                        'Documentation',
                        style: TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                Text(
                  widget.repositoryName,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          const Divider(height: 1, color: AppColors.border),
          const Padding(
            padding: EdgeInsets.fromLTRB(20, 22, 20, 10),
            child: Text(
              'DOCUMENTATION',
              style: TextStyle(
                color: AppColors.textMuted,
                fontSize: 10,
                fontWeight: FontWeight.w700,
                letterSpacing: 1.2,
              ),
            ),
          ),
          Expanded(
            child: ListView.builder(
              padding: const EdgeInsets.symmetric(horizontal: 12),
              itemCount: _items.length,
              itemBuilder: (context, index) {
                final item = _items[index];
                final selected = _selectedIndex == index;

                return Padding(
                  padding: const EdgeInsets.only(bottom: 5),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(9),
                    onTap: () {
                      setState(() {
                        _selectedIndex = index;
                      });

                      if (MediaQuery.of(context).size.width < 850) {
                        Navigator.pop(context);
                      }
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 12,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: selected
                            ? AppColors.primary.withValues(alpha: 0.13)
                            : Colors.transparent,
                        borderRadius: BorderRadius.circular(9),
                        border: selected
                            ? Border.all(
                                color: AppColors.primary.withValues(
                                  alpha: 0.25,
                                ),
                              )
                            : null,
                      ),
                      child: Row(
                        children: [
                          Icon(
                            item.icon,
                            size: 19,
                            color: selected
                                ? AppColors.primaryLight
                                : AppColors.textSecondary,
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  item.title,
                                  style: TextStyle(
                                    color: selected
                                        ? AppColors.primaryLight
                                        : AppColors.textPrimary,
                                    fontSize: 12,
                                    fontWeight: selected
                                        ? FontWeight.w600
                                        : FontWeight.w500,
                                  ),
                                ),
                                const SizedBox(height: 3),
                                Text(
                                  item.subtitle,
                                  style: const TextStyle(
                                    color: AppColors.textMuted,
                                    fontSize: 10,
                                  ),
                                ),
                              ],
                            ),
                          ),
                          if (selected)
                            const Icon(
                              Icons.chevron_right,
                              color: AppColors.primaryLight,
                              size: 17,
                            ),
                        ],
                      ),
                    ),
                  ),
                );
              },
            ),
          ),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceInput,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.auto_awesome,
                    color: AppColors.primaryLight,
                    size: 17,
                  ),
                  SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'Generated by RepoMind AI',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 10,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }

  // MAIN DOCUMENTATION CONTENT

  Widget _buildContent() {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _buildPageHeader(),
        const Divider(height: 1, color: AppColors.border),
        Expanded(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 950),
                child: _buildSelectedContent(),
              ),
            ),
          ),
        ),
      ],
    );
  }

  Widget _buildPageHeader() {
    final item = _items[_selectedIndex];

    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 20, 24, 18),
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  item.title,
                  style: const TextStyle(
                    color: AppColors.textPrimary,
                    fontSize: 23,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 5),
                Text(
                  item.subtitle,
                  style: const TextStyle(
                    color: AppColors.textSecondary,
                    fontSize: 12,
                  ),
                ),
              ],
            ),
          ),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 7),
            decoration: BoxDecoration(
              color: AppColors.primary.withValues(alpha: 0.1),
              borderRadius: BorderRadius.circular(8),
            ),
            child: Row(
              children: [
                Icon(
                  _selectedIndex == 0 &&
                          _readmeContent.isNotEmpty &&
                          !_readmeIsFallback
                      ? Icons.auto_awesome_outlined
                      : Icons.verified_outlined,
                  color: AppColors.primaryLight,
                  size: 14,
                ),
                SizedBox(width: 5),
                Text(
                  _sectionStatus,
                  style: TextStyle(
                    color: AppColors.primaryLight,
                    fontSize: 10,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildSelectedContent() {
    switch (_selectedIndex) {
      case 0:
        return _buildReadme();
      case 1:
        return FileDocumentationSection(
          repository: widget.repository,
          loadedSources: _loadedSources,
          aiContext: widget.aiContext,
          onLoadSourceFile: widget.onLoadSourceFile,
          onSourceLoaded: (entry) {
            setState(() => _loadedSources[entry.key] = entry.value);
          },
          onSelectedPathChanged: (path) {
            setState(() => _selectedFilePath = path);
          },
          initialSelectedPath: _selectedFilePath,
        );
      case 2:
        return ClassesFunctionsSection(
          repository: widget.repository,
          sources: Map<String, String>.unmodifiable(_loadedSources),
          aiContext: widget.aiContext,
        );
      case 3:
        return ApiReferenceSection(
          sources: Map<String, String>.unmodifiable(_loadedSources),
        );
      case 4:
        return ArchitectureGuideSection(
          repository: widget.repository,
          aiContext: widget.aiContext,
        );
      default:
        return const SizedBox.shrink();
    }
  }

  // README VIEWER

  Widget _buildReadme() {
    return ReadmeGeneratorSection(
      contextData: widget.aiContext,
      initialContent: _readmeContent,
      initialFallback: _readmeIsFallback,
      apiEndpoints: DocumentationAnalysisService().extractApiEndpoints(
        _loadedSources,
      ),
      onReadmeChanged: (content) {
        setState(() => _readmeContent = content);
      },
      onFallbackChanged: (isFallback) {
        setState(() => _readmeIsFallback = isFallback);
      },
    );
  }

  String get _sectionStatus {
    switch (_selectedIndex) {
      case 0:
        return _readmeContent.isEmpty
            ? 'Ready'
            : _readmeIsFallback
            ? 'Deterministic draft'
            : 'AI draft';
      case 1:
        return '${widget.repository.files.where((file) => !file.isFolder).length} files';
      case 2:
        return 'Source-backed';
      case 3:
        return 'Source-backed';
      case 4:
        return 'Repository-derived';
      default:
        return '';
    }
  }

  Future<void> _copyCurrentDocumentation() async {
    final text = _currentDocumentation();
    if (text.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('There is no documentation content to copy yet.'),
        ),
      );
      return;
    }
    await Clipboard.setData(ClipboardData(text: text));

    if (!mounted) return;

    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Documentation copied successfully.')),
    );
  }

  String _currentDocumentation() {
    if (_selectedIndex == 0) return _readmeContent;
    if (_selectedIndex == 1) {
      final path = _selectedFilePath;
      final source = path == null ? null : _loadedSources[path];
      if (path == null) return '';
      if (source == null) {
        return '# File Documentation\n\n`$path`\n\nSource was not fetched.';
      }
      final facts = DocumentationAnalysisService().explainFile(
        path,
        source,
        _loadedSources,
      );
      return [
        '# $path',
        '',
        facts.purpose,
        '',
        '## Responsibilities',
        ...facts.responsibilities.map((item) => '- $item'),
        '',
        '## Imports',
        ...facts.imports.map((item) => '- `$item`'),
        '',
        '## Source',
        '```',
        source,
        '```',
      ].join('\n');
    }
    if (_selectedIndex == 2) {
      final symbols = DocumentationAnalysisService().extractSymbols(
        _loadedSources,
      );
      return [
        '# Classes & Functions',
        ...symbols.map(
          (symbol) =>
              '- **${symbol.kind} ${symbol.name}** — `${symbol.filePath}:${symbol.startLine}` · `${symbol.signature}`',
        ),
      ].join('\n');
    }
    if (_selectedIndex == 3) {
      final endpoints = DocumentationAnalysisService().extractApiEndpoints(
        _loadedSources,
      );
      return [
        '# API Reference',
        ...endpoints.map(
          (endpoint) =>
              '- **${endpoint.method} ${endpoint.route}** — ${endpoint.handler} (`${endpoint.filePath}:${endpoint.line}`)',
        ),
      ].join('\n');
    }
    final technologies = widget.aiContext['detected_technologies'];
    final technologyNames = technologies is List
        ? technologies
              .whereType<Map>()
              .map((item) => item['name'])
              .whereType<String>()
              .toList()
        : <String>[];
    final architecture = DocumentationAnalysisService().analyzeArchitecture(
      widget.repository,
      technologyNames,
    );
    return [
      '# Architecture Guide',
      '',
      architecture.overview,
      '',
      '## Components',
      ...architecture.modules.map(
        (module) => '- `${module.path}`: ${module.responsibility}',
      ),
      '',
      '## Entry points',
      ...architecture.entryPoints.map((path) => '- `$path`'),
      '',
      '## Observed connections',
      ...architecture.connections.map(
        (edge) => '- ${edge.from} → ${edge.to}: ${edge.evidence}',
      ),
    ].join('\n');
  }
}

class _DocumentationItem {
  final String title;
  final String subtitle;
  final IconData icon;

  const _DocumentationItem({
    required this.title,
    required this.subtitle,
    required this.icon,
  });
}
