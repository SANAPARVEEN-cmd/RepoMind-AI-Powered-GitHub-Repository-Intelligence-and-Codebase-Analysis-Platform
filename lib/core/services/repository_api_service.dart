import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

class RepositoryApiException implements Exception {
  final String message;
  final int? statusCode;

  const RepositoryApiException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class RepositoryAnalysisRecord {
  final int id;
  final String repositoryName;
  final String repositoryFullName;
  final String repositoryUrl;
  final String description;
  final int stars;
  final int forks;
  final List<Map<String, dynamic>> detectedTechnologies;
  final List<Map<String, dynamic>> languageDistribution;
  final int? codeHealthScore;
  final Map<String, dynamic> codeMetrics;
  final List<Map<String, dynamic>> analysisFindings;
  final List<Map<String, dynamic>> technicalDebtFindings;
  final List<Map<String, dynamic>> architectureInsights;
  final Map<String, dynamic> aiInsights;
  final String aiInsightsStatus;
  final String aiInsightsError;
  final DateTime createdAt;

  const RepositoryAnalysisRecord({
    required this.id,
    required this.repositoryName,
    required this.repositoryFullName,
    required this.repositoryUrl,
    required this.description,
    required this.stars,
    required this.forks,
    required this.detectedTechnologies,
    required this.languageDistribution,
    required this.codeHealthScore,
    required this.codeMetrics,
    required this.analysisFindings,
    required this.technicalDebtFindings,
    required this.architectureInsights,
    required this.aiInsights,
    required this.aiInsightsStatus,
    required this.aiInsightsError,
    required this.createdAt,
  });

  factory RepositoryAnalysisRecord.fromJson(Map<String, dynamic> json) {
    final id = json['id'];
    final stars = json['stars'];
    final forks = json['forks'];
    final health = json['code_health_score'];
    final createdAtValue = json['created_at'];
    if (id is! int ||
        stars is! int ||
        forks is! int ||
        (health != null && health is! int) ||
        createdAtValue is! String) {
      throw const FormatException('Analysis response has invalid fields.');
    }

    return RepositoryAnalysisRecord(
      id: id,
      repositoryName: _requiredString(json, 'repository_name'),
      repositoryFullName: _requiredString(json, 'repository_full_name'),
      repositoryUrl: _requiredString(json, 'repository_url'),
      description: _requiredString(json, 'description'),
      stars: stars,
      forks: forks,
      detectedTechnologies: _objectList(json, 'detected_technologies'),
      languageDistribution: _objectList(json, 'language_distribution'),
      codeHealthScore: health as int?,
      codeMetrics: _object(json, 'code_metrics'),
      analysisFindings: _objectList(json, 'analysis_findings'),
      technicalDebtFindings: _objectList(json, 'technical_debt_findings'),
      architectureInsights: _objectList(json, 'architecture_insights'),
      aiInsights: _optionalObject(json, 'ai_insights'),
      aiInsightsStatus: json['ai_insights_status'] is String
          ? json['ai_insights_status'] as String
          : 'unavailable',
      aiInsightsError: json['ai_insights_error'] is String
          ? json['ai_insights_error'] as String
          : '',
      createdAt: DateTime.parse(createdAtValue),
    );
  }

  static String _requiredString(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! String) {
      throw FormatException('Analysis response has an invalid "$key" field.');
    }
    return value;
  }

  static Map<String, dynamic> _object(Map<String, dynamic> json, String key) {
    final value = json[key];
    if (value is! Map) {
      throw FormatException('Analysis response has an invalid "$key" field.');
    }
    return Map<String, dynamic>.from(value);
  }

  static Map<String, dynamic> _optionalObject(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value == null) return const {};
    if (value is! Map) {
      throw FormatException('Analysis response has an invalid "$key" field.');
    }
    return Map<String, dynamic>.from(value);
  }

  static List<Map<String, dynamic>> _objectList(
    Map<String, dynamic> json,
    String key,
  ) {
    final value = json[key];
    if (value is! List || value.any((item) => item is! Map)) {
      throw FormatException('Analysis response has an invalid "$key" field.');
    }
    return value
        .map((item) => Map<String, dynamic>.from(item as Map))
        .toList(growable: false);
  }
}

