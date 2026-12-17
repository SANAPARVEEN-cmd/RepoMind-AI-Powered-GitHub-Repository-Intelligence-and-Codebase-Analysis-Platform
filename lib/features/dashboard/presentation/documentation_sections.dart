import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/ai_repository_api_service.dart';
import '../../../core/services/documentation_analysis_service.dart';
import '../../../core/services/github_service.dart';
import '../../../core/services/repository_api_service.dart';
import '../../../core/services/technology_detetction_service.dart';

class FileDocumentationSection extends StatefulWidget {
  final GitHubRepositoryData repository;
  final Map<String, String> loadedSources;
  final Map<String, dynamic> aiContext;
  final Future<String?> Function(String path) onLoadSourceFile;
  final ValueChanged<MapEntry<String, String>> onSourceLoaded;
  final ValueChanged<String?> onSelectedPathChanged;
  final String? initialSelectedPath;

  const FileDocumentationSection({
    super.key,
    required this.repository,
    required this.loadedSources,
    required this.aiContext,
    required this.onLoadSourceFile,
    required this.onSourceLoaded,
    required this.onSelectedPathChanged,
    this.initialSelectedPath,
  });

  @override
  State<FileDocumentationSection> createState() =>
      _FileDocumentationSectionState();
}

class _FileDocumentationSectionState extends State<FileDocumentationSection> {
  final _analysis = DocumentationAnalysisService();
  final _searchController = TextEditingController();
  final Set<String> _expanded = {};
  late List<_FileNode> _roots;
  String _query = '';
  String _filter = 'All files';
  String? _selectedPath;
  String? _loadingPath;
  final Set<String> _pendingFileLoads = {};
  String? _loadError;
  String? _loadedContent;

  @override
  void initState() {
    super.initState();
    _roots = _buildTree();
    _expanded.addAll(
      widget.repository.files
          .where((file) => file.isFolder && !file.path.contains('/'))
          .map((file) => file.path),
    );
    if (widget.initialSelectedPath != null) {
      _selectedPath = widget.initialSelectedPath;
      _loadedContent =
          widget.loadedSources[_selectedPath] ??
          widget.repository.sourceFiles[_selectedPath] ??
          widget.repository.configurationFiles[_selectedPath];
    }
    if (_selectedPath == null && widget.loadedSources.isNotEmpty) {
      _selectedPath = widget.loadedSources.keys.first;
      _loadedContent = widget.loadedSources[_selectedPath];
    }
  }

