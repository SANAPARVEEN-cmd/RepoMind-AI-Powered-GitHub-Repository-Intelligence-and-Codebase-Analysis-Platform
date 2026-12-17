import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import 'repository_api_service.dart';

class AiRepositoryApiService {
  static const Duration _requestTimeout = Duration(seconds: 150);
  static const Map<String, String> _endpoints = {
    'summary': 'ai/summary/',
    'code_insights': 'ai/code-insights/',
    'recommendations': 'ai/recommendations/',
    'architecture': 'ai/architecture/',
    'readme': 'ai/readme/',
    'file_documentation': 'ai/file-documentation/',
  };

  final http.Client _client;
  final Uri _baseUri;

  AiRepositoryApiService({http.Client? client, Uri? baseUri})
    : _client = client ?? http.Client(),
      _baseUri = baseUri ?? RepositoryApiService.developmentBaseUri;

  Future<Map<String, dynamic>> generate(
    String feature,
    Map<String, dynamic> context,
  ) async {
    final endpoint = _endpoints[feature];
    if (endpoint == null) {
      throw ArgumentError.value(feature, 'feature', 'Unknown AI feature.');
    }

    late final http.Response response;
    try {
      response = await _client
          .post(
            _baseUri.resolve(endpoint),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'context': context}),
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      throw const RepositoryApiException(
        'AI generation timed out. Check that Django and its configured AI providers are reachable, then retry.',
      );
    } on http.ClientException catch (error) {
      throw RepositoryApiException(
        'Could not reach Django at ${_baseUri.origin}. Start it with '
        '`python backend\\manage.py runserver 0.0.0.0:8000`. If it is already '
        'running, check the port and CORS settings. ${error.message}',
      );
    }

    final decoded = _decodeJson(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RepositoryApiException(
        _errorMessage(decoded, response.statusCode),
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw const RepositoryApiException(
        'The AI backend returned an invalid response.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  Future<Map<String, dynamic>> retryAnalysis(
    int analysisId,
    Map<String, dynamic> context,
  ) async {
    late final http.Response response;
    try {
      response = await _client
          .post(
            _baseUri.resolve('analyses/$analysisId/ai-insights/retry/'),
            headers: const {'Content-Type': 'application/json'},
            body: jsonEncode({'context': context}),
          )
          .timeout(_requestTimeout);
    } on TimeoutException {
      throw const RepositoryApiException(
        'AI generation timed out. Check that Django and its configured AI providers are reachable, then retry.',
      );
    } on http.ClientException catch (error) {
      throw RepositoryApiException(
        'Could not reach Django at ${_baseUri.origin}. ${error.message}',
      );
    }

    final decoded = _decodeJson(response.body);
    if (response.statusCode < 200 || response.statusCode >= 300) {
      throw RepositoryApiException(
        _errorMessage(decoded, response.statusCode),
        statusCode: response.statusCode,
      );
    }
    if (decoded is! Map) {
      throw const RepositoryApiException(
        'The AI backend returned an invalid response.',
      );
    }
    return Map<String, dynamic>.from(decoded);
  }

  Object? _decodeJson(String body) {
    try {
      return jsonDecode(body);
    } on FormatException {
      throw const RepositoryApiException(
        'The AI backend returned an invalid JSON response.',
      );
    }
  }

  String _errorMessage(Object? body, int statusCode) {
    if (body is Map) {
      final detail = body['detail'];
      if (detail is String && detail.isNotEmpty) return detail;
      for (final value in body.values) {
        if (value is List && value.isNotEmpty && value.first is String) {
          return value.first as String;
        }
      }
    }
    return 'AI generation failed ($statusCode). Please retry.';
  }

  void dispose() => _client.close();
}
