import json
from unittest.mock import Mock, patch

from django.test import override_settings
from google.genai.errors import APIError
import httpx
from rest_framework import status
from rest_framework.test import APITestCase

from .models import RepositoryAnalysis
from .services.ai_analysis_service import (
    AIAnalysisService,
)


class RepositoryAnalysisApiTests(APITestCase):
    valid_payload = {
        "repository_url": "https://github.com/example/repo",
        "repository_name": "repo",
        "repository_full_name": "example/repo",
        "description": "A sample project.",
        "stars": 12,
        "forks": 3,
        "detected_technologies": [
            {
                "name": "Dart",
                "category": "Languages",
                "evidence": ".dart source files",
                "matched_files": 2,
            }
        ],
        "language_distribution": [
            {"language": "Dart", "file_count": 2, "percentage": 100.0}
        ],
        "code_health_score": 92,
        "code_metrics": {
            "analyzed_files": 2,
            "total_lines": 50,
            "code_lines": 30,
            "blank_lines": 10,
            "comment_lines": 10,
            "todo_count": 1,
            "fixme_count": 0,
            "large_files_count": 0,
            "possible_secrets_count": 0,
            "file_analyses": [
                {
                    "file_path": "lib/main.dart",
                    "total_lines": 50,
                    "code_lines": 30,
                    "blank_lines": 10,
                    "comment_lines": 10,
                    "complexity_indicators": 4,
                }
            ],
        },
        "analysis_findings": [
            {
                "title": "TODO comment",
                "description": "This line contains a TODO comment.",
                "file_path": "lib/main.dart",
                "line_number": 10,
                "severity": "info",
            }
        ],
        "technical_debt_findings": [
            {
                "title": "TODO comment",
                "description": "This line contains a TODO comment.",
                "file_path": "lib/main.dart",
                "line_number": 10,
                "severity": "info",
            }
        ],
        "architecture_insights": [
            {
                "title": "Feature-oriented folders",
                "status": "Observed",
                "description": "Files use feature folders.",
                "evidence": "features/",
            }
        ],
    }

    def test_health_endpoint(self):
        response = self.client.get("/api/health/")

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["status"], "ok")
        self.assertEqual(response.data["api_version"], "1.0")

    def test_analysis_submission_and_retrieval(self):
        create_response = self.client.post(
            "/api/analyses/",
            self.valid_payload,
            format="json",
        )

        self.assertEqual(create_response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(
            create_response.data["repository_full_name"],
            "example/repo",
        )
        self.assertNotIn("source_files", create_response.data)

        detail_response = self.client.get(
            f"/api/analyses/{create_response.data['id']}/"
        )
        self.assertEqual(detail_response.status_code, status.HTTP_200_OK)
        self.assertEqual(
            detail_response.data["code_metrics"]["analyzed_files"],
            2,
        )

    def test_invalid_request_is_rejected(self):
        invalid_payload = {**self.valid_payload, "stars": -1}
        response = self.client.post(
            "/api/analyses/",
            invalid_payload,
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("stars", response.data)

    def test_unrecognized_or_sensitive_fields_are_rejected(self):
        for field in ("access_token", "source_files", "unexpected"):
            with self.subTest(field=field):
                response = self.client.post(
                    "/api/analyses/",
                    {**self.valid_payload, field: "must not be saved"},
                    format="json",
                )
                self.assertEqual(
                    response.status_code,
                    status.HTTP_400_BAD_REQUEST,
                )

    def test_history_is_newest_first(self):
        first = self.client.post(
            "/api/analyses/",
            self.valid_payload,
            format="json",
        )
        second_payload = {
            **self.valid_payload,
            "repository_full_name": "example/newer",
        }
        second = self.client.post(
            "/api/analyses/",
            second_payload,
            format="json",
        )

        response = self.client.get("/api/analyses/")

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(
            [item["id"] for item in response.data],
            [second.data["id"], first.data["id"]],
        )

    def test_analysis_can_be_deleted(self):
        created = self.client.post(
            "/api/analyses/",
            self.valid_payload,
            format="json",
        )
        analysis_id = created.data["id"]

        delete_response = self.client.delete(f"/api/analyses/{analysis_id}/")

        self.assertEqual(delete_response.status_code, status.HTTP_204_NO_CONTENT)
        self.assertEqual(
            self.client.get(f"/api/analyses/{analysis_id}/").status_code,
            status.HTTP_404_NOT_FOUND,
        )


AI_CONTEXT = {
    "repository": {
        "name": "sample",
        "full_name": "example/sample",
        "url": "https://github.com/example/sample",
        "description": "A small Dart app.",
        "stars": 2,
        "forks": 0,
    },
    "detected_technologies": [
        {
            "name": "Dart",
            "category": "Languages",
            "evidence": "Dart source files",
            "matched_files": 2,
        }
    ],
    "language_distribution": [],
    "file_paths": ["lib/main.dart"],
    "code_metrics": {"analyzed_files": 1, "todo_count": 1},
    "analysis_findings": [
        {
            "title": "TODO comment",
            "description": "This line contains a TODO comment.",
            "file_path": "lib/main.dart",
            "line_number": 4,
            "severity": "info",
        }
    ],
    "technical_debt_findings": [],
    "architecture_insights": [],
    "source_context": [
        {"file_path": "lib/main.dart", "snippet": "// TODO: add tests"}
    ],
    "configuration_context": [],
}


class AnalysisWithAIWorkflowTests(APITestCase):
    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_analysis_saves_ai_insights_without_source_contents(
        self,
        client_factory,
    ):
        client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "repository_explanation": "A small Dart app.",
                    "insights": [
                        {
                            "finding_index": 0,
                            "explanation": "A TODO marks unfinished work.",
                            "why_it_matters": "The intended work may remain incomplete.",
                            "consequences": "A feature may remain unfinished.",
                            "recommended_fix": "Resolve or remove the TODO.",
                            "priority": "Low",
                        }
                    ],
                    "source_findings": [],
                    "recommendations": [],
                }
            )
        )
        payload = {
            **RepositoryAnalysisApiTests.valid_payload,
            "ai_context": AI_CONTEXT,
        }

        response = self.client.post(
            "/api/analyses/",
            payload,
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["ai_insights_status"], "completed")
        self.assertEqual(
            response.data["ai_insights"]["insights"][0]["title"],
            "TODO comment",
        )
        self.assertNotIn("source_context", response.data)
        analysis = RepositoryAnalysis.objects.get(pk=response.data["id"])
        self.assertIn("A small Dart app.", str(analysis.ai_insights))
        self.assertNotIn("// TODO: add tests", str(analysis.ai_insights))

    @override_settings(GEMINI_API_KEY="")
    def test_ai_failure_keeps_deterministic_analysis_in_history(self):
        response = self.client.post(
            "/api/analyses/",
            {
                **RepositoryAnalysisApiTests.valid_payload,
                "ai_context": AI_CONTEXT,
            },
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["ai_insights_status"], "unavailable")
        self.assertIn("GEMINI_API_KEY", response.data["ai_insights_error"])
        self.assertEqual(len(response.data["analysis_findings"]), 1)

    @override_settings(GEMINI_API_KEY="test-key")
    def test_oversized_ai_context_does_not_reject_deterministic_analysis(self):
        oversized_context = {
            **AI_CONTEXT,
            "source_context": [
                {
                    "file_path": f"lib/file_{index}.dart",
                    "snippet": "\U0001f600" * 3000,
                }
                for index in range(12)
            ],
        }

        response = self.client.post(
            "/api/analyses/",
            {
                **RepositoryAnalysisApiTests.valid_payload,
                "ai_context": oversized_context,
            },
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_201_CREATED)
        self.assertEqual(response.data["ai_insights_status"], "unavailable")
        self.assertIn("size or content limits", response.data["ai_insights_error"])
        self.assertEqual(len(response.data["analysis_findings"]), 1)

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_failed_ai_analysis_can_be_retried_and_saved(self, client_factory):
        created = self.client.post(
            "/api/analyses/",
            RepositoryAnalysisApiTests.valid_payload,
            format="json",
        )
        client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "repository_explanation": "A small Dart app.",
                    "insights": [
                        {
                            "finding_index": 0,
                            "explanation": "A TODO marks unfinished work.",
                            "why_it_matters": "The intended work may remain incomplete.",
                            "consequences": "A feature may remain unfinished.",
                            "recommended_fix": "Resolve or remove the TODO.",
                            "priority": "Low",
                        }
                    ],
                    "source_findings": [],
                    "recommendations": [],
                }
            )
        )

        response = self.client.post(
            f"/api/analyses/{created.data['id']}/ai-insights/retry/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["ai_insights_status"], "completed")
        history = self.client.get(f"/api/analyses/{created.data['id']}/")
        self.assertEqual(history.data["ai_insights_status"], "completed")
        self.assertEqual(
            history.data["ai_insights"]["insights"][0]["title"],
            "TODO comment",
        )


class AIAnalysisApiTests(APITestCase):
    @override_settings(GEMINI_API_KEY="")
    def test_missing_api_key_returns_clear_configuration_error(self):
        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertIn("GEMINI_API_KEY", response.data["detail"])

    def test_empty_repository_context_is_rejected(self):
        response = self.client.post(
            "/api/ai/summary/",
            {"context": {"repository": {"name": "empty"}}},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)
        self.assertIn("non_field_errors", response.data["context"])

    def test_invalid_or_unrecognized_request_is_rejected(self):
        response = self.client.post(
            "/api/ai/summary/",
            {
                "context": {
                    **AI_CONTEXT,
                    "source_files": {"lib/main.dart": "not accepted"},
                }
            },
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_400_BAD_REQUEST)

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_successful_response_is_structured(self, client_factory):
        client = client_factory.return_value
        client.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "purpose": "A small Dart application.",
                    "main_functionality": ["Provides an app entry point."],
                    "technologies_used": ["Dart"],
                    "overall_structure": [
                        {
                            "path": "lib/",
                            "responsibility": "Application source.",
                        }
                    ],
                    "important_observations": ["One TODO was detected."],
                }
            )
        )
        context = {
            **AI_CONTEXT,
            "source_context": [
                {
                    "file_path": "lib/main.dart",
                    "snippet": 'const api_key = "definitely-not-a-real-key";',
                }
            ],
        }

        response = self.client.post(
            "/api/ai/summary/",
            {"context": context},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["technologies_used"], ["Dart"])
        self.assertIsNotNone(
            client.models.generate_content.call_args.kwargs[
                "config"
            ].response_json_schema
        )
        prompt = client.models.generate_content.call_args.kwargs["contents"]
        self.assertNotIn("definitely-not-a-real-key", prompt)
        self.assertIn("[redacted]", prompt)
        client.close.assert_called_once()

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_code_insights_are_bound_to_actual_findings(self, client_factory):
        client = client_factory.return_value
        client.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "repository_explanation": "A small Dart app.",
                    "insights": [
                        {
                            "finding_index": 0,
                            "explanation": "A TODO marks unfinished work.",
                            "why_it_matters": "The intended work may remain incomplete.",
                            "consequences": "Users may encounter missing behavior.",
                            "recommended_fix": "Resolve or remove the TODO.",
                            "priority": "Low",
                        }
                    ],
                    "source_findings": [],
                    "recommendations": [],
                }
            )
        )

        response = self.client.post(
            "/api/ai/code-insights/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["insights"][0]["title"], "TODO comment")
        self.assertEqual(response.data["insights"][0]["file_path"], "lib/main.dart")

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_provider_errors_return_service_unavailable(self, client_factory):
        client_factory.return_value.models.generate_content.side_effect = APIError(
            503,
            {"error": {"message": "provider details must not be exposed"}},
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertNotIn("provider details", response.data["detail"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_provider_quota_errors_are_actionable(self, client_factory):
        client_factory.return_value.models.generate_content.side_effect = APIError(
            429,
            {"error": {"message": "provider details must not be exposed"}},
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertIn("quota", response.data["detail"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_provider_timeout_is_actionable(self, client_factory):
        client_factory.return_value.models.generate_content.side_effect = (
            httpx.TimeoutException("provider details must not be exposed")
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertIn("in time", response.data["detail"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_malformed_provider_response_is_rejected(self, client_factory):
        client_factory.return_value.models.generate_content.return_value = Mock(
            text="not JSON"
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_502_BAD_GATEWAY)
        self.assertIn("structured response", response.data["detail"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_out_of_range_issue_reference_is_rejected(self, client_factory):
        client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "repository_explanation": "A small Dart app.",
                    "insights": [
                        {
                            "finding_index": 4,
                            "explanation": "Unsupported.",
                            "why_it_matters": "Unsupported.",
                            "consequences": "Unsupported.",
                            "recommended_fix": "Unsupported.",
                            "priority": "Low",
                        }
                    ],
                    "source_findings": [],
                    "recommendations": [],
                }
            )
        )

        response = self.client.post(
            "/api/ai/code-insights/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_502_BAD_GATEWAY)

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_readme_uses_verified_repository_title_and_marks_unknowns(
        self,
        client_factory,
    ):
        client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "description": "A small Dart app.",
                    "features": ["A repository feature."],
                    "project_structure": [
                        {
                            "path": "lib/",
                            "responsibility": "Application code.",
                            "evidence": "lib/main.dart",
                            "evidence_status": "verified",
                        },
                        {
                            "path": "invented/",
                            "responsibility": "Not observed.",
                            "evidence": "None",
                            "evidence_status": "assumption",
                        },
                    ],
                }
            )
        )

        context = {
            **AI_CONTEXT,
            "configuration_context": [
                {"file_path": "pubspec.yaml", "snippet": "name: sample"},
            ],
        }
        response = self.client.post(
            "/api/ai/readme/",
            {"context": context},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        markdown = response.data["markdown"]
        self.assertIn("# sample", markdown)
        self.assertIn("- Dart", markdown)
        self.assertIn("Run `dart pub get`", markdown)
        self.assertIn("Requires user input; usage was not verified.", markdown)
        self.assertIn("Requires user input; contribution guidance was not verified.", markdown)
        self.assertIn("license information was not verified.", markdown)
        self.assertNotIn("invented/", markdown)

    @override_settings(GEMINI_API_KEY="test-key")
    def test_empty_findings_return_no_ai_invented_issues(self):
        context = {
            **AI_CONTEXT,
            "analysis_findings": [],
            "source_context": [],
        }
        result = AIAnalysisService().generate("code_insights", context)

        self.assertEqual(result["insights"], [])
        self.assertEqual(result["source_findings"], [])
        self.assertEqual(result["recommendations"], [])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_source_findings_require_cited_file_line_and_verbatim_evidence(
        self,
        client_factory,
    ):
        client = client_factory.return_value
        client.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "repository_explanation": "A small Dart application.",
                    "insights": [],
                    "source_findings": [
                        {
                            "title": "Ignored asynchronous error",
                            "description": "The asynchronous operation has no visible error handling.",
                            "file_path": "lib/main.dart",
                            "line_number": 12,
                            "severity": "warning",
                            "evidence_status": "potential",
                            "why_it_matters": "The failure may not be communicated.",
                            "recommended_improvement": "Handle the error explicitly.",
                            "evidence": "await loadData();",
                        }
                    ],
                    "recommendations": [],
                }
            )
        )
        context = {
            **AI_CONTEXT,
            "analysis_findings": [],
            "source_context": [
                {
                    "file_path": "lib/main.dart",
                    "line_start": 12,
                    "snippet": "await loadData();",
                }
            ],
        }

        response = self.client.post(
            "/api/ai/code-insights/",
            {"context": context},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(
            response.data["source_findings"][0]["line_number"],
            12,
        )
        self.assertEqual(
            response.data["source_files_analyzed"],
            ["lib/main.dart"],
        )

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_unsupported_source_findings_are_discarded_without_losing_insights(
        self,
        client_factory,
    ):
        def finding(title, file_path, line_number, evidence):
            return {
                "title": title,
                "description": "A source observation.",
                "file_path": file_path,
                "line_number": line_number,
                "severity": "info",
                "evidence_status": "observation",
                "why_it_matters": "It helps explain the code.",
                "recommended_improvement": "No change is required.",
                "evidence": evidence,
            }

        client = client_factory.return_value
        client.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "repository_explanation": "A small Dart application.",
                    "insights": [],
                    "source_findings": [
                        finding(
                            "Verified finding",
                            "lib/main.dart",
                            12,
                            "await loadData();",
                        ),
                        finding(
                            "Wrong file",
                            "lib/other.dart",
                            12,
                            "await loadData();",
                        ),
                        finding(
                            "Outside excerpt",
                            "lib/main.dart",
                            13,
                            "await loadData();",
                        ),
                        finding(
                            "Wrong evidence",
                            "lib/main.dart",
                            12,
                            "different code",
                        ),
                    ],
                    "recommendations": [],
                }
            )
        )
        context = {
            **AI_CONTEXT,
            "analysis_findings": [],
            "source_context": [
                {
                    "file_path": "lib/main.dart",
                    "line_start": 12,
                    "snippet": "await loadData();",
                }
            ],
        }

        response = self.client.post(
            "/api/ai/code-insights/",
            {"context": context},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(
            [item["title"] for item in response.data["source_findings"]],
            ["Verified finding"],
        )
        self.assertEqual(
            response.data["repository_explanation"],
            "A small Dart application.",
        )
