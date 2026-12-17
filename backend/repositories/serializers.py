from urllib.parse import urlparse

from rest_framework import serializers

from .models import RepositoryAnalysis


class StrictSerializerMixin:
    def to_internal_value(self, data):
        if hasattr(data, "keys"):
            unexpected = set(data.keys()) - set(self.fields.keys())
            if unexpected:
                raise serializers.ValidationError(
                    {
                        "non_field_errors": [
                            "Unexpected fields: "
                            + ", ".join(sorted(unexpected))
                        ]
                    }
                )
        return super().to_internal_value(data)


class StrictSerializer(StrictSerializerMixin, serializers.Serializer):
    pass


class TechnologySerializer(StrictSerializer):
    name = serializers.CharField(max_length=100)
    category = serializers.CharField(max_length=100)
    evidence = serializers.CharField(max_length=500)
    matched_files = serializers.IntegerField(min_value=0)


class LanguageDistributionSerializer(StrictSerializer):
    language = serializers.CharField(max_length=100)
    file_count = serializers.IntegerField(min_value=0)
    percentage = serializers.FloatField(min_value=0, max_value=100)


class FileMetricSerializer(StrictSerializer):
    file_path = serializers.CharField(max_length=1024)
    total_lines = serializers.IntegerField(min_value=0)
    code_lines = serializers.IntegerField(min_value=0)
    blank_lines = serializers.IntegerField(min_value=0)
    comment_lines = serializers.IntegerField(min_value=0)
    complexity_indicators = serializers.IntegerField(min_value=0)


class CodeMetricsSerializer(StrictSerializer):
    analyzed_files = serializers.IntegerField(min_value=0)
    total_lines = serializers.IntegerField(min_value=0)
    code_lines = serializers.IntegerField(min_value=0)
    blank_lines = serializers.IntegerField(min_value=0)
    comment_lines = serializers.IntegerField(min_value=0)
    todo_count = serializers.IntegerField(min_value=0)
    fixme_count = serializers.IntegerField(min_value=0)
    large_files_count = serializers.IntegerField(min_value=0)
    possible_secrets_count = serializers.IntegerField(min_value=0)
    file_analyses = FileMetricSerializer(many=True)


class FindingSerializer(StrictSerializer):
    title = serializers.CharField(max_length=200)
    description = serializers.CharField(max_length=2000)
    file_path = serializers.CharField(max_length=1024)
    line_number = serializers.IntegerField(min_value=1)
    severity = serializers.ChoiceField(
        choices=["info", "warning", "critical"],
    )


class ArchitectureInsightSerializer(StrictSerializer):
    title = serializers.CharField(max_length=200)
    status = serializers.CharField(max_length=100)
    description = serializers.CharField(max_length=2000)
    evidence = serializers.CharField(max_length=1000)


class RepositoryAnalysisSerializer(
    StrictSerializerMixin,
    serializers.ModelSerializer,
):
    ai_context = serializers.JSONField(
        write_only=True,
        required=False,
        allow_null=True,
    )
    detected_technologies = TechnologySerializer(many=True)
    language_distribution = LanguageDistributionSerializer(many=True)
    code_metrics = CodeMetricsSerializer()
    analysis_findings = FindingSerializer(many=True)
    technical_debt_findings = FindingSerializer(many=True)
    architecture_insights = ArchitectureInsightSerializer(many=True)

    class Meta:
        model = RepositoryAnalysis
        fields = [
            "id",
            "repository_url",
            "repository_name",
            "repository_full_name",
            "description",
            "stars",
            "forks",
            "detected_technologies",
            "language_distribution",
            "code_health_score",
            "code_metrics",
            "analysis_findings",
            "technical_debt_findings",
            "architecture_insights",
            "ai_insights",
            "ai_insights_status",
            "ai_insights_error",
            "ai_context",
            "created_at",
        ]
        read_only_fields = [
            "id",
            "ai_insights",
            "ai_insights_status",
            "ai_insights_error",
            "created_at",
        ]

    def validate_repository_url(self, value):
        if value.lower().endswith(".git"):
            value = value[:-4]
        parsed = urlparse(value)
        if (
            parsed.scheme != "https"
            or parsed.hostname not in {"github.com", "www.github.com"}
            or parsed.username is not None
            or parsed.password is not None
        ):
            raise serializers.ValidationError(
                "Enter a valid public GitHub repository URL."
            )

        segments = [segment for segment in parsed.path.split("/") if segment]
        if len(segments) != 2:
            raise serializers.ValidationError(
                "Enter the main repository URL, including owner and repository."
            )
        return value
