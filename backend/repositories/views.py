import math

from django.utils import timezone
from rest_framework import generics
from rest_framework.decorators import api_view
from rest_framework.response import Response

from .ai_serializers import AIAnalysisRequestSerializer
from .models import RepositoryAnalysis
from .serializers import RepositoryAnalysisSerializer
from .services.ai_analysis_service import (
    AIConfigurationError,
    AIMalformedResponseError,
    AIProviderError,
    AIAnalysisService,
)


@api_view(["GET"])
def health_check(request):
    return Response(
        {
            "status": "ok",
            "api_version": "1.0",
            "timestamp": timezone.now(),
        }
    )


@api_view(["GET"])
def ai_provider_health(request):
    return Response(AIAnalysisService().provider_health())


class AnalysisListCreateView(generics.ListCreateAPIView):
    serializer_class = RepositoryAnalysisSerializer

    def get_queryset(self):
        queryset = RepositoryAnalysis.objects.all()
        search = self.request.query_params.get("search", "").strip()
        status_filter = self.request.query_params.get("status", "").strip()
        sort = self.request.query_params.get("sort", "").strip()
        if search:
            queryset = queryset.filter(
                repository_full_name__icontains=search
            )
        if status_filter:
            queryset = queryset.filter(ai_insights_status=status_filter)
        if sort == "oldest":
            queryset = queryset.order_by("created_at", "id")
        elif sort == "health":
            queryset = queryset.order_by("-code_health_score", "-created_at")
        else:
            queryset = queryset.order_by("-created_at", "-id")
        return queryset

    def perform_create(self, serializer):
        ai_context = serializer.validated_data.pop("ai_context", None)
        analysis = serializer.save(
            ai_insights_status="pending" if ai_context is not None else "unavailable",
            ai_insights_error=(
                "" if ai_context is not None else "AI analysis was not requested."
            ),
        )
        if ai_context is not None:
            _save_ai_insights(analysis, ai_context)


class AnalysisDetailView(generics.RetrieveDestroyAPIView):
    queryset = RepositoryAnalysis.objects.all()
    serializer_class = RepositoryAnalysisSerializer


def _save_ai_insights(analysis, context, force=False):
    request_serializer = AIAnalysisRequestSerializer(
        data={"context": context}
    )
    if not request_serializer.is_valid():
        error = AIProviderError(
            "AI source context was rejected by the backend size or content limits."
        )
        analysis.ai_insights_status = "unavailable"
        analysis.ai_insights_error = str(error)
        analysis.save(
            update_fields=["ai_insights_status", "ai_insights_error"]
        )
        return error

    try:
        insights = AIAnalysisService().generate(
            "code_insights",
            request_serializer.validated_data["context"],
            force=force,
        )
    except (AIConfigurationError, AIProviderError, AIMalformedResponseError) as error:
        analysis.ai_insights_status = "unavailable"
        analysis.ai_insights_error = str(error)[:500]
        analysis.save(
            update_fields=["ai_insights_status", "ai_insights_error"]
        )
        return error

    analysis.ai_insights = insights
    is_fallback = insights.get("provider") == "Deterministic Analysis"
    analysis.ai_insights_status = "unavailable" if is_fallback else "completed"
    analysis.ai_insights_error = (
        insights.get("fallback_message", "") if is_fallback else ""
    )
    analysis.save(
        update_fields=[
            "ai_insights",
            "ai_insights_status",
            "ai_insights_error",
        ]
    )
    return None


def _provider_error_response(error):
    headers = {}
    response_data = {"detail": str(error)}
    if error.providers_attempted:
        response_data["providers_attempted"] = error.providers_attempted
    if error.retry_after is not None:
        retry_after = max(1, math.ceil(error.retry_after))
        response_data["retry_after_seconds"] = retry_after
        headers["Retry-After"] = str(retry_after)
    return Response(response_data, status=503, headers=headers)


@api_view(["POST"])
def ai_analysis(request, feature):
    serializer = AIAnalysisRequestSerializer(data=request.data)
    serializer.is_valid(raise_exception=True)

    try:
        result = AIAnalysisService().generate(
            feature,
            serializer.validated_data["context"],
        )
    except AIConfigurationError as error:
        return Response({"detail": str(error)}, status=503)
    except AIProviderError as error:
        return _provider_error_response(error)
    except AIMalformedResponseError as error:
        return Response({"detail": str(error)}, status=502)

    return Response(result)


@api_view(["POST"])
def retry_analysis_ai_insights(request, pk):
    try:
        analysis = RepositoryAnalysis.objects.get(pk=pk)
    except RepositoryAnalysis.DoesNotExist:
        return Response({"detail": "Analysis was not found."}, status=404)

    request_serializer = AIAnalysisRequestSerializer(data=request.data)
    request_serializer.is_valid(raise_exception=True)
    error = _save_ai_insights(
        analysis,
        request_serializer.validated_data["context"],
        force=True,
    )
    if error is not None:
        if isinstance(error, AIProviderError):
            return _provider_error_response(error)
        return Response(
            {
                "detail": str(error),
                "ai_insights_status": analysis.ai_insights_status,
                "ai_insights_error": analysis.ai_insights_error,
            },
            status=503 if isinstance(error, (AIConfigurationError, AIProviderError)) else 502,
        )
    return Response(RepositoryAnalysisSerializer(analysis).data)
