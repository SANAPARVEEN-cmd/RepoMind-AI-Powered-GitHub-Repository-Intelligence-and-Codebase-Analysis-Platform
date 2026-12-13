import 'package:flutter/material.dart';

import '../../../core/constants/app_colors.dart';
import '../../../core/services/github_service.dart';

class RepositoryStructureTab extends StatefulWidget {
  final String repositoryName;
  final List<GitHubFileEntry> files;
  final bool treeTruncated;

  const RepositoryStructureTab({
    super.key,
    required this.repositoryName,
    required this.files,
    this.treeTruncated = false,
  });

  @override
  State<RepositoryStructureTab> createState() => _RepositoryStructureTabState();
}

class _RepositoryStructureTabState extends State<RepositoryStructureTab> {
  final _searchController = TextEditingController();
  String _searchQuery = '';
  final Set<String> _expandedFolders = {};

  @override
  void initState() {
    super.initState();
    _expandInitialFolders();
  }

  @override
  void didUpdateWidget(covariant RepositoryStructureTab oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.files != widget.files) {
      _expandedFolders.clear();
      _expandInitialFolders();
    }
  }

  void _expandInitialFolders() {
    final roots = _buildTree();
    for (final root in roots.where((node) => node.isFolder)) {
      _expandedFolders.add(root.path);
      for (final child in root.children.where((node) => node.isFolder)) {
        _expandedFolders.add(child.path);
      }
    }
  }

  @override
  void dispose() {
    _searchController.dispose();
    super.dispose();
  }

  List<_Node> _buildTree() {
    final roots = <String, _MutableNode>{};

    for (final entry in widget.files) {
      final parts = entry.path.split('/').where((p) => p.isNotEmpty).toList();
      if (parts.isEmpty) continue;
      var map = roots;
      var path = '';

      for (var i = 0; i < parts.length; i++) {
        final part = parts[i];
        path = path.isEmpty ? part : '$path/$part';
        final last = i == parts.length - 1;
        final folder = !last || entry.isFolder;
        final node = map.putIfAbsent(
          part,
          () => _MutableNode(
            name: part,
            path: path,
            isFolder: folder,
            size: last ? entry.size : null,
          ),
        );
        if (last) {
          node.isFolder = entry.isFolder;
          node.size = entry.size;
        }
        map = node.children;
      }
    }

    List<_Node> freeze(Map<String, _MutableNode> map) {
      final result = map.values
          .map(
            (n) => _Node(
              name: n.name,
              path: n.path,
              isFolder: n.isFolder,
              size: n.size,
              children: freeze(n.children),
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

  int _fileCount(List<_Node> nodes) => nodes.fold(
    0,
    (sum, n) => sum + (n.isFolder ? _fileCount(n.children) : 1),
  );

  int _folderCount(List<_Node> nodes) => nodes.fold(
    0,
    (sum, n) => sum + (n.isFolder ? 1 + _folderCount(n.children) : 0),
  );

  bool _matches(_Node node) {
    if (_searchQuery.isEmpty) return true;
    final q = _searchQuery.toLowerCase();
    return node.name.toLowerCase().contains(q) ||
        node.path.toLowerCase().contains(q) ||
        (node.isFolder && node.children.any(_matches));
  }

  List<Widget> _treeWidgets(List<_Node> nodes, {int depth = 0}) {
    return nodes.where(_matches).expand((node) {
      final expanded =
          _searchQuery.isNotEmpty || _expandedFolders.contains(node.path);
      return <Widget>[
        _treeItem(node, depth, expanded),
        if (node.isFolder && expanded)
          ..._treeWidgets(node.children, depth: depth + 1),
      ];
    }).toList();
  }

  Widget _treeItem(_Node node, int depth, bool expanded) {
    return InkWell(
      onTap: () {
        if (!node.isFolder) {
          _showFileDetails(node);
          return;
        }
        setState(() {
          if (expanded) {
            _expandedFolders.remove(node.path);
          } else {
            _expandedFolders.add(node.path);
          }
        });
      },
      borderRadius: BorderRadius.circular(9),
      child: Padding(
        padding: EdgeInsets.only(
          left: 12 + depth * 20,
          right: 12,
          top: 11,
          bottom: 11,
        ),
        child: Row(
          children: [
            if (node.isFolder)
              Icon(
                expanded
                    ? Icons.keyboard_arrow_down_rounded
                    : Icons.keyboard_arrow_right_rounded,
                color: AppColors.textMuted,
                size: 19,
              )
            else
              const SizedBox(width: 19),
            const SizedBox(width: 5),
            Icon(
              node.isFolder
                  ? (expanded
                        ? Icons.folder_open_rounded
                        : Icons.folder_rounded)
                  : _fileIcon(node.name),
              color: node.isFolder
                  ? const Color(0xFFFBBF24)
                  : _fileColor(node.name),
              size: 19,
            ),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                node.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: node.isFolder
                      ? AppColors.textPrimary
                      : AppColors.textSecondary,
                  fontSize: 12,
                  fontWeight: node.isFolder ? FontWeight.w600 : FontWeight.w400,
                ),
              ),
            ),
            if (node.isFolder)
              Text(
                '${node.children.length}',
                style: const TextStyle(
                  color: AppColors.textMuted,
                  fontSize: 10,
                ),
              )
            else if (node.size != null)
              Text(
                _formatSize(node.size!),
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

  IconData _fileIcon(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    switch (ext) {
      case 'dart':
      case 'java':
      case 'kt':
      case 'swift':
      case 'go':
      case 'rs':
      case 'cpp':
      case 'c':
        return Icons.code_rounded;
      case 'js':
      case 'jsx':
      case 'ts':
      case 'tsx':
        return Icons.javascript_rounded;
      case 'py':
        return Icons.terminal_rounded;
      case 'json':
      case 'yaml':
      case 'yml':
      case 'xml':
        return Icons.data_object_rounded;
      case 'md':
      case 'txt':
        return Icons.description_outlined;
      case 'html':
        return Icons.language_rounded;
      case 'css':
      case 'scss':
        return Icons.palette_outlined;
      case 'png':
      case 'jpg':
      case 'jpeg':
      case 'gif':
      case 'svg':
        return Icons.image_outlined;
      default:
        return Icons.insert_drive_file_outlined;
    }
  }

  Color _fileColor(String name) {
    final ext = name.contains('.') ? name.split('.').last.toLowerCase() : '';
    switch (ext) {
      case 'dart':
        return AppColors.cyan;
      case 'js':
      case 'jsx':
      case 'ts':
      case 'tsx':
        return const Color(0xFFFBBF24);
      case 'py':
        return const Color(0xFF60A5FA);
      case 'md':
        return AppColors.success;
      case 'json':
      case 'yaml':
      case 'yml':
        return AppColors.primaryLight;
      default:
        return AppColors.textMuted;
    }
  }

  String _formatSize(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  void _showFileDetails(_Node node) {
    final ext = node.name.contains('.')
        ? node.name.split('.').last.toUpperCase()
        : 'FILE';
    showModalBottomSheet(
      context: context,
      backgroundColor: AppColors.surface,
      isScrollControlled: true,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(22)),
      ),
      builder: (context) => Padding(
        padding: const EdgeInsets.fromLTRB(22, 24, 22, 30),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  _fileIcon(node.name),
                  color: _fileColor(node.name),
                  size: 27,
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    node.name,
                    style: const TextStyle(
                      color: AppColors.textPrimary,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 22),
            _detailRow('File type', ext),
            const SizedBox(height: 13),
            _detailRow('Full path', node.path),
            if (node.size != null) ...[
              const SizedBox(height: 13),
              _detailRow('File size', _formatSize(node.size!)),
            ],
            const SizedBox(height: 20),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: AppColors.surfaceInput,
                borderRadius: BorderRadius.circular(10),
                border: Border.all(color: AppColors.border),
              ),
              child: const Row(
                children: [
                  Icon(
                    Icons.info_outline_rounded,
                    color: AppColors.cyan,
                    size: 17,
                  ),
                  SizedBox(width: 9),
                  Expanded(
                    child: Text(
                      'This file is listed from the live GitHub repository. '
                      'Source-code preview will be added later.',
                      style: TextStyle(
                        color: AppColors.textSecondary,
                        fontSize: 11,
                        height: 1.5,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _detailRow(String label, String value) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      SizedBox(
        width: 85,
        child: Text(
          label,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 11),
        ),
      ),
      Expanded(
        child: Text(
          value,
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 11),
        ),
      ),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final tree = _buildTree();
    final files = _fileCount(tree);
    final folders = _folderCount(tree);

    return ListView(
      padding: const EdgeInsets.all(18),
      children: [
        const Text(
          'Repository Structure',
          style: TextStyle(
            color: AppColors.textPrimary,
            fontSize: 21,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          widget.repositoryName,
          style: const TextStyle(color: AppColors.textSecondary, fontSize: 12),
        ),
        const SizedBox(height: 20),
        Row(
          children: [
            Expanded(
              child: _Stat(
                icon: Icons.insert_drive_file_outlined,
                value: '$files',
                label: 'Files',
                color: AppColors.cyan,
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(
                icon: Icons.folder_outlined,
                value: '$folders',
                label: 'Folders',
                color: const Color(0xFFFBBF24),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: _Stat(
                icon: Icons.account_tree_outlined,
                value: '${tree.length}',
                label: 'Root items',
                color: AppColors.primaryLight,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        TextField(
          controller: _searchController,
          onChanged: (v) => setState(() => _searchQuery = v.trim()),
          style: const TextStyle(color: AppColors.textPrimary, fontSize: 13),
          decoration: InputDecoration(
            hintText: 'Search folders and files...',
            prefixIcon: const Icon(Icons.search_rounded),
            suffixIcon: _searchQuery.isEmpty
                ? null
                : IconButton(
                    onPressed: () {
                      _searchController.clear();
                      setState(() => _searchQuery = '');
                    },
                    icon: const Icon(Icons.close_rounded),
                  ),
          ),
        ),
        const SizedBox(height: 18),
        Row(
          mainAxisAlignment: MainAxisAlignment.spaceBetween,
          children: [
            const Text(
              'File Explorer',
              style: TextStyle(
                color: AppColors.textPrimary,
                fontSize: 15,
                fontWeight: FontWeight.w700,
              ),
            ),
            TextButton.icon(
              onPressed: () => setState(() {
                _expandedFolders
                  ..clear()
                  ..addAll(tree.where((n) => n.isFolder).map((n) => n.path));
              }),
              icon: const Icon(Icons.unfold_more_rounded, size: 16),
              label: const Text('Expand roots', style: TextStyle(fontSize: 11)),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Container(
          decoration: BoxDecoration(
            color: AppColors.surface,
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: AppColors.border),
          ),
          padding: const EdgeInsets.symmetric(vertical: 8),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(15, 8, 15, 12),
                child: Row(
                  children: [
                    const Icon(
                      Icons.folder_copy_outlined,
                      color: AppColors.primaryLight,
                      size: 17,
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        widget.repositoryName,
                        style: const TextStyle(
                          color: AppColors.textPrimary,
                          fontSize: 12,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ),
                    const Text(
                      'LIVE GITHUB DATA',
                      style: TextStyle(
                        color: AppColors.success,
                        fontSize: 9,
                        letterSpacing: 1,
                      ),
                    ),
                  ],
                ),
              ),
              const Divider(color: AppColors.border, height: 1),
              const SizedBox(height: 6),
              if (widget.files.isEmpty)
                const Padding(
                  padding: EdgeInsets.all(24),
                  child: Text(
                    'No files were returned for this repository.',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: AppColors.textMuted, fontSize: 12),
                  ),
                )
              else ...[
                ..._treeWidgets(tree),
                if (tree.where(_matches).isEmpty)
                  const Padding(
                    padding: EdgeInsets.all(24),
                    child: Text(
                      'No matching files or folders found.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppColors.textMuted,
                        fontSize: 12,
                      ),
                    ),
                  ),
              ],
            ],
          ),
        ),
        if (widget.treeTruncated) ...[
          const SizedBox(height: 14),
          Container(
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(
              color: AppColors.warning.withValues(alpha: 0.10),
              borderRadius: BorderRadius.circular(10),
              border: Border.all(
                color: AppColors.warning.withValues(alpha: 0.35),
              ),
            ),
            child: const Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Icon(
                  Icons.warning_amber_rounded,
                  color: AppColors.warning,
                  size: 18,
                ),
                SizedBox(width: 9),
                Expanded(
                  child: Text(
                    'GitHub truncated this repository tree because it is very '
                    'large. The displayed file list may be incomplete.',
                    style: TextStyle(
                      color: AppColors.textSecondary,
                      fontSize: 11,
                      height: 1.5,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ],
        const SizedBox(height: 20),
      ],
    );
  }
}

class _MutableNode {
  final String name;
  final String path;
  bool isFolder;
  int? size;
  final Map<String, _MutableNode> children = {};
  _MutableNode({
    required this.name,
    required this.path,
    required this.isFolder,
    this.size,
  });
}

class _Node {
  final String name;
  final String path;
  final bool isFolder;
  final int? size;
  final List<_Node> children;
  const _Node({
    required this.name,
    required this.path,
    required this.isFolder,
    required this.children,
    this.size,
  });
}

class _Stat extends StatelessWidget {
  final IconData icon;
  final String value;
  final String label;
  final Color color;
  const _Stat({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 14),
    decoration: BoxDecoration(
      color: AppColors.surface,
      borderRadius: BorderRadius.circular(13),
      border: Border.all(color: AppColors.border),
    ),
    child: Column(
      children: [
        Icon(icon, color: color, size: 19),
        const SizedBox(height: 8),
        Text(
          value,
          style: const TextStyle(
            color: AppColors.textPrimary,
            fontSize: 19,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 3),
        Text(
          label,
          style: const TextStyle(color: AppColors.textMuted, fontSize: 10),
        ),
      ],
    ),
  );
}
