import 'code_analysis_service.dart';
import 'github_service.dart';
import 'repository_api_service.dart';
import 'ai_repository_context.dart';
import 'architecture_analysis_service.dart';
import 'technology_detetction_service.dart';

class RepositoryAnalysisWorkflowResult {
  final CodeAnalysisResult codeAnalysis;
  final List<DetectedTechnology> technologies;
  final RepositoryAnalysisRecord? analysisRecord;
  final String? saveError;

  const RepositoryAnalysisWorkflowResult({
    required this.codeAnalysis,
    required this.technologies,
    required this.analysisRecord,
    required this.saveError,
  });
}

class RepositoryAnalysisWorkflowService {
  final RepositoryApiService _repositoryApiService;

  RepositoryAnalysisWorkflowService(this._repositoryApiService);

  Future<RepositoryAnalysisWorkflowResult> analyzeAndSave(
    GitHubRepositoryData repository, {
    void Function(int technologyCount)? onDeterministicAnalysisComplete,
  }) async {
    final codeAnalysis = CodeAnalysisService().analyze(repository.sourceFiles);
    final detectionService = TechnologyDetectionService();
    final technologies = detectionService.detect(
      repository.files,
      configurationFiles: repository.configurationFiles,
    );
    final languages = detectionService.languageDistribution(repository.files);
    final issues = codeAnalysis.issues
        .map(
          (issue) => {
            'title': issue.title,
            'description': issue.description,
            'file_path': issue.filePath,
            'line_number': issue.lineNumber,
            'severity': issue.severity,
          },
        )
        .toList(growable: false);

    final payload = <String, dynamic>{
      'repository_url': repository.htmlUrl,
      'repository_name': repository.name,
      'repository_full_name': repository.fullName,
      'description': repository.description,
      'stars': repository.stars,
      'forks': repository.forks,
      'detected_technologies': technologies
          .map(
            (technology) => {
              'name': technology.name,
              'category': technology.category,
              'evidence': technology.evidence,
              'matched_files': technology.matchedFiles,
            },
          )
          .toList(growable: false),
      'language_distribution': languages
          .map(
            (language) => {
              'language': language.language,
              'file_count': language.fileCount,
              'percentage': language.percentage,
            },
          )
          .toList(growable: false),
      'code_health_score': codeAnalysis.codeHealthScore,
      'code_metrics': {
        'analyzed_files': codeAnalysis.analyzedFiles,
        'total_lines': codeAnalysis.totalLines,
        'code_lines': codeAnalysis.codeLines,
        'blank_lines': codeAnalysis.blankLines,
        'comment_lines': codeAnalysis.commentLines,
        'todo_count': codeAnalysis.todoCount,
        'fixme_count': codeAnalysis.fixmeCount,
        'large_files_count': codeAnalysis.largeFilesCount,
        'possible_secrets_count': codeAnalysis.possibleSecretsCount,
        'file_analyses': codeAnalysis.fileAnalyses
            .map(
              (file) => {
                'file_path': file.filePath,
                'total_lines': file.totalLines,
                'code_lines': file.codeLines,
                'blank_lines': file.blankLines,
                'comment_lines': file.commentLines,
                'complexity_indicators': file.complexityIndicators,
              },
            )
            .toList(growable: false),
      },
      'analysis_findings': issues,
      'technical_debt_findings': issues,
      'architecture_insights': ArchitectureAnalysisService()
          .analyze(repository)
          .map(
            (insight) => {
              'title': insight.title,
              'status': insight.status,
              'description': insight.description,
              'evidence': insight.evidence,
            },
          )
          .toList(growable: false),
      'ai_context': AiRepositoryContext.fromRepository(
        repository: repository,
        analysis: codeAnalysis,
      ),
    };

    onDeterministicAnalysisComplete?.call(technologies.length);

    try {
      final analysisRecord = await _repositoryApiService.saveAnalysis(payload);
      return RepositoryAnalysisWorkflowResult(
        codeAnalysis: codeAnalysis,
        technologies: technologies,
        analysisRecord: analysisRecord,
        saveError: null,
      );
    } on RepositoryApiException catch (error) {
      return RepositoryAnalysisWorkflowResult(
        codeAnalysis: codeAnalysis,
        technologies: technologies,
        analysisRecord: null,
        saveError: error.message,
      );
    } on Exception catch (error) {
      return RepositoryAnalysisWorkflowResult(
        codeAnalysis: codeAnalysis,
        technologies: technologies,
        analysisRecord: null,
        saveError: error.toString(),
      );
    }
  }
}
