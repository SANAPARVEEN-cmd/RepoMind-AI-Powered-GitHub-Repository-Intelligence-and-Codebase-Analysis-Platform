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


class AnalysisListCreateView(generics.ListCreateAPIView):
    queryset = RepositoryAnalysis.objects.all()
    serializer_class = RepositoryAnalysisSerializer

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


def _save_ai_insights(analysis, context):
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
        )
    except (AIConfigurationError, AIProviderError, AIMalformedResponseError) as error:
        analysis.ai_insights_status = "unavailable"
        analysis.ai_insights_error = str(error)[:500]
        analysis.save(
            update_fields=["ai_insights_status", "ai_insights_error"]
        )
        return error

    analysis.ai_insights = insights
    analysis.ai_insights_status = "completed"
    analysis.ai_insights_error = ""
    analysis.save(
        update_fields=[
            "ai_insights",
            "ai_insights_status",
            "ai_insights_error",
        ]
    )
    return None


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
        return Response({"detail": str(error)}, status=503)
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
    )
    if error is not None:
        return Response(
            {
                "detail": str(error),
                "ai_insights_status": analysis.ai_insights_status,
                "ai_insights_error": analysis.ai_insights_error,
            },
            status=503 if isinstance(error, (AIConfigurationError, AIProviderError)) else 502,
        )
    return Response(RepositoryAnalysisSerializer(analysis).data)