class RepositoryApiService {
  static const Duration _requestTimeout = Duration(seconds: 150);

  final http.Client _client;
  final Uri _baseUri;

  RepositoryApiService({http.Client? client, Uri? baseUri})
    : _client = client ?? http.Client(),
      _baseUri = baseUri ?? developmentBaseUri;

  static Uri get developmentBaseUri {
    final host = !kIsWeb && defaultTargetPlatform == TargetPlatform.android
        ? '10.0.2.2'
        : 'localhost';
    return Uri(scheme: 'http', host: host, port: 8000, path: '/api/');
  }

  Future<RepositoryAnalysisRecord> saveAnalysis(
    Map<String, dynamic> analysis,
  ) async {
    final response = await _send(
      () => _client.post(
        _baseUri.resolve('analyses/'),
        headers: const {'Content-Type': 'application/json'},
        body: jsonEncode(analysis),
      ),
    );
    _ensureSuccess(response);
    return _decodeRecord(response.body);
  }

  Future<List<RepositoryAnalysisRecord>> getAnalyses() async {
    final response = await _send(
      () => _client.get(_baseUri.resolve('analyses/')),
    );
    _ensureSuccess(response);
    final decoded = _decodeJson(response.body);
    if (decoded is! List) {
      throw const RepositoryApiException(
        'The API returned an invalid analysis history response.',
      );
    }
    try {
      return decoded
          .map((item) => RepositoryAnalysisRecord.fromJson(_asObject(item)))
          .toList(growable: false);
    } on FormatException catch (error) {
      throw RepositoryApiException(error.message);
    } on TypeError {
      throw const RepositoryApiException(
        'The API returned an invalid analysis history response.',
      );
    }
  }

  Future<RepositoryAnalysisRecord> getAnalysis(int id) async {
    final response = await _send(
      () => _client.get(_baseUri.resolve('analyses/$id/')),
    );
    _ensureSuccess(response);
    return _decodeRecord(response.body);
  }

  Future<void> deleteAnalysis(int id) async {
    final response = await _send(
      () => _client.delete(_baseUri.resolve('analyses/$id/')),
    );
    _ensureSuccess(response);
    if (response.statusCode != 204) {
      throw RepositoryApiException(
        'The API returned an unexpected delete response.',
        statusCode: response.statusCode,
      );
    }
  }

  Future<http.Response> _send(Future<http.Response> Function() request) async {
    try {
      return await request().timeout(_requestTimeout);
    } on TimeoutException {
      throw const RepositoryApiException(
        'The backend request timed out. Check that Django is running.',
      );
    } on http.ClientException catch (error) {
      throw RepositoryApiException(
        'Could not connect to the backend: ${error.message}',
      );
    }
  }

  void _ensureSuccess(http.Response response) {
    if (response.statusCode >= 200 && response.statusCode < 300) return;

    var message = 'Backend request failed (${response.statusCode}).';
    try {
      final body = _decodeJson(response.body);
      if (body is Map && body['detail'] is String) {
        message = body['detail'] as String;
      }
    } on RepositoryApiException {
      // Keep the status-based message for non-JSON error bodies.
    }
    throw RepositoryApiException(message, statusCode: response.statusCode);
  }

  RepositoryAnalysisRecord _decodeRecord(String body) {
    try {
      return RepositoryAnalysisRecord.fromJson(_asObject(_decodeJson(body)));
    } on FormatException catch (error) {
      throw RepositoryApiException(error.message);
    } on TypeError {
      throw const RepositoryApiException(
        'The API returned an invalid analysis response.',
      );
    }
  }

  Object? _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const RepositoryApiException(
        'The backend returned an invalid JSON response.',
      );
    }
  }

  Map<String, dynamic> _asObject(Object? value) {
    if (value is! Map) {
      throw const FormatException('Expected an analysis object.');
    }
    return Map<String, dynamic>.from(value);
  }

  void dispose() {
    _client.close();
  }
}
