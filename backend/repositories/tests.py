import json
from concurrent.futures import ThreadPoolExecutor
from threading import Event
from unittest.mock import Mock, patch

from django.core.cache import cache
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

    def test_non_github_repository_url_is_rejected(self):
        for repository_url in (
            "http://github.com/example/repo",
            "https://example.com/example/repo",
            "https://github.com/example/repo/issues",
        ):
            with self.subTest(repository_url=repository_url):
                response = self.client.post(
                    "/api/analyses/",
                    {**self.valid_payload, "repository_url": repository_url},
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


@override_settings(
    GROQ_API_KEY="",
    GROQ_MODEL="",
    AI_PROVIDER_ORDER=("gemini",),
    AI_PROVIDER_MAX_RETRIES=0,
)
class AnalysisWithAIWorkflowTests(APITestCase):
    def setUp(self):
        cache.clear()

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

    @override_settings(GEMINI_API_KEY="", AI_PROVIDER_ORDER=("groq", "gemini"))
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
        self.assertEqual(
            response.data["ai_insights"]["provider"],
            "Deterministic Analysis",
        )
        self.assertIn("no LLM generated", response.data["ai_insights_error"])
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
        self.assertEqual(response.data["ai_insights"]["provider"], "Gemini AI")
        history = self.client.get(f"/api/analyses/{created.data['id']}/")
        self.assertEqual(history.data["ai_insights_status"], "completed")
        self.assertEqual(
            history.data["ai_insights"]["insights"][0]["title"],
            "TODO comment",
        )


@override_settings(
    GROQ_API_KEY="",
    GROQ_MODEL="",
    AI_PROVIDER_ORDER=("gemini",),
    AI_PROVIDER_MAX_RETRIES=0,
)
class AIAnalysisApiTests(APITestCase):
    def setUp(self):
        cache.clear()

    @override_settings(GEMINI_API_KEY="")
    def test_missing_api_key_returns_deterministic_fallback(self):
        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertIn("GROQ_API_KEY", response.data["fallback_message"])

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
    def test_provider_errors_use_deterministic_fallback(self, client_factory):
        client_factory.return_value.models.generate_content.side_effect = APIError(
            503,
            {"error": {"message": "provider details must not be exposed"}},
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertIn("Gemini", response.data["fallback_message"])
        self.assertNotIn("provider details", response.data["fallback_message"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_provider_quota_errors_use_actionable_fallback(self, client_factory):
        client_factory.return_value.models.generate_content.side_effect = APIError(
            429,
            {"error": {"message": "provider details must not be exposed"}},
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertIn("quota", response.data["fallback_message"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_provider_timeout_uses_actionable_fallback(self, client_factory):
        client_factory.return_value.models.generate_content.side_effect = (
            httpx.TimeoutException("provider details must not be exposed")
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertIn("request timeout", response.data["fallback_message"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_malformed_provider_response_uses_fallback(self, client_factory):
        client_factory.return_value.models.generate_content.return_value = Mock(
            text="not JSON"
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertIn("structured response", response.data["fallback_message"])

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_out_of_range_issue_reference_uses_deterministic_fallback(
        self,
        client_factory,
    ):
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

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")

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
        self.assertNotIn("- A repository feature.", markdown)
        self.assertNotIn("invented/", markdown)

    def test_readme_only_includes_feature_terms_with_source_evidence(self):
        context = {
            **AI_CONTEXT,
            "file_paths": ["lib/main.dart", "LICENSE"],
            "source_context": [
                {"file_path": "lib/main.dart", "snippet": "// TODO: analyze Dart code"},
            ],
        }
        markdown = AIAnalysisService()._render_readme(
            {
                "description": "A verified repository.",
                "features": [
                    "Dart TODO analysis",
                    "Invented payment processing",
                ],
                "project_structure": [],
            },
            context,
        )

        self.assertIn("- Dart TODO analysis", markdown)
        self.assertNotIn("Invented payment processing", markdown)
        self.assertIn(
            "License file detected at `LICENSE`; license terms were not inspected.",
            markdown,
        )

    @override_settings(GEMINI_API_KEY="test-key")
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_file_documentation_uses_selected_redacted_source_context(
        self,
        client_factory,
    ):
        client = client_factory.return_value
        client.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "purpose": "Parses a catalog item.",
                    "responsibilities": ["Validates the identifier."],
                    "important_logic": ["Returns an item when it exists."],
                    "connections": ["Imports the Catalog model."],
                    "improvement_suggestions": [],
                }
            )
        )
        context = {
            **AI_CONTEXT,
            "source_context": [
                {
                    "file_path": "src/catalog.py",
                    "line_start": 12,
                    "snippet": (
                        'def get_catalog(item_id):\n'
                        '    api_key = "documentation-secret-value"\n'
                        '    return Catalog.objects.get(id=item_id)'
                    ),
                }
            ],
        }

        response = self.client.post(
            "/api/ai/file-documentation/",
            {"context": context},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["purpose"], "Parses a catalog item.")
        prompt = client.models.generate_content.call_args.kwargs["contents"]
        self.assertIn("src/catalog.py", prompt)
        self.assertIn("[redacted]", prompt)
        self.assertNotIn("documentation-secret-value", prompt)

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
        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertEqual(
            result["recommendations"][0]["title"],
            "Resolve unfinished TODO/FIXME work",
        )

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


class AIProviderReliabilityTests(APITestCase):
    def setUp(self):
        cache.clear()

    @override_settings(
        GROQ_API_KEY="",
        GROQ_MODEL="",
        GEMINI_API_KEY="",
        AI_PROVIDER_ORDER=("groq", "gemini"),
    )
    def test_deterministic_fallback_covers_quality_debt_security_and_architecture(
        self,
    ):
        findings = [
            {
                "title": "Possible hardcoded secret",
                "description": "Review this possible credential location.",
                "file_path": "lib/client.dart",
                "line_number": 1,
                "severity": "critical",
            },
            {
                "title": "Large source file",
                "description": "This file contains many lines.",
                "file_path": "lib/large.dart",
                "line_number": 1,
                "severity": "warning",
            },
            {
                "title": "Empty or comment-only source file",
                "description": "No executable source lines were found.",
                "file_path": "lib/empty.dart",
                "line_number": 1,
                "severity": "warning",
            },
            {
                "title": "TODO comment",
                "description": "This line contains a TODO comment.",
                "file_path": "lib/client.dart",
                "line_number": 2,
                "severity": "info",
            },
        ]
        context = {
            **AI_CONTEXT,
            "code_metrics": {
                "analyzed_files": 3,
                "todo_count": 1,
                "fixme_count": 0,
                "large_files_count": 1,
                "possible_secrets_count": 1,
                "health_score": 72,
            },
            "analysis_findings": findings,
            "technical_debt_findings": findings,
            "architecture_insights": [
                {
                    "title": "Feature-oriented folders",
                    "status": "Observed",
                    "description": "The project groups code by feature.",
                    "evidence": "features/",
                }
            ],
            "source_context": [
                {
                    "file_path": "lib/client.dart",
                    "line_start": 1,
                    "snippet": (
                        'api_key = "private-real-looking-value"\n'
                        "// TODO: finish this"
                    ),
                },
                {
                    "file_path": "lib/large.dart",
                    "line_start": 1,
                    "snippet": "class LargeFile {}",
                },
            ],
        }

        result = AIAnalysisService().generate("code_insights", context)

        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertEqual(
            {item["title"] for item in result["insights"]},
            {item["title"] for item in findings},
        )
        self.assertEqual(result["source_findings"][0]["file_path"], "lib/client.dart")
        self.assertTrue(
            any("secret" in item["title"].lower() for item in result["recommendations"])
        )
        self.assertTrue(
            any("large" in item["title"].lower() for item in result["recommendations"])
        )
        self.assertIn("72/100", result["repository_explanation"])
        self.assertIn("Feature-oriented folders", result["repository_explanation"])
        self.assertNotIn("private-real-looking-value", str(result))

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq", "gemini"),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="gemini-test-key",
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_groq_success_does_not_call_gemini_or_leak_source_secrets(
        self,
        http_client_factory,
        gemini_client_factory,
    ):
        response = Mock(status_code=200)
        response.json.return_value = {
            "choices": [
                {
                    "message": {
                        "content": json.dumps(
                            {
                                "purpose": "A small Dart app.",
                                "main_functionality": ["Runs an app."],
                                "technologies_used": ["Dart"],
                                "overall_structure": [],
                                "important_observations": [],
                            }
                        )
                    }
                }
            ]
        }
        http_client = http_client_factory.return_value
        http_client.post.return_value = response
        context = {
            **AI_CONTEXT,
            "analysis_findings": [],
            "source_context": [
                {
                    "file_path": "lib/client.dart",
                    "snippet": 'api_key = "private-real-looking-value"',
                }
            ],
        }

        result = AIAnalysisService().generate("summary", context)

        self.assertEqual(result["provider"], "Groq AI")
        http_client.post.assert_called_once()
        request = http_client.post.call_args.kwargs
        self.assertIn("account-selected-test-model", str(request["json"]))
        self.assertNotIn("private-real-looking-value", str(request["json"]))
        self.assertIn("[redacted]", str(request["json"]))
        gemini_client_factory.assert_not_called()

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq", "gemini"),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="gemini-test-key",
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_gemini_is_used_after_groq_failure(
        self,
        http_client_factory,
        gemini_client_factory,
    ):
        http_client_factory.return_value.post.return_value = Mock(
            status_code=503,
            headers={},
        )
        gemini_client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "purpose": "A small Dart app.",
                    "main_functionality": ["Runs an app."],
                    "technologies_used": ["Dart"],
                    "overall_structure": [],
                    "important_observations": [],
                }
            )
        )

        result = AIAnalysisService().generate("summary", AI_CONTEXT)

        self.assertEqual(result["provider"], "Gemini AI")
        http_client_factory.return_value.post.assert_called_once()
        gemini_client_factory.return_value.models.generate_content.assert_called_once()

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq", "gemini"),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="gemini-test-key",
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_deterministic_insights_follow_both_provider_failures(
        self,
        http_client_factory,
        gemini_client_factory,
    ):
        http_client_factory.return_value.post.return_value = Mock(
            status_code=503,
            headers={},
        )
        gemini_client_factory.return_value.models.generate_content.side_effect = APIError(
            503,
            {"error": {"message": "must not be exposed"}},
        )

        response = self.client.post(
            "/api/ai/code-insights/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertEqual(response.data["analysis_status"], "fallback")
        self.assertEqual(response.data["insights"][0]["title"], "TODO comment")
        self.assertEqual(response.data["insights"][0]["file_path"], "lib/main.dart")
        self.assertIn("no LLM generated", response.data["fallback_message"])
        self.assertNotIn("must not be exposed", str(response.data))

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=1,
        AI_RETRY_AFTER_MAX_WAIT=10,
    )
    @patch("repositories.services.ai_analysis_service.time.sleep")
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_rate_limit_respects_retry_after_and_retries_once(
        self,
        http_client_factory,
        sleep,
    ):
        limited = Mock(status_code=429, headers={"Retry-After": "0"})
        success = Mock(status_code=200)
        success.json.return_value = {
            "choices": [
                {
                    "message": {
                        "content": json.dumps(
                            {
                                "purpose": "A small Dart app.",
                                "main_functionality": ["Runs an app."],
                                "technologies_used": ["Dart"],
                                "overall_structure": [],
                                "important_observations": [],
                            }
                        )
                    }
                }
            ]
        }
        client = http_client_factory.return_value
        client.post.side_effect = [limited, success]

        result = AIAnalysisService().generate("summary", AI_CONTEXT)

        self.assertEqual(result["provider"], "Groq AI")
        self.assertEqual(client.post.call_count, 2)
        sleep.assert_called_once_with(0.0)

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="",
    )
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_timeout_returns_clear_provider_failure(self, http_client_factory):
        http_client_factory.return_value.post.side_effect = httpx.ReadTimeout(
            "sensitive network detail"
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        self.assertIn("request timeout", response.data["fallback_message"])
        self.assertNotIn("sensitive network detail", response.data["fallback_message"])

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=2,
        GEMINI_API_KEY="",
    )
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_authentication_errors_are_not_retried(self, http_client_factory):
        http_client_factory.return_value.post.return_value = Mock(
            status_code=401,
            headers={},
        )

        response = self.client.post(
            "/api/ai/summary/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Deterministic Analysis")
        http_client_factory.return_value.post.assert_called_once()
        self.assertEqual(
            AIAnalysisService().provider_health()["providers"][0]["status"],
            "ready",
        )

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="",
        AI_PROVIDER_FAILURE_THRESHOLD=2,
        AI_PROVIDER_COOLDOWN_SECONDS=60,
    )
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_repeated_failures_temporarily_open_provider_circuit(
        self,
        http_client_factory,
    ):
        http_client_factory.return_value.post.return_value = Mock(
            status_code=503,
            headers={},
        )

        for index in range(3):
            context = {
                **AI_CONTEXT,
                "repository": {
                    **AI_CONTEXT["repository"],
                    "description": f"repository variant {index}",
                },
            }
            response = self.client.post(
                "/api/ai/summary/",
                {"context": context},
                format="json",
            )
            self.assertEqual(response.status_code, status.HTTP_200_OK)
            self.assertEqual(
                response.data["provider"],
                "Deterministic Analysis",
            )

        self.assertEqual(http_client_factory.return_value.post.call_count, 2)
        self.assertEqual(
            AIAnalysisService().provider_health()["providers"][0]["status"],
            "cooling_down",
        )

        context = {
            **AI_CONTEXT,
            "repository": {
                **AI_CONTEXT["repository"],
                "description": "request during cooldown",
            },
        }
        response = self.client.post(
            "/api/ai/summary/",
            {"context": context},
            format="json",
        )
        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(http_client_factory.return_value.post.call_count, 2)

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_gemini_success_returns_ai_result(self, gemini_client_factory):
        gemini_client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "purpose": "A Gemini-generated repository summary.",
                    "main_functionality": ["Provides repository analysis."],
                    "technologies_used": ["Dart"],
                    "overall_structure": [],
                    "important_observations": [],
                }
            )
        )

        result = AIAnalysisService().generate("summary", AI_CONTEXT)

        self.assertEqual(result["provider"], "Gemini AI")
        self.assertEqual(result["analysis_status"], "completed")
        gemini_client_factory.return_value.models.generate_content.assert_called_once()
        http_options = gemini_client_factory.call_args.kwargs["http_options"]
        self.assertEqual(http_options.retry_options.attempts, 1)

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
        AI_PROVIDER_FAILURE_THRESHOLD=1,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_gemini_429_sets_a_provider_specific_retry_window(
        self,
        gemini_client_factory,
    ):
        error = APIError(429, {"error": {"message": "private provider detail"}})
        error.response = Mock(headers={"Retry-After": "30"})
        gemini_client_factory.return_value.models.generate_content.side_effect = error

        result = AIAnalysisService().generate("summary", AI_CONTEXT, force=True)
        health = AIAnalysisService().provider_health()

        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertEqual(health["providers"][1]["status"], "cooling_down")
        self.assertGreater(health["providers"][1]["retry_after_seconds"], 0)
        self.assertNotIn("private provider detail", result["fallback_message"])

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
        AI_PROVIDER_FAILURE_THRESHOLD=1,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_gemini_503_enters_a_temporary_cooldown(self, gemini_client_factory):
        gemini_client_factory.return_value.models.generate_content.side_effect = APIError(
            503,
            {"error": {"message": "private provider detail"}},
        )

        result = AIAnalysisService().generate("summary", AI_CONTEXT, force=True)

        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertEqual(
            AIAnalysisService().provider_health()["providers"][1]["status"],
            "cooling_down",
        )

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
        AI_PROVIDER_FAILURE_THRESHOLD=1,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_gemini_timeout_is_reported_without_internal_details(
        self,
        gemini_client_factory,
    ):
        gemini_client_factory.return_value.models.generate_content.side_effect = (
            httpx.ReadTimeout("private timeout detail")
        )

        result = AIAnalysisService().generate("summary", AI_CONTEXT, force=True)

        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertIn("request timeout", result["fallback_message"])
        self.assertNotIn("private timeout detail", result["fallback_message"])
        self.assertEqual(
            AIAnalysisService().provider_health()["providers"][1]["status"],
            "cooling_down",
        )

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_expired_cooldown_allows_provider_retry(self, gemini_client_factory):
        cache.set(
            "ai-provider-state:gemini",
            {
                "failure_count": 2,
                "reason": "temporarily unavailable",
                "cooldown_until": 0,
            },
            timeout=60,
        )
        gemini_client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "purpose": "A recovered Gemini provider.",
                    "main_functionality": ["Provides summaries."],
                    "technologies_used": ["Dart"],
                    "overall_structure": [],
                    "important_observations": [],
                }
            )
        )

        result = AIAnalysisService().generate("summary", AI_CONTEXT, force=True)

        self.assertEqual(result["provider"], "Gemini AI")
        gemini_client_factory.return_value.models.generate_content.assert_called_once()

    @override_settings(
        GEMINI_API_KEY="",
        GROQ_API_KEY="",
        GROQ_MODEL="",
        AI_PROVIDER_ORDER=("groq", "gemini"),
    )
    def test_missing_keys_are_reported_as_unconfigured(self):
        result = AIAnalysisService().generate("summary", AI_CONTEXT, force=True)
        health = AIAnalysisService().provider_health()

        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertIn("Missing configuration", result["fallback_message"])
        self.assertEqual(
            [provider["status"] for provider in health["providers"]],
            ["not_configured", "not_configured"],
        )

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_summary_and_readme_use_deterministic_fallback_when_gemini_fails(
        self,
        gemini_client_factory,
    ):
        gemini_client_factory.return_value.models.generate_content.side_effect = APIError(
            503,
            {"error": {"message": "private provider detail"}},
        )

        summary = AIAnalysisService().generate("summary", AI_CONTEXT, force=True)
        readme = AIAnalysisService().generate("readme", AI_CONTEXT, force=True)

        self.assertEqual(summary["provider"], "Deterministic Analysis")
        self.assertEqual(
            summary["purpose"],
            AI_CONTEXT["repository"]["description"],
        )
        self.assertEqual(readme["provider"], "Deterministic Analysis")
        self.assertIn("deterministic; evidence checked", readme["markdown"])

    @override_settings(
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
    )
    @patch("repositories.services.ai_analysis_service.genai.Client")
    def test_readme_generation_returns_labeled_gemini_output(
        self,
        gemini_client_factory,
    ):
        gemini_client_factory.return_value.models.generate_content.return_value = Mock(
            text=json.dumps(
                {
                    "description": "A verified README description.",
                    "features": [],
                    "project_structure": [],
                }
            )
        )

        response = self.client.post(
            "/api/ai/readme/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(response.data["provider"], "Gemini AI")
        self.assertEqual(response.data["analysis_status"], "completed")
        self.assertIn("A verified README description.", response.data["markdown"])

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="",
    )
    @patch.object(AIAnalysisService, "_request_groq")
    def test_concurrent_requests_do_not_issue_duplicate_provider_calls(
        self,
        request_groq,
    ):
        entered_request = Event()
        release_request = Event()

        def delayed_response(_prompt):
            entered_request.set()
            release_request.wait(timeout=5)
            return json.dumps(
                {
                    "purpose": "A concurrent repository summary.",
                    "main_functionality": ["Provides repository analysis."],
                    "technologies_used": ["Dart"],
                    "overall_structure": [],
                    "important_observations": [],
                }
            )

        request_groq.side_effect = delayed_response
        service = AIAnalysisService()
        with ThreadPoolExecutor(max_workers=1) as executor:
            first = executor.submit(
                service.generate,
                "summary",
                AI_CONTEXT,
                True,
            )
            self.assertTrue(entered_request.wait(timeout=2))
            second = service.generate("summary", AI_CONTEXT, force=True)
            release_request.set()
            first_result = first.result(timeout=5)

        self.assertEqual(first_result["provider"], "Groq AI")
        self.assertEqual(second["provider"], "Deterministic Analysis")
        request_groq.assert_called_once()
        self.assertEqual(
            AIAnalysisService().provider_health()["providers"][0]["status"],
            "ready",
        )

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=0,
        GEMINI_API_KEY="",
    )
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_malformed_groq_code_insights_use_deterministic_fallback(
        self,
        http_client_factory,
    ):
        response = Mock(status_code=200)
        response.json.return_value = {
            "choices": [{"message": {"content": "not JSON"}}]
        }
        http_client_factory.return_value.post.return_value = response

        result = AIAnalysisService().generate("code_insights", AI_CONTEXT)

        self.assertEqual(result["provider"], "Deterministic Analysis")
        self.assertEqual(result["insights"][0]["title"], "TODO comment")

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        AI_PROVIDER_ORDER=("groq",),
        AI_PROVIDER_MAX_RETRIES=0,
    )
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_completed_ai_result_is_cached_to_prevent_duplicate_requests(
        self,
        http_client_factory,
    ):
        response = Mock(status_code=200)
        response.json.return_value = {
            "choices": [
                {
                    "message": {
                        "content": json.dumps(
                            {
                                "purpose": "A small Dart app.",
                                "main_functionality": ["Runs an app."],
                                "technologies_used": ["Dart"],
                                "overall_structure": [],
                                "important_observations": [],
                            }
                        )
                    }
                }
            ]
        }
        client = http_client_factory.return_value
        client.post.return_value = response
        service = AIAnalysisService()

        first = service.generate("summary", AI_CONTEXT)
        second = service.generate("summary", AI_CONTEXT)

        self.assertEqual(first, second)
        client.post.assert_called_once()

    @override_settings(
        GROQ_API_KEY="groq-test-key",
        GROQ_MODEL="account-selected-test-model",
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
        AI_PROVIDER_MAX_RETRIES=0,
        AI_PROVIDER_FAILURE_THRESHOLD=1,
    )
    @patch.object(AIAnalysisService, "_deterministic_fallback", return_value=None)
    @patch("repositories.services.ai_analysis_service.genai.Client")
    @patch("repositories.services.ai_analysis_service.httpx.Client")
    def test_all_provider_failures_return_safe_retry_information(
        self,
        http_client_factory,
        gemini_client_factory,
        _fallback,
    ):
        http_client_factory.return_value.post.return_value = Mock(
            status_code=503,
            headers={},
        )
        gemini_client_factory.return_value.models.generate_content.side_effect = APIError(
            503,
            {"error": {"message": "must not be exposed"}},
        )

        response = self.client.post(
            "/api/ai/file-documentation/",
            {"context": AI_CONTEXT},
            format="json",
        )

        self.assertEqual(response.status_code, status.HTTP_503_SERVICE_UNAVAILABLE)
        self.assertEqual(response.data["providers_attempted"], ["groq", "gemini"])
        self.assertGreater(response.data["retry_after_seconds"], 0)
        self.assertEqual(response.headers["Retry-After"], str(response.data["retry_after_seconds"]))
        self.assertIn("Groq", response.data["detail"])
        self.assertIn("Gemini", response.data["detail"])
        self.assertNotIn("must not be exposed", str(response.data))

    @override_settings(
        GROQ_API_KEY="",
        GROQ_MODEL="",
        GEMINI_API_KEY="gemini-test-key",
        AI_PROVIDER_ORDER=("gemini",),
    )
    def test_provider_health_endpoint_does_not_expose_credentials(self):
        response = self.client.get("/api/ai/providers/health/")

        self.assertEqual(response.status_code, status.HTTP_200_OK)
        self.assertEqual(
            response.data["providers"][1]["status"],
            "ready",
        )
        self.assertNotIn("gemini-test-key", str(response.data))
