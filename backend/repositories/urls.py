from django.urls import path

from .views import (
    AnalysisDetailView,
    AnalysisListCreateView,
    ai_analysis,
    health_check,
    retry_analysis_ai_insights,
)


urlpatterns = [
    path("health/", health_check, name="health"),
    path("ai/summary/", ai_analysis, {"feature": "summary"}, name="ai-summary"),
    path(
        "ai/code-insights/",
        ai_analysis,
        {"feature": "code_insights"},
        name="ai-code-insights",
    ),
    path(
        "ai/recommendations/",
        ai_analysis,
        {"feature": "recommendations"},
        name="ai-recommendations",
    ),
    path(
        "ai/architecture/",
        ai_analysis,
        {"feature": "architecture"},
        name="ai-architecture",
    ),
    path("ai/readme/", ai_analysis, {"feature": "readme"}, name="ai-readme"),
    path("analyses/", AnalysisListCreateView.as_view(), name="analysis-list"),
    path(
        "analyses/<int:pk>/",
        AnalysisDetailView.as_view(),
        name="analysis-detail",
    ),
    path(
        "analyses/<int:pk>/ai-insights/retry/",
        retry_analysis_ai_insights,
        name="analysis-ai-insights-retry",
    ),
]