  @override
  void didUpdateWidget(covariant FileDocumentationSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.repository.files != widget.repository.files) {
      _roots = _buildTree();
    }
    if (oldWidget.loadedSources != widget.loadedSources &&
        _selectedPath != null &&
        widget.loadedSources.containsKey(_selectedPath)) {
      _loadedContent = widget.loadedSources[_selectedPath];
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: TextField(
                      controller: _searchController,
                      onChanged: (value) =>
                          setState(() => _query = value.trim()),
                      decoration: _inputDecoration('Search repository files')
                          .copyWith(
                            prefixIcon: const Icon(Icons.search, size: 19),
                            suffixIcon: _query.isEmpty
                                ? null
                                : IconButton(
                                    tooltip: 'Clear search',
                                    onPressed: () {
                                      _searchController.clear();
                                      setState(() => _query = '');
                                    },
                                    icon: const Icon(Icons.clear, size: 18),
                                  ),
                          ),
                    ),
                  ),
                  const SizedBox(width: 10),
                  DropdownButton<String>(
                    value: _filter,
                    dropdownColor: AppColors.surface,
                    underline: const SizedBox.shrink(),
                    items:
                        const [
                              'All files',
                              'Source files',
                              'Fetched files',
                              'Not fetched',
                            ]
                            .map(
                              (value) => DropdownMenuItem(
                                value: value,
                                child: Text(value),
                              ),
                            )
                            .toList(),
                    onChanged: (value) {
                      if (value != null) setState(() => _filter = value);
                    },
                  ),
                ],
              ),
              const SizedBox(height: 8),
              Text(
                '${widget.repository.files.where((f) => !f.isFolder).length} files · '
                '${widget.loadedSources.length} source/config files available',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            if (constraints.maxWidth >= 760) {
              return SizedBox(
                height: 630,
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    SizedBox(width: 290, child: _treePanel(_roots)),
                    const SizedBox(width: 14),
                    Expanded(child: _filePanel()),
                  ],
                ),
              );
            }
            return Column(
              children: [
                SizedBox(height: 300, child: _treePanel(_roots)),
                const SizedBox(height: 14),
                _filePanel(),
              ],
            );
          },
        ),
      ],
    );
  }

  Widget _treePanel(List<_FileNode> roots) => _panel(
    child: widget.repository.files.isEmpty
        ? _empty('No files were returned in the repository tree.')
        : roots.where(_matches).isEmpty
        ? _empty('No repository files match this search and filter.')
        : ListView(children: _treeWidgets(roots)),
  );

  List<_FileNode> _buildTree() {
    final roots = <String, _MutableFileNode>{};
    for (final entry in widget.repository.files) {
      final parts = entry.path.split('/').where((part) => part.isNotEmpty);
      var map = roots;
      var path = '';
      final values = parts.toList();
      for (var index = 0; index < values.length; index++) {
        final name = values[index];
        path = path.isEmpty ? name : '$path/$name';
        final isLast = index == values.length - 1;
        final folder = !isLast || entry.isFolder;
        final node = map.putIfAbsent(
          name,
          () => _MutableFileNode(
            name: name,
            path: path,
            isFolder: folder,
            size: isLast ? entry.size : null,
          ),
        );
        if (isLast) {
          node.isFolder = entry.isFolder;
          node.size = entry.size;
        }
        map = node.children;
      }
    }

    List<_FileNode> freeze(Map<String, _MutableFileNode> nodes) {
      final result = nodes.values
          .map(
            (node) => _FileNode(
              name: node.name,
              path: node.path,
              isFolder: node.isFolder,
              size: node.size,
              children: freeze(node.children),
            ),
          )
          .toList();
      result.sort((a, b) {
        if (a.isFolder != b.isFolder) return a.isFolder ? -1 : 1;
        return a.name.toLowerCase().compareTo(b.name.toLowerCase());
      });
      return result;
    }

    return freeze(roots);
  }

  bool _isAvailable(String path) =>
      widget.loadedSources.containsKey(path) ||
      widget.repository.sourceFiles.containsKey(path) ||
      widget.repository.configurationFiles.containsKey(path);

  bool _matches(_FileNode node) {
    final queryMatches =
        _query.isEmpty ||
        node.name.toLowerCase().contains(_query.toLowerCase()) ||
        node.path.toLowerCase().contains(_query.toLowerCase()) ||
        (node.isFolder && node.children.any(_matches));
    if (!queryMatches) return false;
    if (node.isFolder) return true;
    switch (_filter) {
      case 'Source files':
        return GitHubService.isSourceFilePreviewable(
          GitHubFileEntry(path: node.path, type: 'blob', size: node.size),
        );
      case 'Fetched files':
        return _isAvailable(node.path);
      case 'Not fetched':
        return !_isAvailable(node.path);
      default:
        return true;
    }
  }

  List<Widget> _treeWidgets(List<_FileNode> nodes, {int depth = 0}) {
    return nodes.where(_matches).expand((node) {
      final expanded = _query.isNotEmpty || _expanded.contains(node.path);
      return [
        InkWell(
          onTap: () => node.isFolder
              ? setState(() {
                  if (expanded) {
                    _expanded.remove(node.path);
                  } else {
                    _expanded.add(node.path);
                  }
                })
              : _selectFile(node),
          borderRadius: BorderRadius.circular(7),
          child: Container(
            padding: EdgeInsets.fromLTRB(5 + depth * 14, 9, 4, 9),
            decoration: BoxDecoration(
              color: _selectedPath == node.path
                  ? AppColors.primary.withValues(alpha: 0.12)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(7),
            ),
            child: Row(
              children: [
                Icon(
                  node.isFolder
                      ? (expanded
                            ? Icons.folder_open_outlined
                            : Icons.folder_outlined)
                      : Icons.insert_drive_file_outlined,
                  size: 16,
                  color: node.isFolder
                      ? AppColors.primaryLight
                      : AppColors.textMuted,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    node.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: _selectedPath == node.path
                          ? AppColors.primaryLight
                          : AppColors.textSecondary,
                      fontSize: 11,
                    ),
                  ),
                ),
                if (!node.isFolder)
                  Icon(
                    _isAvailable(node.path)
                        ? Icons.check_circle_outline
                        : Icons.cloud_download_outlined,
                    size: 14,
                    color: _isAvailable(node.path)
                        ? AppColors.success
                        : AppColors.textMuted,
                  ),
              ],
            ),
          ),
        ),
        if (node.isFolder && expanded)
          ..._treeWidgets(node.children, depth: depth + 1),
      ];
    }).toList();
  }

  Future<void> _selectFile(_FileNode node) async {
    setState(() {
      _selectedPath = node.path;
      _loadError = null;
      _loadedContent =
          widget.loadedSources[node.path] ??
          widget.repository.sourceFiles[node.path] ??
          widget.repository.configurationFiles[node.path];
    });
    widget.onSelectedPathChanged(node.path);
    if (_loadedContent != null) return;
    final entry = widget.repository.files.firstWhere(
      (file) => file.path == node.path,
      orElse: () => GitHubFileEntry(path: node.path, type: 'blob'),
    );
    if (!GitHubService.isSourceFilePreviewable(entry)) return;
    await _loadFile(node.path);
  }

  Future<void> _loadFile(String path) async {
    if (!_pendingFileLoads.add(path)) return;
    setState(() {
      _loadingPath = path;
      _loadError = null;
    });
    try {
      final content = await widget.onLoadSourceFile(path);
      if (!mounted) return;
      if (content == null) {
        if (_selectedPath == path) {
          setState(() {
            _loadError = 'GitHub did not return source for this file.';
          });
        }
        return;
      }
      widget.onSourceLoaded(MapEntry(path, content));
      if (_selectedPath == path) {
        setState(() => _loadedContent = content);
      }
    } on GitHubApiException catch (error) {
      if (mounted && _selectedPath == path) {
        setState(() => _loadError = error.message);
      }
    } catch (error) {
      if (mounted && _selectedPath == path) {
        setState(() => _loadError = 'Could not load this file: $error');
      }
    } finally {
      _pendingFileLoads.remove(path);
      if (mounted && _loadingPath == path) {
        setState(() => _loadingPath = null);
      }
    }
  }

  Widget _filePanel() {
    final path = _selectedPath;
    if (path == null) {
      return _panel(
        child: _empty('Select a file from the repository tree to inspect it.'),
      );
    }
    final source = _loadedContent;
    if (_loadingPath == path) {
      return _panel(
        child: const Center(
          child: Padding(
            padding: EdgeInsets.all(35),
            child: CircularProgressIndicator(color: AppColors.primaryLight),
          ),
        ),
      );
    }
    if (source == null) {
      final entry = widget.repository.files.firstWhere(
        (file) => file.path == path,
        orElse: () => GitHubFileEntry(path: path, type: 'blob'),
      );
      final canRetry = GitHubService.isSourceFilePreviewable(entry);
      return _panel(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _pathHeader(path),
            const SizedBox(height: 18),
            _empty(
              'Source for this file was not fetched. The repository tree is available, '
              'but this file is outside the initial source selection or cannot be previewed.',
            ),
            if (_loadError != null) ...[
              const SizedBox(height: 10),
              Text(
                _loadError!,
                style: const TextStyle(color: AppColors.danger),
              ),
            ],
            if (canRetry)
              TextButton.icon(
                onPressed: () => _loadFile(path),
                icon: const Icon(Icons.refresh, size: 16),
                label: const Text('Retry fetch'),
              ),
          ],
        ),
      );
    }

    final facts = _analysis.explainFile(path, source, {
      ...widget.repository.sourceFiles,
      ...widget.repository.configurationFiles,
      ...widget.loadedSources,
    });
    final aiContext = _fileAiContext(path);
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _pathHeader(path),
          const SizedBox(height: 16),
          _factHeading('Purpose and responsibilities'),
          const SizedBox(height: 6),
          Text(facts.purpose, style: _bodyStyle),
          if (facts.responsibilities.isNotEmpty) ...[
            const SizedBox(height: 8),
            ...facts.responsibilities.map((item) => _bullet(item)),
          ],
          const SizedBox(height: 16),
          _factHeading('Imports and dependencies'),
          const SizedBox(height: 6),
          if (facts.imports.isEmpty)
            Text('No imports were extracted from this file.', style: _bodyStyle)
          else
            ...facts.imports.map((item) => _bullet(item, monospace: true)),
          const SizedBox(height: 16),
          _factHeading('Connections to fetched files'),
          const SizedBox(height: 6),
          if (facts.relatedFiles.isEmpty)
            Text(
              'No direct file connections were confirmed from imports.',
              style: _bodyStyle,
            )
          else
            ...facts.relatedFiles.map((item) => _bullet(item, monospace: true)),
          const SizedBox(height: 16),
          _factHeading('Potential issues'),
          const SizedBox(height: 6),
          if (facts.issues.isEmpty)
            Text(
              'No TODO or FIXME markers were found in the fetched source.',
              style: _bodyStyle,
            )
          else
            ...facts.issues.map((item) => _bullet(item)),
          const SizedBox(height: 16),
          AiExplanationPanel(
            repository: widget.repository,
            path: path,
            source: source,
            contextData: aiContext,
            feature: 'file_documentation',
            title: 'AI file explanation',
          ),
          const SizedBox(height: 18),
          Row(
            children: [
              Expanded(
                child: _factHeading('Source code · ${facts.lineCount} lines'),
              ),
              IconButton(
                tooltip: 'Copy source',
                onPressed: () => _copyText(context, source, 'Source copied'),
                icon: const Icon(Icons.copy, size: 17),
              ),
            ],
          ),
          Container(
            width: double.infinity,
            constraints: const BoxConstraints(maxHeight: 420),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.background,
              borderRadius: BorderRadius.circular(9),
              border: Border.all(color: AppColors.border),
            ),
            child: SingleChildScrollView(
              child: SelectableText(
                source,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontFamily: 'monospace',
                  fontSize: 11,
                  height: 1.55,
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }

  Map<String, dynamic> _fileAiContext(String path) {
    final context = Map<String, dynamic>.from(widget.aiContext);
    context['file_paths'] = [path];
    return context;
  }

  Widget _pathHeader(String path) => Row(
    children: [
      const Icon(
        Icons.insert_drive_file_outlined,
        color: AppColors.primaryLight,
        size: 18,
      ),
      const SizedBox(width: 8),
      Expanded(
        child: SelectableText(
          path,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ),
    ],
  );
}

class ClassesFunctionsSection extends StatefulWidget {
  final GitHubRepositoryData repository;
  final Map<String, String> sources;
  final Map<String, dynamic> aiContext;

  const ClassesFunctionsSection({
    super.key,
    required this.repository,
    required this.sources,
    required this.aiContext,
  });

  @override
  State<ClassesFunctionsSection> createState() =>
      _ClassesFunctionsSectionState();
}

class _ClassesFunctionsSectionState extends State<ClassesFunctionsSection> {
  final _search = TextEditingController();
  String _query = '';
  String _type = 'All symbols';
  String _file = 'All files';
  DocumentationSymbol? _selected;
  final _analysis = DocumentationAnalysisService();
  late List<DocumentationSymbol> _allSymbols;

  @override
  void initState() {
    super.initState();
    _allSymbols = _analysis.extractSymbols(widget.sources);
  }

  @override
  void didUpdateWidget(covariant ClassesFunctionsSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sources != widget.sources) {
      _allSymbols = _analysis.extractSymbols(widget.sources);
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final symbols = _allSymbols
        .where(
          (symbol) =>
              (_query.isEmpty ||
                  symbol.name.toLowerCase().contains(_query.toLowerCase()) ||
                  symbol.filePath.toLowerCase().contains(
                    _query.toLowerCase(),
                  )) &&
              (_type == 'All symbols' || symbol.kind == _type) &&
              (_file == 'All files' || symbol.filePath == _file),
        )
        .toList();
    final unsupported = widget.repository.files
        .where(
          (file) =>
              !file.isFolder &&
              _isSourceLanguage(file.path) &&
              !_supported(file.path),
        )
        .length;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: _inputDecoration('Search classes and functions')
                    .copyWith(prefixIcon: const Icon(Icons.search, size: 19)),
              ),
              const SizedBox(height: 10),
              Wrap(
                spacing: 10,
                runSpacing: 8,
                children: [
                  _filterDropdown(
                    value: _type,
                    values: const [
                      'All symbols',
                      'Class',
                      'Function',
                      'Method',
                    ],
                    onChanged: (value) => setState(() => _type = value),
                  ),
                  _filterDropdown(
                    value: _file,
                    values: ['All files', ...widget.sources.keys],
                    onChanged: (value) => setState(() => _file = value),
                  ),
                ],
              ),
              const SizedBox(height: 7),
              Text(
                '${symbols.length} extracted symbols · ${widget.sources.length} available files'
                '${unsupported > 0 ? ' · $unsupported file(s) have unsupported/partial extraction' : ''}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 5),
              const Text(
                'Language-aware static extraction is conservative; generated syntax, multiline declarations, or unsupported constructs may be omitted.',
                style: TextStyle(color: AppColors.textMuted, fontSize: 10),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (widget.sources.isEmpty)
          _panel(
            child: _empty(
              'No source files are available for symbol extraction.',
            ),
          )
        else if (symbols.isEmpty)
          _panel(
            child: _empty(
              unsupported == widget.sources.length
                  ? 'The fetched source languages are not supported by the current symbol extractors.'
                  : 'No class or function declarations matched these filters.',
            ),
          )
        else
          ...symbols.map(
            (symbol) => Padding(
              padding: const EdgeInsets.only(bottom: 9),
              child: _symbolCard(symbol),
            ),
          ),
      ],
    );
  }

  Widget _symbolCard(DocumentationSymbol symbol) {
    final selected =
        _selected?.filePath == symbol.filePath &&
        _selected?.startLine == symbol.startLine;
    return _panel(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          InkWell(
            onTap: () => setState(() => _selected = selected ? null : symbol),
            child: Row(
              children: [
                Icon(
                  symbol.kind == 'Class'
                      ? Icons.class_outlined
                      : Icons.functions,
                  color: AppColors.primaryLight,
                  size: 18,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    '${symbol.kind}: ${symbol.name}',
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontWeight: FontWeight.w600,
                      fontSize: 13,
                    ),
                  ),
                ),
                Text(
                  'L${symbol.startLine}–${symbol.endLine}',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 10,
                  ),
                ),
                Icon(
                  selected ? Icons.expand_less : Icons.expand_more,
                  color: AppColors.textMuted,
                ),
              ],
            ),
          ),
          const SizedBox(height: 7),
          Text(
            symbol.filePath,
            style: const TextStyle(color: AppColors.primaryLight, fontSize: 11),
          ),
          if (symbol.parentClass != null)
            Text(
              'Member of ${symbol.parentClass}',
              style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
            ),
          const SizedBox(height: 7),
          SelectableText(
            symbol.signature,
            style: const TextStyle(
              color: AppColors.textSecondary,
              fontFamily: 'monospace',
              fontSize: 11,
            ),
          ),
          if (selected) ...[
            const SizedBox(height: 12),
            AiExplanationPanel(
              repository: widget.repository,
              path: symbol.filePath,
              source: symbol.source,
              contextData: widget.aiContext,
              feature: 'file_documentation',
              title: 'AI symbol explanation',
              lineStart: symbol.startLine,
              symbolName: symbol.name,
            ),
            const SizedBox(height: 10),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(11),
              decoration: BoxDecoration(
                color: AppColors.background,
                borderRadius: BorderRadius.circular(8),
              ),
              child: SelectableText(
                symbol.source,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontFamily: 'monospace',
                  fontSize: 10,
                  height: 1.5,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }

  bool _isSourceLanguage(String path) => const {
    '.py',
    '.dart',
    '.js',
    '.jsx',
    '.mjs',
    '.cjs',
    '.ts',
    '.tsx',
    '.java',
    '.kt',
    '.kts',
    '.go',
    '.rs',
    '.php',
    '.rb',
    '.cs',
    '.swift',
    '.c',
    '.h',
    '.cc',
    '.cpp',
    '.hpp',
    '.sh',
    '.sql',
    '.html',
    '.htm',
    '.css',
    '.scss',
    '.sass',
    '.vue',
    '.svelte',
  }.any(path.toLowerCase().endsWith);

  bool _supported(String path) => const {
    '.py',
    '.dart',
    '.js',
    '.jsx',
    '.mjs',
    '.cjs',
    '.ts',
    '.tsx',
    '.java',
    '.kt',
    '.kts',
    '.go',
    '.rs',
    '.php',
    '.rb',
    '.cs',
  }.any(path.toLowerCase().endsWith);
}

