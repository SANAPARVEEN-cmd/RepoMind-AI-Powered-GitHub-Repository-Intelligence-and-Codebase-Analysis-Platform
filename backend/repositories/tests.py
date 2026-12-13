from rest_framework import status
from rest_framework.test import APITestCase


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
