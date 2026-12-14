import re


MAX_SELECTED_FILES = 6
MAX_FILE_CHARS = 1500
MAX_TOTAL_CHARS = 9000
MAX_CONFIGURATION_FILES = 4
MAX_CONFIGURATION_CHARS = 1000

_SOURCE_EXTENSIONS = {
    ".c",
    ".cc",
    ".cpp",
    ".cs",
    ".css",
    ".dart",
    ".go",
    ".h",
    ".hpp",
    ".html",
    ".java",
    ".js",
    ".jsx",
    ".kt",
    ".kts",
    ".mjs",
    ".php",
    ".py",
    ".rb",
    ".rs",
    ".sass",
    ".scss",
    ".sh",
    ".sql",
    ".swift",
    ".ts",
    ".tsx",
    ".vue",
    ".svelte",
}
_SAFE_CONFIG_NAMES = {
    "angular.json",
    "build.gradle",
    "build.gradle.kts",
    "cargo.toml",
    "composer.json",
    "dockerfile",
    "firebase.json",
    "go.mod",
    "next.config.js",
    "next.config.mjs",
    "next.config.ts",
    "package.json",
    "pipfile",
    "pom.xml",
    "pubspec.yaml",
    "pyproject.toml",
    "requirements.txt",
    "tailwind.config.js",
    "tailwind.config.ts",
    "vite.config.js",
    "vite.config.ts",
}
_EXCLUDED_DIRECTORIES = {
    ".dart_tool",
    ".git",
    ".next",
    ".venv",
    "__pycache__",
    "build",
    "coverage",
    "dist",
    "generated",
    "node_modules",
    "out",
    "pods",
    "target",
    "vendor",
}
_EXCLUDED_SUFFIXES = (
    ".freezed.dart",
    ".g.dart",
    ".min.css",
    ".min.js",
    ".lock",
)
_SENSITIVE_PATH_PART = re.compile(
    r"(^|[._-])(secret|credentials?|tokens?|private|keystore)([._-]|$)",
    re.IGNORECASE,
)
_ASSIGNMENT_SECRET = re.compile(
    r"""(?ix)
    (?P<prefix>
        \b(?:api[_-]?key|client[_-]?secret|
        secret[_-]?(?:access[_-]?)?key|password|passwd|
        (?:access|auth|refresh|github)?[_-]?token|private[_-]?key)\b\s*[:=]\s*
    )
    (?P<value>
        [^\r\n]*
    )
    """
)
_BEARER_SECRET = re.compile(r"(?i)\bBearer\s+[A-Za-z0-9._~+/=-]{12,}")
_AUTH_SCHEME_SECRET = re.compile(
    r"(?i)\bAuthorization\s*[:=]\s*['\"]?(?:Token|Basic)\s+[A-Za-z0-9+/=_-]{12,}"
)
_GITHUB_TOKEN = re.compile(r"\bgh[pousr]_[A-Za-z0-9]{20,}\b")
_AWS_ACCESS_KEY = re.compile(r"\bAKIA[0-9A-Z]{16}\b")
_GOOGLE_API_KEY = re.compile(r"\bAIza[0-9A-Za-z_-]{35}\b")
_PREFIXED_SECRET = re.compile(
    r"\b(?:sk_live_|rk_live_|sk-)[A-Za-z0-9_-]{20,}\b"
)
_JWT = re.compile(
    r"\beyJ[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\.[A-Za-z0-9_-]{8,}\b"
)
_DATABASE_CREDENTIALS = re.compile(
    r"(?i)\b(?:postgres(?:ql)?|mysql|mongodb(?:\+srv)?)://"
    r"[^/\s:@]+:[^/\s@]+@"
)
_LONG_SECRET_LINE = re.compile(
    r"(?m)^[ \t]*[A-Za-z0-9+/=_-]{64,}[ \t\r]*$"
)
_PRIVATE_KEY_BLOCK = re.compile(
    r"-----BEGIN [^-]*PRIVATE KEY-----.*?"
    r"(?:-----END [^-]*PRIVATE KEY-----|$)",
    re.DOTALL,
)


def _safe_path(path):
    normalized = path.replace("\\", "/").strip()
    if (
        not normalized
        or normalized.startswith("/")
        or "\x00" in normalized
        or any(ord(char) < 32 for char in normalized)
    ):
        return None
    parts = normalized.split("/")
    if (
        any(part in {"", ".", ".."} for part in parts)
        or ":" in parts[0]
    ):
        return None
    if any(part.lower() in _EXCLUDED_DIRECTORIES for part in parts):
        return None
    basename = parts[-1].lower()
    if (
        basename.startswith(".env")
        or basename.endswith(_EXCLUDED_SUFFIXES)
        or _SENSITIVE_PATH_PART.search(basename)
        or basename.endswith((".png", ".jpg", ".jpeg", ".gif", ".pdf", ".zip"))
    ):
        return None
    return "/".join(parts)


