from django.urls import path

from .views import AnalysisDetailView, AnalysisListCreateView, health_check


urlpatterns = [
    path("health/", health_check, name="health"),
    path("analyses/", AnalysisListCreateView.as_view(), name="analysis-list"),
    path(
        "analyses/<int:pk>/",
        AnalysisDetailView.as_view(),
        name="analysis-detail",
    ),
]
