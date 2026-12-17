import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class GitHubRepositoryData {
  final String name;
  final String fullName;
  final String description;
  final String htmlUrl;
  final int stars;
  final int forks;
  final int watchers;
  final int openIssues;
  final String? language;
  final String defaultBranch;
  final DateTime? createdAt;
  final DateTime? updatedAt;
  final List<GitHubFileEntry> files;
  final bool treeTruncated;

  // Actual contents of supported configuration files.
  final Map<String, String> configurationFiles;

  // Actual source code fetched from the repository.
  // Key = repository-relative file path, value = source code.
  final Map<String, String> sourceFiles;

  const GitHubRepositoryData({
    required this.name,
    required this.fullName,
    required this.description,
    required this.htmlUrl,
    required this.stars,
    required this.forks,
    required this.watchers,
    required this.openIssues,
    required this.language,
    required this.defaultBranch,
    required this.createdAt,
    required this.updatedAt,
    required this.files,
    required this.treeTruncated,
    this.configurationFiles = const {},
    this.sourceFiles = const {},
  });
}

class GitHubFileEntry {
  final String path;
  final String type;
  final int? size;

  const GitHubFileEntry({required this.path, required this.type, this.size});

  String get name => path.split('/').last;

  bool get isFolder => type == 'tree';
}

class GitHubApiException implements Exception {
  final String message;
  final int? statusCode;