def _redact(text):
    text = _PRIVATE_KEY_BLOCK.sub(
        lambda match: "[redacted private key]"
        + "\n" * match.group().count("\n"),
        text,
    )
    text = _LONG_SECRET_LINE.sub("[redacted possible key material]", text)
    text = _ASSIGNMENT_SECRET.sub(
        lambda match: f"{match.group('prefix')}[redacted]",
        text,
    )
    text = _BEARER_SECRET.sub("Bearer [redacted]", text)
    text = _AUTH_SCHEME_SECRET.sub(
        "Authorization: [redacted]",
        text,
    )
    text = _GITHUB_TOKEN.sub("[redacted token]", text)
    text = _AWS_ACCESS_KEY.sub("[redacted token]", text)
    text = _GOOGLE_API_KEY.sub("[redacted token]", text)
    text = _PREFIXED_SECRET.sub("[redacted token]", text)
    text = _JWT.sub("[redacted token]", text)
    return _DATABASE_CREDENTIALS.sub("[redacted database credentials]@", text)


def _is_text(text):
    if "\x00" in text:
        return False
    if not text:
        return True
    non_text = sum(
        1 for char in text if ord(char) < 32 and char not in "\r\n\t\f"
    )
    return non_text / len(text) <= 0.01


def _priority(path, issue_paths):
    normalized = path.lower()
    basename = normalized.rsplit("/", 1)[-1]
    score = 0
    if normalized in issue_paths:
        score += 100
    if basename in {
        "main.dart",
        "main.py",
        "main.js",
        "main.ts",
        "index.js",
        "index.ts",
        "index.tsx",
        "app.js",
        "app.ts",
        "app.tsx",
        "server.js",
        "server.ts",
        "manage.py",
    }:
        score += 60
    if any(part in normalized for part in ("service", "api", "client", "auth")):
        score += 40
    if any(part in normalized for part in ("controller", "repository", "route")):
        score += 25
    if any(part in normalized for part in ("test", "spec", "fixture", "mock")):
        score -= 20
    return score


def prepare_source_context(context):
    """Select, bound, and redact source excerpts before they enter an AI prompt."""
    issue_paths = {
        finding["file_path"].replace("\\", "/").lower()
        for field in ("analysis_findings", "technical_debt_findings")
        for finding in context.get(field, [])
    }
    candidates = []
    seen = set()
    for item in context.get("source_context", []):
        path = _safe_path(item["file_path"])
        if (
            path is None
            or path.rsplit("/", 1)[-1].rsplit(".", 1)[-1].lower()
            not in {extension.lstrip(".") for extension in _SOURCE_EXTENSIONS}
            or path.lower() in seen
            or not _is_text(item["snippet"])
        ):
            continue
        snippet = _redact(item["snippet"])
        if not snippet.strip():
            continue
        start_line = max(1, item.get("line_start", 1))
        candidates.append(
            {
                "file_path": path,
                "line_start": start_line,
                "snippet": snippet[:MAX_FILE_CHARS],
            }
        )
        seen.add(path.lower())

    candidates.sort(
        key=lambda item: (
            -_priority(item["file_path"], issue_paths),
            item["file_path"].lower(),
        )
    )
    selected = []
    total = 0
    for item in candidates:
        if len(selected) >= MAX_SELECTED_FILES or total >= MAX_TOTAL_CHARS:
            break
        remaining = MAX_TOTAL_CHARS - total
        snippet = item["snippet"][:remaining]
        if not snippet.strip():
            continue
        selected.append({**item, "snippet": snippet})
        total += len(snippet)

    configuration = []
    config_total = 0
    for item in context.get("configuration_context", []):
        path = _safe_path(item["file_path"])
        if path is None or path.rsplit("/", 1)[-1].lower() not in _SAFE_CONFIG_NAMES:
            continue
        remaining = MAX_CONFIGURATION_CHARS - config_total
        if remaining <= 0 or len(configuration) >= MAX_CONFIGURATION_FILES:
            break
        snippet = _redact(item["snippet"])[:remaining]
        if not _is_text(snippet) or not snippet.strip():
            continue
        configuration.append({"file_path": path, "snippet": snippet})
        config_total += len(snippet)

    prepared = dict(context)
    prepared["source_context"] = selected
    prepared["configuration_context"] = configuration
    return prepared
