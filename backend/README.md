# RepoMind API

Local Django REST API for persisting repository analysis summaries. Repository source files, configuration contents, GitHub tokens, and passwords are not accepted by the API.

## Run locally

From the repository root in PowerShell:

```powershell
py -3.13 -m venv backend\.venv
backend\.venv\Scripts\Activate.ps1
python -m pip install -r backend\requirements.txt
python backend\manage.py migrate
python backend\manage.py runserver 0.0.0.0:8000
```

For Flutter Web, the app connects to `http://localhost:8000/api/`. Django allows cross-origin requests in development mode. Android emulators use `http://10.0.2.2:8000/api/`.

The default Django key and permissive CORS configuration are for local development only. Set `DJANGO_SECRET_KEY` and `DJANGO_DEBUG=0` before any non-development deployment; configure production hosts and CORS explicitly.

## Endpoints

All responses use JSON except `DELETE`, which returns an empty `204`.

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/health/` | Health and API version |
| `POST` | `/api/analyses/` | Validate and save an analysis (`201`) |
| `GET` | `/api/analyses/` | List saved analyses, newest first |
| `GET` | `/api/analyses/{id}/` | Retrieve one complete analysis (`404` if missing) |
| `DELETE` | `/api/analyses/{id}/` | Delete one analysis (`204`, or `404` if missing) |

Invalid submissions return `400` with field-specific errors. Unrecognized fields are rejected, including source-code, token, or password fields.

### Example submission

```json
{
  "repository_url": "https://github.com/example/repo",
  "repository_name": "repo",
  "repository_full_name": "example/repo",
  "description": "Repository description",
  "stars": 12,
  "forks": 3,
  "detected_technologies": [
    {
      "name": "Dart",
      "category": "Languages",
      "evidence": ".dart source files",
      "matched_files": 2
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
    "file_analyses": []
  },
  "analysis_findings": [],
  "technical_debt_findings": [],
  "architecture_insights": []
}
```

The successful response contains the submitted analysis fields plus its database `id` and `created_at`.

Example response excerpt:

```json
{
  "id": 1,
  "repository_full_name": "example/repo",
  "code_health_score": 92,
  "created_at": "2026-12-13T10:00:00Z"
}
```

The endpoint also returns all submitted analysis fields; the excerpt omits them for brevity.

## Tests

```powershell
python backend\manage.py test repositories.tests
```
