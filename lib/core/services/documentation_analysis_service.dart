import 'dart:convert';

import 'code_analysis_service.dart';
import 'github_service.dart';

class DocumentationSymbol {
  final String name;
  final String kind;
  final String filePath;
  final int startLine;
  final int endLine;
  final String signature;
  final String source;
  final String? parentClass;

  const DocumentationSymbol({
    required this.name,
    required this.kind,
    required this.filePath,
    required this.startLine,
    required this.endLine,
    required this.signature,
    required this.source,
    this.parentClass,
  });
}

class ApiEndpointDocumentation {
  final String method;
  final String route;
  final String handler;
  final String filePath;
  final int line;
  final String evidence;
  final String certainty;
  final String? handlerFilePath;
  final int? handlerLine;
  final List<String> parameters;
  final String? requestEvidence;
  final String? responseEvidence;
  final String? authenticationEvidence;

  const ApiEndpointDocumentation({
    required this.method,
    required this.route,
    required this.handler,
    required this.filePath,
    required this.line,
    required this.evidence,
    required this.certainty,
    this.handlerFilePath,
    this.handlerLine,
    this.parameters = const [],
    this.requestEvidence,
    this.responseEvidence,
    this.authenticationEvidence,
  });
}

class ArchitectureModule {
  final String name;
  final String path;
  final List<String> files;
  final String responsibility;

  const ArchitectureModule({
    required this.name,
    required this.path,
    required this.files,
    required this.responsibility,
  });
}

class ArchitectureConnection {
  final String from;
  final String to;
  final String evidence;

  const ArchitectureConnection({
    required this.from,
    required this.to,
    required this.evidence,
  });
}

class DocumentationAnalysisService {
  static const Set<String> _supportedExtensions = {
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
  };

  static String redactSourceForAi(String source) {
    var result = source.replaceAll(
      RegExp(
        r'-----BEGIN [^-]*PRIVATE KEY-----[\s\S]*?(?:-----END [^-]*PRIVATE KEY-----|$)',
      ),
      '[redacted private key]',
    );
    result = result.replaceAll(
      RegExp(
        r'''(\b(?:api[_-]?key|client[_-]?secret|password|passwd|(?:access|auth|refresh)?[_-]?token|private[_-]?key)\b\s*[:=]\s*)(['"])[^'"]{4,}\2''',
        caseSensitive: false,
      ),
      r'$1[redacted]',
    );
    result = result.replaceAll(
      RegExp(r'\bBearer\s+[A-Za-z0-9._~+/=-]{12,}', caseSensitive: false),
      'Bearer [redacted]',
    );
    result = result.replaceAll(
      RegExp(
        r'\b(?:gh[pousr]_[A-Za-z0-9]{20,}|AIza[0-9A-Za-z_-]{35}|AKIA[0-9A-Z]{16})\b',
      ),
      '[redacted token]',
    );
    return result;
  }

  static String buildDeterministicReadme(Map<String, dynamic> context) {
    final repository = context['repository'];
    final repositoryData = repository is Map
        ? Map<String, dynamic>.from(repository)
        : const <String, dynamic>{};
    final name = repositoryData['name'] is String
        ? repositoryData['name'] as String
        : 'Repository';
    final description =
        repositoryData['description'] is String &&
            (repositoryData['description'] as String).trim().isNotEmpty
        ? (repositoryData['description'] as String).trim()
        : 'Repository overview generated from observed GitHub metadata and file paths.';
    final paths = context['file_paths'] is List
        ? (context['file_paths'] as List).whereType<String>().toList()
        : <String>[];
    final technologies = context['detected_technologies'] is List
        ? (context['detected_technologies'] as List)
              .whereType<Map>()
              .map((item) => item['name'])
              .whereType<String>()
              .toSet()
              .toList()
        : <String>[];
    final folders =
        paths
            .where((path) => path.contains('/'))
            .map((path) => '${path.split('/').first}/')
            .toSet()
            .toList()
          ..sort();
    final licenses = paths.where(
      (path) => RegExp(
        r'^(?:license|licence)(?:\.(?:md|txt|rst))?$',
        caseSensitive: false,
      ).hasMatch(path.split('/').last),
    );
    return [
      '# $name',
      '',
      description,
      '',
      '## Detected technologies',
      '',
      ...(technologies.isEmpty
          ? ['No technologies were verified from the available configuration.']
          : technologies.map((technology) => '- $technology')),
      '',
      '## Observed project structure',
      '',
      ...(folders.isEmpty
          ? ['No nested project folders were returned.']
          : folders.map(
              (folder) => '- `$folder` — observed repository files.',
            )),
      '',
      '## Installation',
      '',
      'Setup commands were not generated because installation scripts were not verified.',
      '',
      '## Usage',
      '',
      'Requires user input; usage was not verified.',
      '',
      '## Contributing',
      '',
      'Requires user input; contribution guidance was not verified.',
      '',
      '## License',
      '',
      licenses.isEmpty
          ? 'Requires user input; no license file was identified in the available file paths.'
          : 'License file detected at `${licenses.first}`; license terms were not inspected.',
    ].join('\n');
  }