  const GitHubApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class GitHubService {
  static const String _baseUrl = 'https://api.github.com';

  static const Duration _requestTimeout = Duration(seconds: 90);

  // Fetch at most 20 source files per repository.
  static const int _maxSourceFiles = 20;

  // Inspect a small number of nested Flutter/Dart package manifests.
  static const int _maxNestedPubspecFiles = 5;

  // Keep interactive previews safe without limiting the repository file tree.
  static const int maxSourceFileSize = 1024 * 1024;

  final http.Client _client;
  final Map<String, Future<String?>> _fileRequests =
      <String, Future<String?>>{};
  final Map<String, String> _fileCache = <String, String>{};

  GitHubService({http.Client? client}) : _client = client ?? http.Client();

  static const Map<String, String> _headers = {
    'Accept': 'application/vnd.github+json',
    'X-GitHub-Api-Version': '2022-11-28',
  };

  static const List<String> _supportedConfigFiles = [
    'package.json',
    'pubspec.yaml',
    'requirements.txt',
    'pyproject.toml',
    'pipfile',
    'pom.xml',
    'build.gradle',
    'build.gradle.kts',
    'cargo.toml',
    'go.mod',
    'composer.json',
    'firebase.json',
    'tailwind.config.js',
    'tailwind.config.ts',
    'vite.config.js',
    'vite.config.ts',
    'next.config.js',
    'next.config.ts',
    'next.config.mjs',
    'angular.json',
    'dockerfile',
  ];

  static const Set<String> _sourceExtensions = {
    '.dart',
    '.py',
    '.js',
    '.jsx',
    '.ts',
    '.tsx',
    '.java',
    '.kt',
    '.kts',
    '.swift',
    '.go',
    '.rs',
    '.php',
    '.html',
    '.css',
    '.scss',
    '.sass',
    '.sql',
    '.cs',
    '.cpp',
    '.c',
    '.h',
    '.hpp',
    '.rb',
    '.vue',
    '.svelte',
    '.sh',
  };

  static const Set<String> _textExtensions = {
    '.json',
    '.yaml',
    '.yml',
    '.xml',
    '.md',
    '.markdown',
    '.txt',
    '.csv',
    '.toml',
    '.ini',
    '.conf',
    '.properties',
    '.gradle',
    '.dockerfile',
  };

  static const Set<String> _excludedDirectories = {
    'node_modules',
    'vendor',
    'build',
    'dist',
    '.git',
    '.dart_tool',
    '.next',
    'coverage',
    'generated',
    'pods',
  };

  static bool isSourceFilePreviewable(GitHubFileEntry file) {
    if (file.isFolder || file.size == null || file.size! > maxSourceFileSize) {
      return false;
    }

    final lowerPath = file.path.toLowerCase();
    final fileName = lowerPath.split('/').last;
    if (!_sourceExtensions.any(lowerPath.endsWith)) return false;
    if (lowerPath.split('/').any(_excludedDirectories.contains)) return false;
    if (fileName.endsWith('.min.js') ||
        fileName.endsWith('.min.css') ||
        fileName.endsWith('.g.dart') ||
        fileName.endsWith('.freezed.dart')) {
      return false;
    }
    return true;
  }

  Future<GitHubRepositoryData> fetchRepository(String repositoryUrl) async {
    try {
      final repository = _parseRepositoryUrl(repositoryUrl);

      final owner = repository['owner']!;
      final repo = repository['repo']!;

      // STAGE 1: Fetch repository metadata.
      final metadataUri = Uri.parse(
        '$_baseUrl/repos/'
        '${Uri.encodeComponent(owner)}/'
        '${Uri.encodeComponent(repo)}',
      );

      final metadata = await _getJson(
        metadataUri,
        requestName: 'Repository metadata request',
      );

      final defaultBranch = metadata['default_branch'] as String? ?? '';

      if (defaultBranch.isEmpty) {
        throw const GitHubApiException(
          'Could not determine the repository default branch.',
        );
      }

      // STAGE 2: Fetch the recursive repository file tree.
      final treeUri = Uri.parse(
        '$_baseUrl/repos/'
        '${Uri.encodeComponent(owner)}/'
        '${Uri.encodeComponent(repo)}/'
        'git/trees/${Uri.encodeComponent(defaultBranch)}?recursive=1',
      );

      final treeData = await _getJson(
        treeUri,
        requestName: 'Repository file tree request',
      );

      final rawEntries = treeData['tree'] as List<dynamic>? ?? [];

      final files = <GitHubFileEntry>[];

      for (final item in rawEntries) {
        if (item is! Map<String, dynamic>) continue;

        final path = item['path'] as String?;
        final type = item['type'] as String?;

        if (path == null || type == null) continue;

        files.add(
          GitHubFileEntry(
            path: path,
            type: type,
            size: (item['size'] as num?)?.toInt(),
          ),
        );
      }

      // STAGE 3: Fetch actual configuration file contents.
      final configurationFiles = await _fetchConfigurationFiles(
        owner: owner,
        repo: repo,
        branch: defaultBranch,
        files: files,
      );

      // STAGE 4: Fetch a limited set of actual source code files.
      final sourceFiles = await _fetchSourceFiles(
        owner: owner,
        repo: repo,
        branch: defaultBranch,
        files: files,
      );

      return GitHubRepositoryData(
        name: metadata['name'] as String? ?? repo,
        fullName: metadata['full_name'] as String? ?? '$owner/$repo',
        description: metadata['description'] as String? ?? '',
        htmlUrl: metadata['html_url'] as String? ?? repositoryUrl,
        stars: (metadata['stargazers_count'] as num?)?.toInt() ?? 0,
        forks: (metadata['forks_count'] as num?)?.toInt() ?? 0,
        watchers:
            (metadata['subscribers_count'] as num?)?.toInt() ??
            (metadata['watchers_count'] as num?)?.toInt() ??
            0,
        openIssues: (metadata['open_issues_count'] as num?)?.toInt() ?? 0,
        language: metadata['language'] as String?,
        defaultBranch: defaultBranch,
        createdAt: DateTime.tryParse(metadata['created_at'] as String? ?? ''),
        updatedAt: DateTime.tryParse(metadata['updated_at'] as String? ?? ''),
        files: files,
        treeTruncated: treeData['truncated'] as bool? ?? false,
        configurationFiles: configurationFiles,
        sourceFiles: sourceFiles,
      );
    } on GitHubApiException {
      rethrow;
    } on TimeoutException {
      throw const GitHubApiException(
        'GitHub request timed out. Please try again.',
      );
    } on http.ClientException {
      throw const GitHubApiException(
        'Network error while connecting to GitHub. '
        'Check your internet connection.',
      );
    } on FormatException {
      throw const GitHubApiException('GitHub returned an unexpected response.');
    } catch (_) {
      throw const GitHubApiException(
        'Something went wrong while fetching this repository.',
      );
    }
  }

  // ------------------------------------------------------------
  // CONFIGURATION FILE FETCHING
  // ------------------------------------------------------------

  Future<Map<String, String>> _fetchConfigurationFiles({
    required String owner,
    required String repo,
    required String branch,
    required List<GitHubFileEntry> files,
  }) async {
    final availablePaths = files
        .where((file) => !file.isFolder)
        .map((file) => file.path)
        .toSet();

    final pathsToFetch = <String>{
      ..._supportedConfigFiles.where(availablePaths.contains),
      ...availablePaths
          .where(
            (path) =>
                path.toLowerCase().endsWith('/pubspec.yaml') &&
                path.toLowerCase() != 'pubspec.yaml',
          )
          .take(_maxNestedPubspecFiles),
    }.toList();

    final results = await Future.wait(
      pathsToFetch.map(
        (path) => _fetchSingleFile(
          owner: owner,
          repo: repo,
          path: path,
          branch: branch,
        ),
      ),
    );

    final configurationFiles = <String, String>{};

    for (var i = 0; i < pathsToFetch.length; i++) {
      final content = results[i];

      if (content != null && content.isNotEmpty) {
        configurationFiles[pathsToFetch[i]] = content;
      }
    }

    return configurationFiles;
  }

  // ------------------------------------------------------------
  // SOURCE CODE FETCHING
  // ------------------------------------------------------------

  Future<Map<String, String>> _fetchSourceFiles({
    required String owner,
    required String repo,
    required String branch,
    required List<GitHubFileEntry> files,
  }) async {
    final candidates = files.where(isSourceFilePreviewable).toList();

    // Keep requests bounded to avoid excessive API usage.
    final selectedFiles = candidates.take(_maxSourceFiles).toList();

    final results = await Future.wait(
      selectedFiles.map(
        (file) => _fetchSingleFile(
          owner: owner,
          repo: repo,
          path: file.path,
          branch: branch,
        ),
      ),
    );

    final sourceFiles = <String, String>{};

    for (var i = 0; i < selectedFiles.length; i++) {
      final content = results[i];

      if (content != null) {
        sourceFiles[selectedFiles[i].path] = content;
      }
    }

    return sourceFiles;
  }

  Future<String?> fetchSourceFile(
    GitHubRepositoryData repository,
    String path,
  ) async {
    if (repository.sourceFiles.containsKey(path)) {
      return repository.sourceFiles[path];
    }
    if (repository.configurationFiles.containsKey(path)) {
      return repository.configurationFiles[path];
    }

    GitHubFileEntry? file;
    for (final entry in repository.files) {
      if (entry.path == path) {
        file = entry;
        break;
      }
    }
    if (file == null) {
      throw const GitHubApiException('File not found in the repository tree.');
    }
    if (file.isFolder) {
      throw const GitHubApiException('Folders do not have source contents.');
    }
    if (file.size != null && file.size! > maxSourceFileSize) {
      throw GitHubApiException(
        'This file is too large to preview safely '
        '(limit: ${_formatBytes(maxSourceFileSize)}).',
      );
    }
    if (!isTextFilePreviewable(file)) {
      throw GitHubApiException(
        'This ${_fileExtension(file.path)} file is not a text source file.',
      );
    }

    final repositoryParts = repository.fullName.split('/');
    if (repositoryParts.length != 2) {
      throw const GitHubApiException(
        'The repository owner or name is invalid.',
      );
    }

    final cacheKey =
        '${repositoryParts[0]}/${repositoryParts[1]}/'
        '${repository.defaultBranch}/$path';
    final cached = _fileCache[cacheKey];
    if (cached != null) return cached;
    final pending = _fileRequests[cacheKey];
    if (pending != null) return pending;

    final request = _fetchSingleFile(
      owner: repositoryParts[0],
      repo: repositoryParts[1],
      path: file.path,
      branch: repository.defaultBranch,
      throwOnError: true,
    ).then((value) {
      if (value != null) _fileCache[cacheKey] = value;
      return value;
    }).whenComplete(() {
      _fileRequests.remove(cacheKey);
    });
    _fileRequests[cacheKey] = request;
    return request;
  }

  Future<String?> fetchFileContent({
    required GitHubRepositoryData repository,
    required String path,
  }) =>
      fetchSourceFile(repository, path);

  static bool isTextFilePreviewable(GitHubFileEntry file) {
    if (file.isFolder || file.size == null) return false;
    if (file.size != null && file.size! > maxSourceFileSize) return false;
    final lower = file.path.toLowerCase();
    return _sourceExtensions.any(lower.endsWith) ||
        _textExtensions.any(lower.endsWith) ||
        lower.endsWith('dockerfile') ||
        lower.endsWith('.env') ||
        lower.endsWith('.gitignore') ||
        lower.endsWith('.gitattributes');
  }

  static String languageForPath(String path) {
    final ext = _fileExtension(path).toLowerCase();
    const languages = <String, String>{
      'dart': 'Dart',
      'py': 'Python',
      'js': 'JavaScript',
      'jsx': 'JavaScript',
      'ts': 'TypeScript',
      'tsx': 'TypeScript',
      'java': 'Java',
      'c': 'C',
      'cpp': 'C++',
      'h': 'C/C++ Header',
      'hpp': 'C++ Header',
      'html': 'HTML',
      'css': 'CSS',
      'scss': 'SCSS',
      'sass': 'Sass',
      'json': 'JSON',
      'yaml': 'YAML',
      'yml': 'YAML',
      'xml': 'XML',
      'md': 'Markdown',
      'markdown': 'Markdown',
      'sql': 'SQL',
      'sh': 'Shell',
      'bash': 'Shell',
      'kt': 'Kotlin',
      'kts': 'Kotlin',
      'swift': 'Swift',
      'go': 'Go',
      'rs': 'Rust',
      'php': 'PHP',
      'rb': 'Ruby',
      'cs': 'C#',
      'vue': 'Vue',
      'svelte': 'Svelte',
      'txt': 'Text',
      'toml': 'TOML',
      'gradle': 'Gradle',
    };
    return languages[ext] ?? (ext.isEmpty ? 'Text' : ext.toUpperCase());
  }

  static String _fileExtension(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot + 1);
  }

