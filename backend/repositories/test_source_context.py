from django.test import SimpleTestCase

from repositories.services.source_context import (
    MAX_FILE_CHARS,
    MAX_SELECTED_FILES,
    MAX_TOTAL_CHARS,
    prepare_source_context,
)


class SourceContextPreparationTests(SimpleTestCase):
    def test_selects_issue_and_application_files_within_strict_limits(self):
        context = {
            "analysis_findings": [
                {
                    "file_path": "src/ordinary.py",
                    "line_number": 2,
                }
            ],
            "source_context": [
                {
                    "file_path": f"src/file_{index}.py",
                    "snippet": "x" * 3000,
                }
                for index in range(12)
            ]
            + [
                {
                    "file_path": "src/ordinary.py",
                    "snippet": "issue code",
                },
                {
                    "file_path": "src/main.py",
                    "snippet": "entry code",
                },
            ],
            "configuration_context": [],
        }

        prepared = prepare_source_context(context)
        paths = [item["file_path"] for item in prepared["source_context"]]

        self.assertLessEqual(len(paths), MAX_SELECTED_FILES)
        self.assertEqual(paths[0], "src/ordinary.py")
        self.assertIn("src/main.py", paths)
        self.assertLessEqual(
            max(len(item["snippet"]) for item in prepared["source_context"]),
            MAX_FILE_CHARS,
        )
        self.assertLessEqual(
            sum(len(item["snippet"]) for item in prepared["source_context"]),
            MAX_TOTAL_CHARS,
        )

    def test_excludes_generated_binary_environment_and_credential_paths(self):
        candidates = [
            "src/app.py",
            "build/output.py",
            "src/generated/model.g.dart",
            "src/.env",
            "src/credentials.py",
            "src/archive.zip",
            "node_modules/pkg/index.js",
            "src/package-lock.json",
        ]
        context = {
            "analysis_findings": [],
            "source_context": [
                {"file_path": path, "snippet": "source"}
                for path in candidates
            ]
            + [{"file_path": "src/binary.py", "snippet": "source\x00binary"}],
            "configuration_context": [
                {"file_path": ".env", "snippet": "PASSWORD=secret"},
                {"file_path": "package.json", "snippet": '{"name":"ok"}'},
            ],
        }

        prepared = prepare_source_context(context)

        self.assertEqual(
            [item["file_path"] for item in prepared["source_context"]],
            ["src/app.py"],
        )
        self.assertEqual(
            [item["file_path"] for item in prepared["configuration_context"]],
            ["package.json"],
        )

    def test_redacts_credentials_tokens_and_private_key_blocks(self):
        private_key = (
            "-----BEGIN PRIVATE KEY-----\n"
            "private-material\n"
            "-----END PRIVATE KEY-----"
        )
        context = {
            "analysis_findings": [],
            "source_context": [
                {
                    "file_path": "src/client.py",
                    "snippet": (
                        'api_key = "private-api-value"\n'
                        'password="private-password"\n'
                        "Authorization: Bearer abcdefghijklmnopqrstuvwxyz\n"
                        "token = ghp_123456789012345678901234567890\n"
                        f"{'A' * 80}\n"
                        f"{private_key}"
                    ),
                }
            ],
            "configuration_context": [],
        }

        prepared = prepare_source_context(context)
        snippet = prepared["source_context"][0]["snippet"]

        for secret in (
            "private-api-value",
            "private-password",
            "abcdefghijklmnopqrstuvwxyz",
            "ghp_123456789012345678901234567890",
            "private-material",
            "A" * 80,
        ):
            self.assertNotIn(secret, snippet)
        self.assertIn("[redacted", snippet)
        self.assertEqual(
            snippet.count("\n"),
            (
                'api_key = "private-api-value"\n'
                'password="private-password"\n'
                "Authorization: Bearer abcdefghijklmnopqrstuvwxyz\n"
                "token = ghp_123456789012345678901234567890\n"
                f"{'A' * 80}\n"
                f"{private_key}"
            ).count("\n"),
        )

    def test_empty_source_context_is_safe(self):
        prepared = prepare_source_context(
            {
                "analysis_findings": [],
                "source_context": [],
                "configuration_context": [],
            }
        )

        self.assertEqual(prepared["source_context"], [])
        self.assertEqual(prepared["configuration_context"], [])
