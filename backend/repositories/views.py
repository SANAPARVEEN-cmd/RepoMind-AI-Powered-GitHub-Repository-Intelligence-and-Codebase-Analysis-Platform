from django.utils import timezone
from rest_framework import generics
from rest_framework.decorators import api_view
from rest_framework.response import Response

from .models import RepositoryAnalysis
from .serializers import RepositoryAnalysisSerializer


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


class AnalysisDetailView(generics.RetrieveDestroyAPIView):
    queryset = RepositoryAnalysis.objects.all()
    serializer_class = RepositoryAnalysisSerializer
