import 'package:flutter_test/flutter_test.dart';
import 'package:repomind/core/services/documentation_analysis_service.dart';
import 'package:repomind/core/services/github_service.dart';

void main() {
  final service = DocumentationAnalysisService();

  test(
    'extracts Python classes, methods, parameters, return types and ranges',
    () {
      const source = '''
class Registry:
    def get(self, identifier: int) -> str:
        return str(identifier)

def main():
    return Registry()
''';

      final symbols = service.extractSymbols({'backend/registry.py': source});

      expect(symbols.map((symbol) => symbol.name), ['Registry', 'get', 'main']);
      expect(symbols[1].kind, 'Method');
      expect(symbols[1].parentClass, 'Registry');
      expect(symbols[1].signature, 'get(self, identifier: int) → str');
      expect(symbols[1].startLine, 2);
      expect(symbols[1].endLine, 3);
      expect(symbols[2].startLine, 5);
    },
  );

  test('extracts typed TypeScript functions and class methods', () {
    const source = '''
export class Catalog {
  async load(id: string): Promise<Item> {
    return this.fetch(id);
  }
}
export const parse = (raw: string): Item => ({ value: raw });
''';

    final symbols = service.extractSymbols({'src/catalog.ts': source});

    expect(symbols.map((symbol) => symbol.name), ['Catalog', 'load', 'parse']);
    expect(symbols[1].kind, 'Method');
    expect(symbols[1].signature, 'load(id: string) → Promise<Item>');
    expect(symbols[2].signature, 'parse(raw: string) → Item');
  });

  test('associates Go receiver methods with their struct type', () {
    const source = '''
type Registry struct {
    entries map[string]string
}

func (r *Registry) Get(id string) string {
    return r.entries[id]
}
''';

    final symbols = service.extractSymbols({'backend/registry.go': source});

    expect(symbols.map((symbol) => symbol.name), ['Registry', 'Get']);
    expect(symbols.last.kind, 'Method');
    expect(symbols.last.parentClass, 'Registry');
    expect(symbols.last.signature, 'Get(id string) → string');
  });

  test(
    'detects routes and methods from Django, FastAPI, and Express evidence',
    () {
      final endpoints = service.extractApiEndpoints({
        'backend/urls.py': '''
urlpatterns = [
    path("health/", health_check),
]
@api_view(["GET", "POST"])
def health_check(request):
    return Response({})
''',
        'backend/api.py': '''
@app.get("/items/{item_id}")
def get_item(item_id: int):
    return item_id
''',
        'server/routes.js': '''
router.post("/items", createItem);
''',
      });

      expect(
        endpoints.map((endpoint) => '${endpoint.method} ${endpoint.route}'),
        containsAll([
          'GET, POST health/',
          'GET /items/{item_id}',
          'POST /items',
        ]),
      );
      expect(
        endpoints
            .firstWhere((endpoint) => endpoint.route == 'health/')
            .filePath,
        'backend/urls.py',
      );
      final djangoEndpoint = endpoints.singleWhere(
        (endpoint) => endpoint.route == 'health/',
      );
      expect(djangoEndpoint.parameters, contains('request'));
      expect(djangoEndpoint.responseEvidence, contains('Response('));
      final fastApiEndpoint = endpoints.singleWhere(
        (endpoint) => endpoint.route == '/items/{item_id}',
      );
      expect(fastApiEndpoint.parameters, contains('item_id: int'));
    },
  );

  test('architecture groups actual tree and only links observed cross-folder imports', () {
    final repository = GitHubRepositoryData(
      name: 'sample',
      fullName: 'owner/sample',
      description: '',
      htmlUrl: 'https://github.com/owner/sample',
      stars: 0,
      forks: 0,
      watchers: 0,
      openIssues: 0,
      language: 'Dart',
      defaultBranch: 'main',
      createdAt: null,
      updatedAt: null,
      files: const [
        GitHubFileEntry(path: 'frontend/main.dart', type: 'blob'),
        GitHubFileEntry(path: 'backend/service.py', type: 'blob'),
        GitHubFileEntry(path: 'pubspec.yaml', type: 'blob'),
      ],
      treeTruncated: false,
      sourceFiles: const {
        'frontend/main.dart': "import '../backend/service.py';\nvoid main() {}",
        'backend/service.py': 'def run():\n    return True',
      },
    );

    final architecture = service.analyzeArchitecture(repository, ['Dart']);

    expect(architecture.fileCount, 3);
    expect(architecture.sourceFetched, 2);
    expect(
      architecture.modules.map((module) => module.path),
      containsAll(['frontend/', 'backend/', 'Root']),
    );
    expect(architecture.connections, hasLength(1));
    expect(architecture.connections.single.from, 'frontend/');
    expect(architecture.connections.single.to, 'backend/');
  });

  test('extracts declared dependencies from fetched manifests only', () {
    final dependencies = service.extractDeclaredDependencies({
      'package.json': '{"dependencies":{"express":"^5.0.0"},"devDependencies":{"jest":"^1.0.0"}}',
      'requirements.txt': 'Django==5.0\n# ignored-comment\n',
      'pubspec.yaml': 'dependencies:\n  http: ^1.0.0\n',
    });

    expect(
      dependencies,
      containsAll([
        'express (package.json)',
        'jest (package.json)',
        'Django (requirements.txt)',
        'http (pubspec.yaml)',
      ]),
    );
    expect(dependencies.join(' '), isNot(contains('ignored-comment')));
  });

  test(
    'reports missing symbols for unsupported language and redacts secrets',
    () {
      expect(
        service.extractSymbols({'src/file.swift': 'func run() { }'}),
        isEmpty,
      );

      final redacted = DocumentationAnalysisService.redactSourceForAi('''
api_key = "do-not-send-this-token"
Authorization: Bearer abcdefghijklmnopqrstuvwxyz123456
-----BEGIN RSA PRIVATE KEY-----
private material
-----END RSA PRIVATE KEY-----
''');
      expect(redacted, isNot(contains('do-not-send-this-token')));
      expect(redacted, isNot(contains('abcdefghijklmnopqrstuvwxyz123456')));
      expect(redacted, isNot(contains('private material')));
      expect(redacted, contains('[redacted'));
    },
  );

  test(
    'builds a repository-specific fallback README without invented details',
    () {
      final markdown = DocumentationAnalysisService.buildDeterministicReadme({
        'repository': {
          'name': 'sample-project',
          'description': 'A verified repository description.',
        },
        'detected_technologies': [
          {'name': 'Dart'},
        ],
        'file_paths': ['lib/main.dart', 'docs/LICENSE.md'],
      });

      expect(markdown, contains('# sample-project'));
      expect(markdown, contains('A verified repository description.'));
      expect(markdown, contains('- Dart'));
      expect(markdown, contains('`lib/`'));
      expect(markdown, contains('License file detected at `docs/LICENSE.md`'));
      expect(markdown, contains('license terms were not inspected'));
      expect(markdown, contains('Setup commands were not generated'));
    },
  );

  test(
    'file facts report actual imports, related files, and TODO line evidence',
    () {
      final facts = service.explainFile(
        'lib/main.dart',
        "import 'services/client.dart';\n// TODO: handle failures\nvoid main() {}",
        const {'lib/services/client.dart': 'class Client {}'},
      );

      expect(facts.imports, contains("import 'services/client.dart';"));
      expect(facts.relatedFiles, contains('lib/services/client.dart'));
      expect(facts.issues, contains('Line 2: // TODO: handle failures'));
    },
  );

  test('handles empty repositories without fabricating symbols or routes', () {
    expect(service.extractSymbols(const {}), isEmpty);
    expect(service.extractApiEndpoints(const {}), isEmpty);
    expect(service.extractDeclaredDependencies(const {}), isEmpty);
  });

  test('keeps bounded extraction useful for a large repository tree', () {
    final files = List.generate(
      1200,
      (index) =>
          GitHubFileEntry(path: 'src/module_$index/file.dart', type: 'blob'),
    );
    final repository = GitHubRepositoryData(
      name: 'large',
      fullName: 'owner/large',
      description: '',
      htmlUrl: 'https://github.com/owner/large',
      stars: 0,
      forks: 0,
      watchers: 0,
      openIssues: 0,
      language: 'Dart',
      defaultBranch: 'main',
      createdAt: null,
      updatedAt: null,
      files: files,
      treeTruncated: true,
      sourceFiles: const {'src/module_0/file.dart': 'class FileEntry {}'},
    );

    final architecture = service.analyzeArchitecture(repository, const []);

    expect(architecture.fileCount, 1200);
    expect(architecture.sourceFetched, 1);
    expect(architecture.modules, hasLength(1));
    expect(architecture.overview, contains('1200 files'));
  });
}