  List<DocumentationSymbol> extractSymbols(Map<String, String> sourceFiles) {
    final symbols = <DocumentationSymbol>[];
    for (final entry in sourceFiles.entries) {
      final extension = _extension(entry.key);
      if (!_supportedExtensions.contains(extension)) continue;
      final lines = entry.value.split('\n');
      symbols.addAll(
        extension == '.py' || extension == '.rb'
            ? _extractIndentationSymbols(entry.key, lines, extension)
            : _extractBraceSymbols(entry.key, lines, extension),
      );
    }
    symbols.sort((a, b) {
      final pathOrder = a.filePath.compareTo(b.filePath);
      if (pathOrder != 0) return pathOrder;
      return a.startLine.compareTo(b.startLine);
    });
    return symbols;
  }

  List<DocumentationSymbol> _extractIndentationSymbols(
    String path,
    List<String> lines,
    String extension,
  ) {
    final symbols = <DocumentationSymbol>[];
    DocumentationSymbol? currentClass;
    for (var index = 0; index < lines.length; index++) {
      final line = lines[index];
      final trimmed = line.trimLeft();
      if (trimmed.isEmpty || trimmed.startsWith('#')) continue;
      final indent = line.length - trimmed.length;
      final classMatch = RegExp(
        extension == '.py'
            ? r'^(?:async\s+)?class\s+([A-Za-z_]\w*)\s*(?:\(([^)]*)\))?\s*:'
            : r'^class\s+([A-Za-z_]\w*)',
      ).firstMatch(trimmed);
      if (classMatch != null) {
        final end = _indentBlockEnd(lines, index, indent);
        currentClass = DocumentationSymbol(
          name: classMatch.group(1)!,
          kind: 'Class',
          filePath: path,
          startLine: index + 1,
          endLine: end,
          signature: trimmed,
          source: lines.sublist(index, end).join('\n'),
        );
        symbols.add(currentClass);
        continue;
      }

      final functionMatch = RegExp(
        extension == '.py'
            ? r'^(?:async\s+)?def\s+([A-Za-z_]\w*)\s*\((.*)\)\s*(?:->\s*([^:]+))?:'
            : r'^def\s+([A-Za-z_]\w*)\s*(?:\((.*)\))?',
      ).firstMatch(trimmed);
      if (functionMatch == null) {
        if (indent == 0) currentClass = null;
        continue;
      }
      final name = functionMatch.group(1)!;
      final isMethod = currentClass != null && indent > 0;
      final end = _indentBlockEnd(lines, index, indent);
      symbols.add(
        DocumentationSymbol(
          name: name,
          kind: isMethod ? 'Method' : 'Function',
          filePath: path,
          startLine: index + 1,
          endLine: end,
          signature: _formatSignature(
            name,
            functionMatch.group(2) ?? '',
            functionMatch.group(3),
          ),
          source: lines.sublist(index, end).join('\n'),
          parentClass: isMethod ? currentClass.name : null,
        ),
      );
    }
    return symbols;
  }

  int _indentBlockEnd(List<String> lines, int start, int indentation) {
    var lastContent = start;
    for (var index = start + 1; index < lines.length; index++) {
      final line = lines[index];
      if (line.trim().isEmpty) continue;
      if (line.length - line.trimLeft().length <= indentation) {
        break;
      }
      lastContent = index;
    }
    return lastContent + 1;
  }

