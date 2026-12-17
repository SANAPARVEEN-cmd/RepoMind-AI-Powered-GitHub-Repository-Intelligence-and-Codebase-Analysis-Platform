# RepoMind API

Local Django REST API for persisting repository analysis summaries. Bounded source excerpts may be sent transiently as part of AI analysis, but source and configuration contents, GitHub tokens, and passwords are never saved in analysis history.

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

## AI provider configuration

AI analysis tries Groq first through its OpenAI-compatible chat completions
endpoint, then Gemini if Groq is unavailable or returns invalid output. Django
reads provider credentials from environment variables; Flutter never receives
them. Settings load the root `.env` at Django startup (process environment
variables take precedence). In PowerShell, from the repository root:

```powershell
if (-not (Test-Path .env)) { Copy-Item .env.example .env }
python -m pip install -r backend\requirements.txt
$env:GROQ_API_KEY = "your_real_Groq_API_key"
$env:GROQ_MODEL = "a_current_model_enabled_for_your_Groq_account"
$env:GROQ_BASE_URL = "https://api.groq.com/openai/v1"
$env:GEMINI_API_KEY = "your_real_Gemini_API_key"
$env:GEMINI_MODEL = "gemini-2.5-flash"
python backend\manage.py runserver 0.0.0.0:8000
```

`GROQ_MODEL` must be set to a model currently available to your Groq account;
the application intentionally does not pin a model identifier that may become
unavailable. The default Groq API base URL is shown above. Gemini is optional
and acts as the secondary provider; configured Groq is always attempted first.
You can use the root `.env` file or environment variables. Do not commit `.env`
files.

When Flutter submits a repository analysis, the code-insights service batches
the selected excerpts and deterministic findings in one provider request. A
successful result identifies `Groq AI` or `Gemini AI`; if both providers fail,
the existing analyzer supplies a clearly labelled `Deterministic Analysis`
fallback with source findings, file/line references, recommendations, quality
signals, and architecture observations. This fallback is stored in history
without being represented as LLM output. The same service backs the
`/api/ai/code-insights/` endpoint; other AI actions remain on demand. Completed
AI responses are cached briefly to avoid duplicate calls. Deterministic
fallbacks are not cached, so Retry can contact providers again after a
cooldown. The explicit saved-analysis retry endpoint bypasses the result cache.

The backend accepts at most 12 candidate source excerpts (3,000 characters
each), selects up to 6 files, limits each selected excerpt to 1,500 characters
and all selected excerpts to 9,000 characters, and enforces a 50 KB serialized
request limit. It excludes generated, dependency, build, binary, environment,
lock, and credential files and redacts credential-like values before sending
prompts to either provider. Repository content is treated as untrusted input
and is never executed. Provider requests have connection/read timeouts, limited
transient retries, Retry-After handling, provider-specific exponential
cooldowns, and a single-flight request guard. Cooldowns expire automatically;
`GET /api/ai/providers/health/` reports ready, busy, cooling-down, and
unconfigured providers without exposing credentials. Source excerpts are not
stored in analysis history. AI status is returned as `pending`, `completed`,
or `unavailable`; deterministic analysis is retained if AI is unavailable.
Retry a failed AI stage using the original in-memory context:

```text
POST /api/analyses/{id}/ai-insights/retry/
```

AI endpoints return deterministic results with an explicit provider label when
that fallback is available. They return `503` when AI generation fails and no
deterministic fallback can be produced, and `400` for invalid request context:

| Method | Path | Purpose |
| --- | --- | --- |
| `POST` | `/api/ai/summary/` | Repository summary |
| `POST` | `/api/ai/code-insights/` | Existing finding explanations plus source-code insights |
| `POST` | `/api/ai/recommendations/` | Evidence-based improvement recommendations |
| `POST` | `/api/ai/architecture/` | Evidence-labelled architecture explanation |
| `POST` | `/api/ai/readme/` | Repository-specific README draft |
| `POST` | `/api/ai/file-documentation/` | Bounded explanation of one selected source excerpt |

These local endpoints do not implement user authentication or per-user
analysis ownership. Do not expose the development backend publicly until
authentication, authorization, production CORS/hosts, and ownership checks
are configured.

## Endpoints

All responses use JSON except `DELETE`, which returns an empty `204`.

| Method | Path | Purpose |
| --- | --- | --- |
| `GET` | `/api/health/` | Health and API version |
| `POST` | `/api/analyses/` | Validate and save deterministic analysis and optionally run AI (`201`) |
| `GET` | `/api/analyses/` | List saved analyses, newest first |
| `GET` | `/api/analyses/{id}/` | Retrieve one complete analysis (`404` if missing) |
| `POST` | `/api/analyses/{id}/ai-insights/retry/` | Retry AI insights without resubmitting deterministic analysis |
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