  static String _formatBytes(int bytes) {
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(0)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(1)} MB';
  }

  // ------------------------------------------------------------
  // SHARED FILE CONTENT FETCHING
  // ------------------------------------------------------------

  Future<String?> _fetchSingleFile({
    required String owner,
    required String repo,
    required String path,
    required String branch,
    bool throwOnError = false,
  }) async {
    try {
      final encodedPath = path.split('/').map(Uri.encodeComponent).join('/');

      final uri = Uri.parse(
        '$_baseUrl/repos/'
        '${Uri.encodeComponent(owner)}/'
        '${Uri.encodeComponent(repo)}/'
        'contents/$encodedPath?ref=${Uri.encodeComponent(branch)}',
      );

      final data = await _getJson(uri, requestName: '$path request');

      final content = data['content'] as String?;
      final encoding = data['encoding'] as String?;

      if (content == null || encoding != 'base64') {
        return null;
      }

      final cleanedContent = content.replaceAll(RegExp(r'\s'), '');

      return utf8.decode(base64.decode(cleanedContent), allowMalformed: true);
    } on GitHubApiException catch (error) {
      if (throwOnError ||
          error.statusCode == 401 ||
          error.statusCode == 403 ||
          error.statusCode == 429 ||
          error.statusCode == 404) {
        rethrow;
      }

      // One unavailable file must not fail the whole repository.
      return null;
    } catch (_) {
      // One unavailable file must not fail the whole repository.
      return null;
    }
  }

  // ------------------------------------------------------------
  // HTTP AND REPOSITORY UTILITIES
  // ------------------------------------------------------------

  Future<Map<String, dynamic>> _getJson(
    Uri uri, {
    required String requestName,
  }) async {
    try {
      final response = await _client
          .get(uri, headers: _headers)
          .timeout(_requestTimeout);

      _checkResponse(response);

      final decoded = jsonDecode(response.body);

      if (decoded is! Map<String, dynamic>) {
        throw const GitHubApiException('GitHub returned invalid data.');
      }

      return decoded;
    } on TimeoutException {
      throw GitHubApiException(
        '$requestName timed out after '
        '${_requestTimeout.inSeconds} seconds.',
      );
    }
  }

  Map<String, String> _parseRepositoryUrl(String value) {
    final uri = Uri.tryParse(value.trim());

    if (uri == null ||
        (uri.scheme != 'https' && uri.scheme != 'http') ||
        (uri.host != 'github.com' && uri.host != 'www.github.com') ||
        uri.userInfo.isNotEmpty) {
      throw const GitHubApiException(
        'Please enter a valid GitHub repository URL.',
      );
    }

    final segments = uri.pathSegments
        .where((segment) => segment.isNotEmpty)
        .toList();

    if (segments.length != 2) {
      throw const GitHubApiException(
        'Please enter the main repository URL, '
        'including its owner and repository name.',
      );
    }

    final owner = segments[0];
    var repo = segments[1];

    if (repo.endsWith('.git')) {
      repo = repo.substring(0, repo.length - 4);
    }

    if (owner.isEmpty || repo.isEmpty) {
      throw const GitHubApiException(
        'The GitHub repository URL is incomplete.',
      );
    }

    return {'owner': owner, 'repo': repo};
  }

  void _checkResponse(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) {
      return;
    }

    if (response.statusCode == 404) {
      throw const GitHubApiException(
        'Repository not found. Check the URL '
        'and make sure it is public.',
        statusCode: 404,
      );
    }

    if (response.statusCode == 403) {
      throw const GitHubApiException(
        'GitHub API rate limit reached or access denied. '
        'Please try again later.',
        statusCode: 403,
      );
    }
    if (response.statusCode == 429) {
      throw const GitHubApiException(
        'GitHub API rate limit reached. Please try again later.',
        statusCode: 429,
      );
    }

    if (response.statusCode == 401) {
      throw const GitHubApiException(
        'GitHub could not authorize this request.',
        statusCode: 401,
      );
    }

    throw GitHubApiException(
      'GitHub request failed (${response.statusCode}).',
      statusCode: response.statusCode,
    );
  }

  void dispose() {
    _client.close();
  }
}