  List<DocumentationSymbol> _extractBraceSymbols(
    String path,
    List<String> lines,
    String extension,
  ) {
    final symbols = <DocumentationSymbol>[];
    final classPattern = switch (extension) {
      '.rs' => RegExp(r'\b(?:struct|enum|trait)\s+([A-Za-z_]\w*)'),
      '.go' => RegExp(r'\btype\s+([A-Za-z_]\w*)\s+struct\b'),
      _ => RegExp(
        r'\b(?:class|interface|enum|struct|trait|record)\s+([A-Za-z_$][\w$]*)',
      ),
    };
    final functionPattern = switch (extension) {
      '.rs' => RegExp(
        r'\b(?:pub\s+)?(?:async\s+)?fn\s+([A-Za-z_]\w*)\s*\(([^)]*)\)\s*(?:->\s*([^{]+))?',
      ),
      '.go' => RegExp(
        r'\bfunc\s+(?:\(([^)]*)\)\s*)?([A-Za-z_]\w*)\s*\(([^)]*)\)\s*([^{]*)',
      ),
      '.php' => RegExp(
        r'\bfunction\s+([A-Za-z_]\w*)\s*\(([^)]*)\)\s*(?::\s*([^{]+))?',
      ),
      _ => RegExp(
        r'^\s*(?:(?:export|default|public|private|protected|static|abstract|async|override|final|suspend|internal|open|virtual|func|external|late|Future(?:<[^>]+>)?|[A-Z]\w*(?:<[^>]+>)?|void|var|const|let|final|String|int|bool|double|dynamic|List<[^>]+>|Map<[^>]+>)\s+)+([A-Za-z_$][\w$]*)\s*\(([^)]*)\)\s*(?::\s*([^={]+))?\s*(?:async\s*)?(?:\{|=>|;)',
      ),
    };
    DocumentationSymbol? currentClass;
    var classDepth = 0;
    var depth = 0;

    for (var index = 0; index < lines.length; index++) {
      final raw = lines[index];
      final code = _stripLineComment(raw, extension).trim();
      if (code.isEmpty) continue;

      final classMatch = classPattern.firstMatch(code);
      if (classMatch != null) {
        final end = _braceBlockEnd(lines, index, extension);
        currentClass = DocumentationSymbol(
          name: classMatch.group(1)!,
          kind: 'Class',
          filePath: path,
          startLine: index + 1,
          endLine: end,
          signature: code,
          source: lines.sublist(index, end).join('\n'),
        );
        symbols.add(currentClass);
        classDepth = depth + _braceDelta(code);
      } else {
        final functionMatch =
            functionPattern.firstMatch(code) ??
            _javascriptFunctionMatch(code, extension);
        if (functionMatch != null) {
          final isGo = extension == '.go';
          final isArrowFunction = code.contains('=>');
          final name = isGo ? functionMatch.group(2)! : functionMatch.group(1)!;
          final parameters = isGo
              ? functionMatch.group(3) ?? ''
              : isArrowFunction
              ? _matchGroup(functionMatch, 2) ??
                    _matchGroup(functionMatch, 3) ??
                    ''
              : _matchGroup(functionMatch, 2) ?? '';
          final returnType =
              (isGo
                      ? _matchGroup(functionMatch, 4)
                      : isArrowFunction
                      ? _matchGroup(functionMatch, 4)
                      : _matchGroup(functionMatch, 3))
                  ?.trim();
          final receiverClass = isGo
              ? RegExp(r'\*?([A-Za-z_]\w*)')
                    .allMatches(functionMatch.group(1) ?? '')
                    .lastOrNull
                    ?.group(1)
              : null;
          final end = _braceBlockEnd(lines, index, extension);
          final insideClass =
              receiverClass != null ||
              (currentClass != null && depth >= classDepth);
          symbols.add(
            DocumentationSymbol(
              name: name,
              kind: insideClass ? 'Method' : 'Function',
              filePath: path,
              startLine: index + 1,
              endLine: end,
              signature: _formatSignature(name, parameters, returnType),
              source: lines.sublist(index, end).join('\n'),
              parentClass:
                  receiverClass ?? (insideClass ? currentClass?.name : null),
            ),
          );
        }
      }

      depth += _braceDelta(code);
      if (currentClass != null && depth < classDepth) currentClass = null;
    }
    return symbols;
  }