class ApiReferenceSection extends StatefulWidget {
  final Map<String, String> sources;

  const ApiReferenceSection({super.key, required this.sources});

  @override
  State<ApiReferenceSection> createState() => _ApiReferenceSectionState();
}

class _ApiReferenceSectionState extends State<ApiReferenceSection> {
  final _search = TextEditingController();
  String _query = '';
  String _method = 'All methods';
  late List<ApiEndpointDocumentation> _allEndpoints;

  @override
  void initState() {
    super.initState();
    _allEndpoints = DocumentationAnalysisService().extractApiEndpoints(
      widget.sources,
    );
  }

  @override
  void didUpdateWidget(covariant ApiReferenceSection oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.sources != widget.sources) {
      _allEndpoints = DocumentationAnalysisService().extractApiEndpoints(
        widget.sources,
      );
    }
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final endpoints = _allEndpoints
        .where(
          (endpoint) =>
              (_method == 'All methods' ||
                  endpoint.method.toUpperCase().contains(_method)) &&
              (_query.isEmpty ||
                  endpoint.route.toLowerCase().contains(_query.toLowerCase()) ||
                  endpoint.handler.toLowerCase().contains(
                    _query.toLowerCase(),
                  ) ||
                  endpoint.filePath.toLowerCase().contains(
                    _query.toLowerCase(),
                  )),
        )
        .toList();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panel(
          child: Column(
            children: [
              TextField(
                controller: _search,
                onChanged: (value) => setState(() => _query = value.trim()),
                decoration: _inputDecoration(
                  'Search endpoint, route, or handler',
                ).copyWith(prefixIcon: const Icon(Icons.search, size: 19)),
              ),
              const SizedBox(height: 8),
              Align(
                alignment: Alignment.centerLeft,
                child: _filterDropdown(
                  value: _method,
                  values: const [
                    'All methods',
                    'GET',
                    'POST',
                    'PUT',
                    'PATCH',
                    'DELETE',
                    'View-defined',
                  ],
                  onChanged: (value) => setState(() => _method = value),
                ),
              ),
              const SizedBox(height: 6),
              Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Scanned ${widget.sources.length} fetched source files. Endpoints not present in fetched files cannot be confirmed.',
                  style: const TextStyle(
                    color: AppColors.textMuted,
                    fontSize: 11,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              const Align(
                alignment: Alignment.centerLeft,
                child: Text(
                  'Route and handler patterns are statically extracted; schemas and inherited framework behavior remain incomplete unless explicit evidence is shown.',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 10),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        if (endpoints.isEmpty)
          _panel(
            child: _empty(
              widget.sources.isEmpty
                  ? 'No source files are available to inspect for API routes.'
                  : 'No API route declarations were detected in the fetched source files.',
            ),
          )
        else
          ...endpoints.map(
            (endpoint) => Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: _panel(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Wrap(
                      crossAxisAlignment: WrapCrossAlignment.center,
                      spacing: 9,
                      children: [
                        _methodBadge(endpoint.method),
                        SelectableText(
                          endpoint.route,
                          style: const TextStyle(
                            color: AppColors.textPrimary,
                            fontFamily: 'monospace',
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 9),
                    Text('Handler: ${endpoint.handler}', style: _bodyStyle),
                    if (endpoint.parameters.isNotEmpty) ...[
                      const SizedBox(height: 5),
                      Text(
                        'Handler parameters: ${endpoint.parameters.join(', ')}',
                        style: const TextStyle(
                          color: AppColors.textSecondary,
                          fontFamily: 'monospace',
                          fontSize: 10,
                        ),
                      ),
                    ],
                    const SizedBox(height: 4),
                    SelectableText(
                      '${endpoint.filePath}:${endpoint.line}',
                      style: const TextStyle(
                        color: AppColors.primaryLight,
                        fontSize: 11,
                      ),
                    ),
                    const SizedBox(height: 7),
                    Text(
                      endpoint.certainty,
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                    const SizedBox(height: 4),
                    SelectableText(
                      endpoint.evidence,
                      style: const TextStyle(
                        color: AppColors.textSecondary,
                        fontFamily: 'monospace',
                        fontSize: 10,
                      ),
                    ),
                    if (endpoint.handlerFilePath != null &&
                        endpoint.handlerLine != null)
                      SelectableText(
                        'Handler definition: ${endpoint.handlerFilePath}:${endpoint.handlerLine}',
                        style: const TextStyle(
                          color: AppColors.textMuted,
                          fontSize: 10,
                        ),
                      ),
                    const SizedBox(height: 7),
                    if (endpoint.requestEvidence != null)
                      _endpointEvidence(
                        'Request access observed',
                        endpoint.requestEvidence!,
                      ),
                    if (endpoint.responseEvidence != null)
                      _endpointEvidence(
                        'Response construction observed',
                        endpoint.responseEvidence!,
                      ),
                    if (endpoint.authenticationEvidence != null)
                      _endpointEvidence(
                        'Authentication marker observed',
                        endpoint.authenticationEvidence!,
                      ),
                    const Text(
                      'Request body and response schemas are not inferred from access or construction markers.',
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
      ],
    );
  }

  Widget _endpointEvidence(String label, String evidence) => Padding(
    padding: const EdgeInsets.only(bottom: 6),
    child: SelectableText(
      '$label: $evidence',
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontFamily: 'monospace',
        fontSize: 10,
      ),
    ),
  );
}

class ArchitectureGuideSection extends StatelessWidget {
  final GitHubRepositoryData repository;
  final Map<String, dynamic> aiContext;

  const ArchitectureGuideSection({
    super.key,
    required this.repository,
    required this.aiContext,
  });

  @override
  Widget build(BuildContext context) {
    final technologies = TechnologyDetectionService()
        .detect(
          repository.files,
          configurationFiles: repository.configurationFiles,
        )
        .map((technology) => technology.name)
        .toList();
    final architecture = DocumentationAnalysisService().analyzeArchitecture(
      repository,
      technologies,
    );
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _heading('Repository architecture overview'),
              const SizedBox(height: 8),
              Text(architecture.overview, style: _bodyStyle),
              const SizedBox(height: 8),
              Text(
                repository.treeTruncated
                    ? 'GitHub reported a truncated file tree; this view is partial.'
                    : 'Folder and component observations are based on the returned repository tree.',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 11,
                ),
              ),
              const SizedBox(height: 16),
              AiExplanationPanel(
                repository: repository,
                path: 'repository-architecture',
                source: '',
                contextData: aiContext,
                feature: 'architecture',
                title: 'AI architecture interpretation',
                fullContext: true,
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        _panel(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _heading('Detected components'),
              const SizedBox(height: 10),
              if (architecture.modules.isEmpty)
                _empty('No file paths were returned.')
              else
                ...architecture.modules.map(
                  (module) => Padding(
                    padding: const EdgeInsets.only(bottom: 10),
                    child: Container(
                      width: double.infinity,
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        color: AppColors.background,
                        borderRadius: BorderRadius.circular(9),
                        border: Border.all(color: AppColors.border),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            module.name,
                            style: const TextStyle(
                              color: AppColors.primaryLight,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 4),
                          Text(module.responsibility, style: _bodyStyle),
                          const SizedBox(height: 5),
                          Text(
                            '${module.files.length} observed file(s) · ${module.files.take(5).join(', ')}${module.files.length > 5 ? ', …' : ''}',
                            style: const TextStyle(
                              color: AppColors.textMuted,
                              fontSize: 10,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
              const SizedBox(height: 8),
              _heading('Component relationship diagram'),
              const SizedBox(height: 9),
              _ArchitectureDiagram(
                modules: architecture.modules,
                connections: architecture.connections,
              ),
              const SizedBox(height: 14),
              _heading('Main entry points'),
              const SizedBox(height: 5),
              if (architecture.entryPoints.isEmpty)
                Text(
                  'No conventional application entry point was identified in the returned tree.',
                  style: _bodyStyle,
                )
              else
                ...architecture.entryPoints.map(
                  (path) => _bullet(path, monospace: true),
                ),
              const SizedBox(height: 14),
              _heading('Configurations and dependencies'),
              const SizedBox(height: 5),
              if (architecture.configurationFiles.isEmpty &&
                  technologies.isEmpty)
                Text(
                  'No recognized configuration manifests or technologies were detected.',
                  style: _bodyStyle,
                )
              else ...[
                ...architecture.configurationFiles.map(
                  (path) => _bullet(path, monospace: true),
                ),
                ...technologies.map(
                  (technology) => _bullet('Detected technology: $technology'),
                ),
                if (architecture.declaredDependencies.isNotEmpty) ...[
                  _factHeading('Declared package dependencies'),
                  ...architecture.declaredDependencies
                      .take(40)
                      .map(
                        (dependency) => _bullet(dependency, monospace: true),
                      ),
                  if (architecture.declaredDependencies.length > 40)
                    Text(
                      '${architecture.declaredDependencies.length - 40} more declared dependencies omitted from this view.',
                      style: const TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 10,
                      ),
                    ),
                ],
              ],
              const SizedBox(height: 14),
              _heading('Observed data flow and external connections'),
              const SizedBox(height: 5),
              if (architecture.connections.isEmpty)
                Text(
                  'No cross-folder source reference was confirmed from the fetched files; relationship edges are intentionally omitted.',
                  style: _bodyStyle,
                )
              else
                ...architecture.connections.map(
                  (edge) =>
                      _bullet('${edge.from} → ${edge.to} (${edge.evidence})'),
                ),
              const SizedBox(height: 14),
              _heading('Architectural observations'),
              const SizedBox(height: 5),
              Text(
                'Folder roles are described from names and file paths, not runtime behavior. '
                'No improvement is asserted without supporting repository evidence.',
                style: _bodyStyle,
              ),
              if (architecture.sourceFetched < architecture.fileCount)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    'Coverage limitation: ${architecture.fileCount - architecture.sourceFetched} repository entries were not fetched as source; relationships and runtime flow may be incomplete.',
                    style: const TextStyle(
                      color: AppColors.warning,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }
}

class _ArchitectureDiagram extends StatelessWidget {
  final List<ArchitectureModule> modules;
  final List<ArchitectureConnection> connections;

  const _ArchitectureDiagram({
    required this.modules,
    required this.connections,
  });

  @override
  Widget build(BuildContext context) {
    if (modules.isEmpty) {
      return _empty('No components are available to diagram.');
    }
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(
        color: AppColors.background,
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.border),
      ),
      child: Column(
        children: [
          Wrap(
            alignment: WrapAlignment.center,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 10,
            children: [
              for (final module in modules)
                Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 11,
                    vertical: 9,
                  ),
                  decoration: BoxDecoration(
                    color: AppColors.primary.withValues(alpha: 0.14),
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: AppColors.primary.withValues(alpha: 0.3),
                    ),
                  ),
                  child: Text(
                    module.name,
                    style: const TextStyle(
                      color: AppColors.primaryLight,
                      fontSize: 11,
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 10),
          Text(
            connections.isEmpty
                ? 'Nodes represent observed top-level folders; no directed edges were verified.'
                : 'Verified source import references:',
            textAlign: TextAlign.center,
            style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
          if (connections.isNotEmpty) ...[
            const SizedBox(height: 6),
            ...connections.map(
              (connection) => Text(
                '${connection.from} → ${connection.to}',
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: AppColors.textSecondary,
                  fontFamily: 'monospace',
                  fontSize: 10,
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class AiExplanationPanel extends StatefulWidget {
  final GitHubRepositoryData repository;
  final String path;
  final String source;
  final Map<String, dynamic> contextData;
  final String feature;
  final String title;
  final int lineStart;
  final String? symbolName;
  final bool fullContext;
  final AiRepositoryApiService? apiService;

  const AiExplanationPanel({
    super.key,
    required this.repository,
    required this.path,
    required this.source,
    required this.contextData,
    required this.feature,
    required this.title,
    this.lineStart = 1,
    this.symbolName,
    this.fullContext = false,
    this.apiService,
  });

  @override
  State<AiExplanationPanel> createState() => _AiExplanationPanelState();
}

class _AiExplanationPanelState extends State<AiExplanationPanel> {
  static final Map<String, Map<String, dynamic>> _cache = {};
  late final AiRepositoryApiService _api;
  Map<String, dynamic>? _result;
  String? _error;
  bool _loading = false;

  String get _cacheKey =>
      '${widget.repository.fullName}@${widget.repository.defaultBranch}:'
      '${widget.feature}:${widget.path}:${widget.lineStart}:'
      '${widget.source.hashCode}:${jsonEncode(widget.contextData).hashCode}';

  @override
  void initState() {
    super.initState();
    _api = widget.apiService ?? AiRepositoryApiService();
    _result = _cache[_cacheKey];
  }

  @override
  void didUpdateWidget(covariant AiExplanationPanel oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.path != widget.path ||
        oldWidget.source != widget.source ||
        oldWidget.feature != widget.feature ||
        oldWidget.repository.fullName != widget.repository.fullName) {
      _result = _cache[_cacheKey];
      _error = null;
    }
  }

  @override
  void dispose() {
    _api.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final isArchitecture = widget.feature == 'architecture';
    final isFallback = _result?['provider'] == 'Deterministic Analysis';
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: AppColors.primary.withValues(alpha: 0.06),
        borderRadius: BorderRadius.circular(9),
        border: Border.all(color: AppColors.primary.withValues(alpha: 0.22)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(
                Icons.auto_awesome,
                color: AppColors.primaryLight,
                size: 16,
              ),
              const SizedBox(width: 7),
              Expanded(child: _factHeading(widget.title)),
              if (_result == null || _error != null)
                TextButton.icon(
                  onPressed: _loading ? null : _generate,
                  icon: _loading
                      ? const SizedBox(
                          width: 13,
                          height: 13,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(
                          _error == null ? Icons.play_arrow : Icons.refresh,
                          size: 15,
                        ),
                  label: Text(
                    _loading
                        ? 'Generating'
                        : _error == null
                        ? 'Generate'
                        : 'Retry',
                  ),
                )
              else
                const Text(
                  'Cached',
                  style: TextStyle(color: AppColors.textMuted, fontSize: 10),
                ),
            ],
          ),
          Text(
            isFallback
                ? 'Deterministic fallback; no LLM generated this content.'
                : 'AI-generated interpretation; verify against the cited repository source.',
            style: TextStyle(color: AppColors.textMuted, fontSize: 10),
          ),
          if (_error != null) ...[
            const SizedBox(height: 8),
            Text(
              _error!,
              style: const TextStyle(color: AppColors.danger, fontSize: 11),
            ),
          ],
          if (_result != null) ...[
            const SizedBox(height: 10),
            if (isArchitecture)
              _displayAiArchitecture(_result!)
            else
              _displayAiFileDocumentation(_result!),
          ],
        ],
      ),
    );
  }

  Widget _displayAiFileDocumentation(Map<String, dynamic> result) {
    final purpose = result['purpose'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (purpose is String && purpose.isNotEmpty) ...[
          Text(purpose, style: _bodyStyle),
          const SizedBox(height: 7),
        ],
        for (final section in const [
          ('Responsibilities', 'responsibilities'),
          ('Important logic', 'important_logic'),
          ('Connections', 'connections'),
          ('Potential improvements', 'improvement_suggestions'),
        ])
          if (result[section.$2] is List &&
              (result[section.$2] as List).isNotEmpty) ...[
            _factHeading(section.$1),
            const SizedBox(height: 4),
            ...(result[section.$2] as List).whereType<String>().map(
              (item) => _bullet(item),
            ),
            const SizedBox(height: 6),
          ],
      ],
    );
  }

  Widget _displayAiArchitecture(Map<String, dynamic> result) {
    final detected = result['detected_architecture'];
    final folders = result['folders'];
    final improvements = result['potential_improvements'];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (detected is String && detected.isNotEmpty) ...[
          Text(detected, style: _bodyStyle),
          const SizedBox(height: 8),
        ],
        if (folders is List)
          ...folders.whereType<Map>().map(
            (folder) => _bullet(
              '${folder['path']}: ${folder['responsibility']} '
              '(${folder['evidence_status'] ?? 'status not provided'}; evidence: ${folder['evidence'] ?? 'not supplied'})',
            ),
          ),
        if (improvements is List && improvements.isNotEmpty) ...[
          const SizedBox(height: 6),
          _factHeading('Evidence-based potential improvements'),
          ...improvements.whereType<Map>().map(
            (item) => _bullet(
              '${item['title']}: ${item['explanation']} '
              'Evidence: ${(item['evidence'] is List) ? (item['evidence'] as List).join(', ') : ''}',
            ),
          ),
        ],
      ],
    );
  }

  Future<void> _generate() async {
    if (_loading || _cache.containsKey(_cacheKey)) {
      setState(() => _result = _cache[_cacheKey]);
      return;
    }
    if (!widget.fullContext && !_isSafeSourcePath(widget.path)) {
      setState(
        () => _error = 'AI explanation is disabled for sensitive or unsupported file paths.',
      );
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final context = Map<String, dynamic>.from(widget.contextData);
      if (!widget.fullContext) {
        context
          ..clear()
          ..addAll({
            'repository': {
              'name': widget.repository.name,
              'full_name': widget.repository.fullName,
              'url': widget.repository.htmlUrl,
              'description': widget.repository.description,
              'stars': widget.repository.stars,
              'forks': widget.repository.forks,
            },
            'detected_technologies':
                (widget.contextData['detected_technologies'] is List)
                ? (widget.contextData['detected_technologies'] as List)
                      .take(20)
                      .toList()
                : const [],
            'file_paths': [widget.path],
            'analysis_findings': const [],
            'technical_debt_findings': const [],
            'architecture_insights': const [],
            'source_context': const [],
            'configuration_context': const [],
          });
        final redacted = DocumentationAnalysisService.redactSourceForAi(
          widget.source,
        );
        final safeText = redacted.substring(
          0,
          redacted.length > 1500 ? 1500 : redacted.length,
        );
        context['source_context'] = [
          {
            'file_path': widget.path,
            'line_start': widget.lineStart,
            'snippet': safeText,
          },
        ];
        context['configuration_context'] = const [];
      }
      if (widget.symbolName != null) {
        context['analysis_findings'] = [
          {
            'title': 'Selected symbol: ${widget.symbolName}',
            'description':
                'Explain only this selected symbol and supplied source.',
            'file_path': widget.path,
            'line_number': widget.lineStart,
            'severity': 'info',
          },
        ];
      }
      final response = await _api.generate(widget.feature, context);
      if (!mounted) return;
      final isFallback = response['provider'] == 'Deterministic Analysis';
      if (!isFallback) {
        _cache[_cacheKey] = response;
        if (_cache.length > 80) _cache.remove(_cache.keys.first);
      }
      setState(() {
        _result = response;
        _error = isFallback
            ? response['fallback_message']?.toString()
            : null;
      });
    } on RepositoryApiException catch (error) {
      if (mounted) setState(() => _error = error.message);
    } catch (error) {
      if (mounted) {
        setState(() => _error = 'AI explanation unavailable: $error');
      }
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  bool _isSafeSourcePath(String path) {
    final normalized = path.toLowerCase().replaceAll('\\', '/');
    return !normalized.startsWith('/') &&
        !normalized
            .split('/')
            .any(
              (part) =>
                  part == '..' ||
                  part.startsWith('.env') ||
                  RegExp(
                    r'(?:^|[._-])(?:secret|credentials?|private|tokens?)(?:[._-]|$)',
                  ).hasMatch(part),
            ) &&
        !normalized.endsWith('.pem') &&
        !normalized.endsWith('.key') &&
        const {
          '.py',
          '.dart',
          '.js',
          '.jsx',
          '.mjs',
          '.cjs',
          '.ts',
          '.tsx',
          '.java',
          '.kt',
          '.kts',
          '.go',
          '.rs',
          '.php',
          '.rb',
          '.cs',
          '.swift',
          '.c',
          '.cc',
          '.cpp',
          '.h',
          '.hpp',
          '.sh',
          '.sql',
          '.html',
          '.htm',
          '.css',
          '.scss',
          '.sass',
          '.vue',
          '.svelte',
        }.any(normalized.endsWith);
  }
}

class _MutableFileNode {
  final String name;
  final String path;
  bool isFolder;
  int? size;
  final Map<String, _MutableFileNode> children = {};

  _MutableFileNode({
    required this.name,
    required this.path,
    required this.isFolder,
    required this.size,
  });
}

class _FileNode {
  final String name;
  final String path;
  final bool isFolder;
  final int? size;
  final List<_FileNode> children;

  const _FileNode({
    required this.name,
    required this.path,
    required this.isFolder,
    required this.size,
    required this.children,
  });
}

InputDecoration _inputDecoration(String hint) => InputDecoration(
  hintText: hint,
  hintStyle: const TextStyle(color: AppColors.textMuted, fontSize: 12),
  filled: true,
  fillColor: AppColors.surfaceInput,
  contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 11),
  border: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: AppColors.border),
  ),
  enabledBorder: OutlineInputBorder(
    borderRadius: BorderRadius.circular(9),
    borderSide: const BorderSide(color: AppColors.border),
  ),
);

Widget _panel({required Widget child}) => Container(
  width: double.infinity,
  padding: const EdgeInsets.all(15),
  decoration: BoxDecoration(
    color: AppColors.surface,
    borderRadius: BorderRadius.circular(12),
    border: Border.all(color: AppColors.border),
  ),
  child: child,
);

Widget _empty(String message) => Padding(
  padding: const EdgeInsets.symmetric(vertical: 22),
  child: Center(
    child: Text(
      message,
      textAlign: TextAlign.center,
      style: const TextStyle(
        color: AppColors.textSecondary,
        fontSize: 12,
        height: 1.55,
      ),
    ),
  ),
);

Widget _heading(String value) => Text(
  value,
  style: const TextStyle(
    color: AppColors.textPrimary,
    fontSize: 15,
    fontWeight: FontWeight.w700,
  ),
);

Widget _factHeading(String value) => Text(
  value,
  style: const TextStyle(
    color: AppColors.textPrimary,
    fontSize: 12,
    fontWeight: FontWeight.w700,
  ),
);

const TextStyle _bodyStyle = TextStyle(
  color: AppColors.textSecondary,
  fontSize: 11,
  height: 1.5,
);

Widget _bullet(String text, {bool monospace = false}) => Padding(
  padding: const EdgeInsets.only(bottom: 4),
  child: Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      const Text(
        '•  ',
        style: TextStyle(color: AppColors.primaryLight, fontSize: 11),
      ),
      Expanded(
        child: SelectableText(
          text,
          style: TextStyle(
            color: AppColors.textSecondary,
            fontFamily: monospace ? 'monospace' : null,
            fontSize: 10,
            height: 1.45,
          ),
        ),
      ),
    ],
  ),
);

Widget _filterDropdown({
  required String value,
  required List<String> values,
  required ValueChanged<String> onChanged,
}) => Container(
  constraints: const BoxConstraints(maxWidth: 250),
  padding: const EdgeInsets.symmetric(horizontal: 10),
  decoration: BoxDecoration(
    color: AppColors.surfaceInput,
    border: Border.all(color: AppColors.border),
    borderRadius: BorderRadius.circular(8),
  ),
  child: DropdownButton<String>(
    value: values.contains(value) ? value : values.first,
    isExpanded: true,
    underline: const SizedBox.shrink(),
    dropdownColor: AppColors.surface,
    style: const TextStyle(color: AppColors.textSecondary, fontSize: 11),
    items: values
        .map(
          (item) => DropdownMenuItem(
            value: item,
            child: Text(item, overflow: TextOverflow.ellipsis),
          ),
        )
        .toList(),
    onChanged: (selected) {
      if (selected != null) onChanged(selected);
    },
  ),
);

Widget _methodBadge(String method) {
  final color = switch (method.toUpperCase()) {
    'GET' => AppColors.success,
    'POST' => AppColors.primaryLight,
    'PUT' || 'PATCH' => AppColors.warning,
    'DELETE' => AppColors.danger,
    _ => AppColors.textMuted,
  };
  return Container(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
    decoration: BoxDecoration(
      color: color.withValues(alpha: 0.12),
      borderRadius: BorderRadius.circular(5),
    ),
    child: Text(
      method.toUpperCase(),
      style: TextStyle(color: color, fontSize: 9, fontWeight: FontWeight.w700),
    ),
  );
}

Future<void> _copyText(
  BuildContext context,
  String text,
  String message,
) async {
  await Clipboard.setData(ClipboardData(text: text));
  if (!context.mounted) return;
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(message)));
}