  String? _matchGroup(RegExpMatch match, int index) =>
      index <= match.groupCount ? match.group(index) : null;

  RegExpMatch? _javascriptFunctionMatch(String code, String extension) {
    if (!{'.js', '.jsx', '.mjs', '.cjs', '.ts', '.tsx'}.contains(extension)) {
      return null;
    }
    return RegExp(
          r'^\s*(?:(?:export|default|async)\s+)*function\s*\*?\s*([A-Za-z_$][\w$]*)\s*\(([^)]*)\)\s*(?::\s*([^={]+))?',
        ).firstMatch(code) ??
        RegExp(
          r'^\s*(?:(?:export|default)\s+)*(?:const|let|var)\s+([A-Za-z_$][\w$]*)\s*=\s*(?:async\s*)?(?:\(([^)]*)\)|([A-Za-z_$][\w$]*))\s*(?::\s*([^=]+))?\s*=>',
        ).firstMatch(code);
  }

  int _braceBlockEnd(List<String> lines, int start, String extension) {
    var depth = 0;
    var sawBody = false;
    for (var index = start; index < lines.length; index++) {
      final line = _stripLineComment(lines[index], extension);
      for (final character in line.runes) {
        if (character == 123) {
          depth++;
          sawBody = true;
        } else if (character == 125) {
          depth--;
          if (sawBody && depth <= 0) return index + 1;
        }
      }
      if (sawBody && depth <= 0) return index + 1;
      if (!sawBody && index > start && line.trim().endsWith(';')) {
        return index + 1;
      }
    }
    return lines.length;
  }

  int _braceDelta(String line) {
    final code = line.replaceAll(RegExp(r'''(["']).*?\1'''), '');
    return '{'.allMatches(code).length - '}'.allMatches(code).length;
  }

  String _stripLineComment(String line, String extension) {
    if (extension == '.py' || extension == '.rb') {
      return line.split('#').first;
    }
    if (extension == '.rs' ||
        extension == '.go' ||
        extension == '.java' ||
        extension == '.kt' ||
        extension == '.kts' ||
        extension == '.cs' ||
        extension == '.dart' ||
        extension == '.js' ||
        extension == '.jsx' ||
        extension == '.mjs' ||
        extension == '.cjs' ||
        extension == '.ts' ||
        extension == '.tsx' ||
        extension == '.php') {
      return line.split('//').first;
    }
    return line;
  }

  String _formatSignature(String name, String parameters, String? returnType) {
    final result = '$name(${parameters.trim()})';
    return returnType == null || returnType.isEmpty
        ? result
        : '$result → ${returnType.trim()}';
  }

  List<ApiEndpointDocumentation> extractApiEndpoints(
    Map<String, String> sourceFiles,
  ) {
    final endpoints = <ApiEndpointDocumentation>[];
    final djangoRoutes =
        <({String route, String handler, int line, String filePath})>[];
    for (final entry in sourceFiles.entries) {
      final lines = entry.value.split('\n');
      final extension = _extension(entry.key);
      final isPython = extension == '.py';
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        if (isPython) {
          final route = RegExp(
            r'''(?:path|re_path)\(\s*r?["']([^"']+)["']\s*,\s*([A-Za-z_][\w.]*)''',
          ).firstMatch(line);
          if (route != null && route.group(2) != 'include') {
            djangoRoutes.add((
              route: route.group(1)!,
              handler: route.group(2)!,
              line: index + 1,
              filePath: entry.key,
            ));
          }
          final fastApi = RegExp(
            r'''@(?:\w+\.)?(get|post|put|patch|delete|options|head)\(\s*["']([^"']+)["']''',
            caseSensitive: false,
          ).firstMatch(line);
          if (fastApi != null) {
            final handler = _followingHandler(lines, index, 'def');
            final details = _inspectHandler(sourceFiles, handler);
            endpoints.add(
              _endpoint(
                fastApi.group(1)!.toUpperCase(),
                fastApi.group(2)!,
                handler,
                entry.key,
                index + 1,
                line,
                'Confirmed route declaration',
                details: details,
              ),
            );
          }
        }

        if (!isPython || !line.contains(RegExp(r'^\s*(?:path|re_path)\('))) {
          final express = RegExp(
            r'''\b(?:app|router)\.(get|post|put|patch|delete|options|head|all)\(\s*["'`]([^"'`]+)["'`]\s*,\s*(?:([A-Za-z_$][\w$]*)\s*(?:[,)]|$)|(?:async\s*)?\([^)]*\)\s*=>)''',
            caseSensitive: false,
          ).firstMatch(line);
          if (express != null) {
            final handler = express.group(3) ?? 'Express route handler';
            final details = _inspectHandler(sourceFiles, handler);
            endpoints.add(
              _endpoint(
                express.group(1)!.toUpperCase(),
                express.group(2)!,
                handler,
                entry.key,
                index + 1,
                line,
                'Confirmed route declaration',
                details: details,
              ),
            );
          }
        }
      }
    }

    for (final route in djangoRoutes) {
      final target = sourceFiles.entries.firstWhere(
        (entry) => entry.value.contains(route.handler),
        orElse: () => const MapEntry('', ''),
      );
      final handlerLines = target.value.split('\n');
      final handlerIndex = handlerLines.indexWhere(
        (line) => RegExp(
          '\\b(?:def|class)\\s+${RegExp.escape(route.handler.split('.').last)}\\b',
        ).hasMatch(line),
      );
      final methods = _djangoMethods(handlerLines, handlerIndex);
      final details = _inspectHandler(sourceFiles, route.handler);
      endpoints.add(
        _endpoint(
          methods.isEmpty ? 'View-defined' : methods.join(', '),
          route.route,
          route.handler,
          route.filePath,
          route.line,
          handlerIndex >= 0 ? handlerLines[handlerIndex].trim() : route.handler,
          methods.isEmpty
              ? 'Route confirmed; supported methods not statically identified'
              : 'Route and methods confirmed from source',
          details: details,
        ),
      );
    }

    endpoints.sort((a, b) {
      final routeOrder = a.route.compareTo(b.route);
      return routeOrder != 0 ? routeOrder : a.method.compareTo(b.method);
    });
    return endpoints;
  }

  ApiEndpointDocumentation _endpoint(
    String method,
    String route,
    String handler,
    String path,
    int line,
    String evidence,
    String certainty, {
    _HandlerDetails? details,
  }) => ApiEndpointDocumentation(
    method: method,
    route: route,
    handler: handler,
    filePath: path,
    line: line,
    evidence: evidence.trim(),
    certainty: certainty,
    handlerFilePath: details?.filePath,
    handlerLine: details?.line,
    parameters: details?.parameters ?? const [],
    requestEvidence: details?.requestEvidence,
    responseEvidence: details?.responseEvidence,
    authenticationEvidence: details?.authenticationEvidence,
  );

  _HandlerDetails? _inspectHandler(
    Map<String, String> sourceFiles,
    String handler,
  ) {
    final name = handler.split('.').last;
    for (final entry in sourceFiles.entries) {
      final lines = entry.value.split('\n');
      final extension = _extension(entry.key);
      for (var index = 0; index < lines.length; index++) {
        final line = lines[index];
        final declaration = RegExp(
          '\\b(?:def|function|class)\\s+${RegExp.escape(name)}\\b[^\\n]*',
        ).firstMatch(line);
        final arrow = RegExp(
          '\\b(?:const|let|var)\\s+${RegExp.escape(name)}\\s*=\\s*(?:async\\s*)?\\(([^)]*)\\)',
        ).firstMatch(line);
        if (declaration == null && arrow == null) continue;

        final declarationText = declaration?.group(0) ?? line;
        final parameterMatch = RegExp(r'\(([^)]*)\)')
            .firstMatch(declarationText);
        final parameters = declarationText.trimLeft().startsWith('class ')
            ? const <String>[]
            : parameterMatch
                      ?.group(1)
                      ?.split(',')
                      .map((item) => item.trim())
                      .where((item) => item.isNotEmpty)
                      .toList() ??
                  arrow
                      ?.group(1)
                      ?.split(',')
                      .map((item) => item.trim())
                      .where((item) => item.isNotEmpty)
                      .toList() ??
                  const <String>[];
        final end = extension == '.py' || extension == '.rb'
            ? _indentBlockEnd(
                lines,
                index,
                line.length - line.trimLeft().length,
              )
            : _braceBlockEnd(lines, index, extension);
        final body = lines.sublist(index, end).join('\n');
        String? firstEvidence(RegExp pattern) {
          for (final bodyLine in body.split('\n')) {
            if (pattern.hasMatch(bodyLine)) return bodyLine.trim();
          }
          return null;
        }

        final responseEvidence = firstEvidence(
          RegExp(
            r'\b(?:Response|JsonResponse|jsonify)\s*\(|\b(?:res|response)\.(?:json|send)\s*\(',
          ),
        );
        final returnType = RegExp(r'\)\s*(?:->|:)\s*([^:{=]+)')
            .firstMatch(declarationText)
            ?.group(1)
            ?.trim();
        final authenticationEvidence =
            firstEvidence(
              RegExp(
                r'\b(?:IsAuthenticated|permission_classes|login_required|requireAuth|authMiddleware)\b',
              ),
            ) ??
            lines
                .skip((index - 5).clamp(0, index))
                .take(index - (index - 5).clamp(0, index))
                .map((item) => item.trim())
                .firstWhere(
                  (item) => RegExp(
                    r'\b(?:IsAuthenticated|permission_classes|login_required|requireAuth|authMiddleware)\b',
                  ).hasMatch(item),
                  orElse: () => '',
                );
        return _HandlerDetails(
          filePath: entry.key,
          line: index + 1,
          parameters: parameters,
          requestEvidence: firstEvidence(
            RegExp(
              r'\b(?:request|req)\.(?:data|body|json|query_params|query|params|GET|POST|args)\b',
            ),
          ),
          responseEvidence:
              responseEvidence ??
              (returnType == null || returnType.isEmpty
                  ? null
                  : 'Return type annotation: $returnType'),
          authenticationEvidence: authenticationEvidence.isEmpty
              ? null
              : authenticationEvidence,
        );
      }
    }
    return null;
  }

  String _followingHandler(List<String> lines, int index, String keyword) {
    for (var i = index + 1; i < lines.length && i <= index + 3; i++) {
      final match = RegExp('\\b$keyword\\s+([A-Za-z_]\\w*)')
          .firstMatch(lines[i]);
      if (match != null) return match.group(1)!;
    }
    return 'Handler declaration not found in fetched source';
  }

  List<String> _djangoMethods(List<String> lines, int handlerIndex) {
    if (handlerIndex < 0) return const [];
    final before = lines
        .skip((handlerIndex - 4).clamp(0, handlerIndex))
        .take(4);
    for (final line in before) {
      final match = RegExp(r'@api_view\(\s*\[([^\]]+)\]\s*\)').firstMatch(line);
      if (match != null) {
        return RegExp(r'''["']([A-Za-z]+)["']''')
            .allMatches(match.group(1)!)
            .map((item) => item.group(1)!.toUpperCase())
            .toList();
      }
    }
    final classEnd = _indentBlockEnd(
      lines,
      handlerIndex,
      lines[handlerIndex].length - lines[handlerIndex].trimLeft().length,
    );
    return lines
        .skip(handlerIndex)
        .take(classEnd - handlerIndex)
        .map(
          (line) =>
              RegExp(r'def\s+(get|post|put|patch|delete|head|options)\s*\(')
                  .firstMatch(line)
                  ?.group(1)
                  ?.toUpperCase(),
        )
        .whereType<String>()
        .toSet()
        .toList();
  }

  FileDocumentationFacts explainFile(
    String path,
    String source,
    Map<String, String> allSources,
  ) {
    final lines = source.split('\n');
    final symbols = extractSymbols({path: source});
    final imports = lines
        .where(
          (line) => RegExp(
            r'^\s*(?:import\s+|from\s+\S+\s+import\s+|#include\s+|require\s*\(|use\s+)',
          ).hasMatch(line),
        )
        .map((line) => line.trim())
        .toSet()
        .toList();
    final related = <String>{};
    for (final imported in imports) {
      for (final candidate in allSources.keys) {
        final basename = candidate.split('/').last.split('.').first;
        if (basename.length > 2 &&
            RegExp(
              '\\b${RegExp.escape(basename)}\\b',
              caseSensitive: false,
            ).hasMatch(imported)) {
          related.add(candidate);
        }
      }
    }
    final codeIssues = CodeAnalysisService()
        .analyze({path: source})
        .issues
        .where(
          (issue) =>
              issue.title == 'TODO comment' || issue.title == 'FIXME comment',
        );
    final issues = codeIssues
        .map(
          (issue) =>
              'Line ${issue.lineNumber}: ${lines[issue.lineNumber - 1].trim()}',
        )
        .toList();
    final purpose = symbols.isEmpty
        ? 'No supported class or function declarations were extracted. Review the source below for its responsibilities.'
        : 'Contains ${symbols.where((s) => s.kind == 'Class').length} class(es) and ${symbols.where((s) => s.kind != 'Class').length} function or method declaration(s).';
    return FileDocumentationFacts(
      purpose: purpose,
      responsibilities: symbols
          .take(12)
          .map((symbol) => '${symbol.kind}: ${symbol.name}')
          .toList(),
      imports: imports.take(30).toList(),
      relatedFiles: related.toList()..sort(),
      issues: issues,
      lineCount: lines.length,
      symbols: symbols,
    );
  }

  ArchitectureDocumentation analyzeArchitecture(
    GitHubRepositoryData repository,
    List<String> detectedTechnologies,
  ) {
    final filePaths = repository.files
        .where((file) => !file.isFolder)
        .map((file) => file.path)
        .toList();
    final grouped = <String, List<String>>{};
    for (final path in filePaths) {
      final parts = path.split('/');
      final modulePath = parts.length > 1 ? '${parts.first}/' : 'Root';
      grouped.putIfAbsent(modulePath, () => []).add(path);
    }
    final modules = grouped.entries.map((entry) {
      final path = entry.key;
      final name = path == 'Root' ? 'Repository root' : path;
      return ArchitectureModule(
        name: name,
        path: path,
        files: entry.value,
        responsibility: _moduleResponsibility(path, entry.value),
      );
    }).toList()..sort((a, b) => a.path.compareTo(b.path));
    final declaredDependencies = extractDeclaredDependencies(
      repository.configurationFiles,
    );

    final entryPoints = filePaths.where((path) {
      final basename = path.split('/').last.toLowerCase();
      return const {
        'main.dart',
        'main.py',
        'main.js',
        'main.ts',
        'index.js',
        'index.ts',
        'index.tsx',
        'app.js',
        'app.ts',
        'manage.py',
        'wsgi.py',
        'asgi.py',
        'server.js',
        'server.ts',
      }.contains(basename);
    }).toList();
    final connections = <ArchitectureConnection>[];
    for (final sourceEntry in repository.sourceFiles.entries) {
      final from = _moduleOf(sourceEntry.key);
      final imports = sourceEntry.value
          .split('\n')
          .where(
            (line) => RegExp(
              r'^\s*(?:import\s+|from\s+\S+\s+import\s+|require\s*\(|use\s+)',
            ).hasMatch(line),
          )
          .join('\n')
          .toLowerCase();
      for (final target in repository.sourceFiles.keys) {
        if (sourceEntry.key == target) continue;
        final basename = target.split('/').last.split('.').first;
        if (basename.length < 3) continue;
        if (RegExp(
              '\\b${RegExp.escape(basename)}\\b',
              caseSensitive: false,
            ).hasMatch(imports) &&
            _moduleOf(target) != from) {
          connections.add(
            ArchitectureConnection(
              from: from,
              to: _moduleOf(target),
              evidence: '${sourceEntry.key} refers to $basename',
            ),
          );
        }
      }
    }
    final uniqueConnections = <String, ArchitectureConnection>{};
    for (final edge in connections) {
      uniqueConnections['${edge.from}|${edge.to}'] = edge;
    }
    return ArchitectureDocumentation(
      modules: modules,
      entryPoints: entryPoints,
      connections: uniqueConnections.values.take(24).toList(),
      configurationFiles: repository.configurationFiles.keys.toList()..sort(),
      detectedTechnologies: detectedTechnologies,
      declaredDependencies: declaredDependencies,
      fileCount: filePaths.length,
      sourceFetched: repository.sourceFiles.length,
    );
  }

  List<String> extractDeclaredDependencies(
    Map<String, String> configurationFiles,
  ) {
    final dependencies = <String>{};
    for (final entry in configurationFiles.entries) {
      final basename = entry.key.split('/').last.toLowerCase();
      if (basename == 'package.json') {
        try {
          final parsed = jsonDecode(entry.value);
          if (parsed is Map) {
            for (final section in const [
              'dependencies',
              'devDependencies',
              'peerDependencies',
              'optionalDependencies',
            ]) {
              final items = parsed[section];
              if (items is Map) {
                dependencies.addAll(
                  items.keys.map((name) => '$name (${entry.key})'),
                );
              }
            }
          }
        } on FormatException {
          continue;
        }
      } else if (basename == 'pubspec.yaml') {
        var inDependencies = false;
        for (final line in entry.value.split('\n')) {
          if (RegExp(r'^(?:dependencies|dev_dependencies):\s*$')
              .hasMatch(line.trim())) {
            inDependencies = true;
            continue;
          }
          if (inDependencies &&
              line.isNotEmpty &&
              !line.startsWith(' ') &&
              !line.startsWith('\t')) {
            inDependencies = false;
          }
          final dependency = inDependencies
              ? RegExp(r'^\s{2}([A-Za-z0-9_-]+):').firstMatch(line)
              : null;
          if (dependency != null) {
            dependencies.add('${dependency.group(1)} (${entry.key})');
          }
        }
      } else if (basename == 'requirements.txt') {
        for (final line in entry.value.split('\n')) {
          final dependency = RegExp(
            r'^\s*([A-Za-z0-9][A-Za-z0-9._-]*)\s*(?:[<>=!~;]|$)',
          ).firstMatch(line);
          if (dependency != null && !line.trimLeft().startsWith('#')) {
            dependencies.add('${dependency.group(1)} (${entry.key})');
          }
        }
      }
    }
    return dependencies.toList()..sort();
  }

  String _moduleResponsibility(String path, List<String> files) {
    final name = path.toLowerCase();
    if (name.contains('test')) {
      return 'Tests and test support files (based on folder name).';
    }
    if (name.contains('service')) {
      return 'Service-layer files (based on folder name).';
    }
    if (name.contains('model')) {
      return 'Model or data-type files (based on folder name).';
    }
    if (name.contains('api') ||
        name.contains('route') ||
        name.contains('view')) {
      return 'API, route, or view files (based on folder name).';
    }
    if (name.contains('config')) {
      return 'Configuration and environment setup files.';
    }
    if (name == 'root') return 'Top-level project files and manifests.';
    return 'Observed repository files grouped under $path; responsibility is not explicitly documented.';
  }

  String _moduleOf(String path) {
    final parts = path.split('/');
    return parts.length > 1 ? '${parts.first}/' : 'Root';
  }

  String _extension(String path) {
    final name = path.split('/').last;
    final dot = name.lastIndexOf('.');
    return dot < 0 ? '' : name.substring(dot).toLowerCase();
  }
}

class FileDocumentationFacts {
  final String purpose;
  final List<String> responsibilities;
  final List<String> imports;
  final List<String> relatedFiles;
  final List<String> issues;
  final int lineCount;
  final List<DocumentationSymbol> symbols;

  const FileDocumentationFacts({
    required this.purpose,
    required this.responsibilities,
    required this.imports,
    required this.relatedFiles,
    required this.issues,
    required this.lineCount,
    required this.symbols,
  });
}

class ArchitectureDocumentation {
  final List<ArchitectureModule> modules;
  final List<String> entryPoints;
  final List<ArchitectureConnection> connections;
  final List<String> configurationFiles;
  final List<String> detectedTechnologies;
  final List<String> declaredDependencies;
  final int fileCount;
  final int sourceFetched;

  const ArchitectureDocumentation({
    required this.modules,
    required this.entryPoints,
    required this.connections,
    required this.configurationFiles,
    required this.detectedTechnologies,
    required this.declaredDependencies,
    required this.fileCount,
    required this.sourceFetched,
  });

  String get overview =>
      'Repository contains $fileCount files in the fetched tree, '
      '$sourceFetched source files fetched for analysis, and '
      '${modules.length} observed top-level modules.';
}

class _HandlerDetails {
  final String filePath;
  final int line;
  final List<String> parameters;
  final String? requestEvidence;
  final String? responseEvidence;
  final String? authenticationEvidence;

  const _HandlerDetails({
    required this.filePath,
    required this.line,
    required this.parameters,
    required this.requestEvidence,
    required this.responseEvidence,
    required this.authenticationEvidence,
  });
}
