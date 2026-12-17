import json

from rest_framework import serializers

from .serializers import (
    ArchitectureInsightSerializer,
    FindingSerializer,
    LanguageDistributionSerializer,
    StrictSerializer,
    TechnologySerializer,
)


class RepositoryContextSerializer(StrictSerializer):
    name = serializers.CharField(max_length=255, allow_blank=False)
    full_name = serializers.CharField(max_length=255, required=False, default="")
    url = serializers.URLField(
        max_length=2048,
        required=False,
        allow_blank=True,
        default="",
    )
    description = serializers.CharField(
        max_length=2000,
        required=False,
        allow_blank=True,
        default="",
    )
    stars = serializers.IntegerField(min_value=0, required=False, default=0)
    forks = serializers.IntegerField(min_value=0, required=False, default=0)


class SourceContextSerializer(StrictSerializer):
    file_path = serializers.CharField(max_length=1024)
    snippet = serializers.CharField(max_length=3000, allow_blank=False)
    line_start = serializers.IntegerField(min_value=1, required=False, default=1)


class AIAnalysisContextSerializer(StrictSerializer):
    repository = RepositoryContextSerializer()
    detected_technologies = TechnologySerializer(
        many=True,
        required=False,
        default=list,
        max_length=30,
    )
    language_distribution = LanguageDistributionSerializer(
        many=True,
        required=False,
        default=list,
        max_length=30,
    )
    file_paths = serializers.ListField(
        child=serializers.CharField(max_length=1024),
        required=False,
        default=list,
        max_length=80,
    )
    code_metrics = serializers.DictField(
        child=serializers.IntegerField(min_value=0),
        required=False,
        default=dict,
    )
    analysis_findings = FindingSerializer(
        many=True,
        required=False,
        default=list,
        max_length=100,
    )
    technical_debt_findings = FindingSerializer(
        many=True,
        required=False,
        default=list,
        max_length=100,
    )
    architecture_insights = ArchitectureInsightSerializer(
        many=True,
        required=False,
        default=list,
        max_length=50,
    )
    source_context = SourceContextSerializer(
        many=True,
        required=False,
        default=list,
        max_length=12,
    )
    configuration_context = SourceContextSerializer(
        many=True,
        required=False,
        default=list,
        max_length=4,
    )

    def validate(self, attrs):
        repository = attrs["repository"]
        has_evidence = any(
            (
                repository["description"],
                attrs["detected_technologies"],
                attrs["language_distribution"],
                attrs["file_paths"],
                attrs["analysis_findings"],
                attrs["technical_debt_findings"],
                attrs["architecture_insights"],
                attrs["source_context"],
                attrs["configuration_context"],
            )
        )
        if not has_evidence:
            raise serializers.ValidationError(
                "Provide repository description, files, technologies, "
                "or existing analysis findings."
            )

        if (
            sum(
                len(item["snippet"].encode("utf-8"))
                for item in attrs["source_context"]
            )
            > 36000
        ):
            raise serializers.ValidationError(
                {"source_context": "Source snippets exceed the 36 KB limit."}
            )
        if (
            sum(
                len(item["snippet"].encode("utf-8"))
                for item in attrs["configuration_context"]
            )
            > 6000
        ):
            raise serializers.ValidationError(
                {
                    "configuration_context": (
                        "Configuration snippets exceed the 6 KB limit."
                    )
                }
            )
        return attrs


class AIAnalysisRequestSerializer(StrictSerializer):
    context = AIAnalysisContextSerializer()

    def validate(self, attrs):
        if len(
            json.dumps(self.initial_data, ensure_ascii=True).encode("utf-8")
        ) > 50000:
            raise serializers.ValidationError(
                "AI analysis context exceeds the 50 KB request limit."
            )
        return attrs


class SummaryResponseSerializer(StrictSerializer):
    purpose = serializers.CharField(max_length=2000)
    main_functionality = serializers.ListField(
        child=serializers.CharField(max_length=500),
        max_length=12,
    )
    technologies_used = serializers.ListField(
        child=serializers.CharField(max_length=200),
        max_length=30,
    )
    overall_structure = serializers.ListField(
        child=serializers.DictField(
            child=serializers.CharField(max_length=1000),
        ),
        max_length=20,
    )
    important_observations = serializers.ListField(
        child=serializers.CharField(max_length=1000),
        max_length=12,
    )


class CodeInsightExplanationSerializer(StrictSerializer):
    finding_index = serializers.IntegerField(min_value=0)
    explanation = serializers.CharField(max_length=1500)
    why_it_matters = serializers.CharField(max_length=1000)
    consequences = serializers.CharField(max_length=1000)
    recommended_fix = serializers.CharField(max_length=1000)
    priority = serializers.ChoiceField(choices=["Low", "Medium", "High", "Critical"])


class SourceCodeFindingSerializer(StrictSerializer):
    title = serializers.CharField(max_length=200)
    description = serializers.CharField(max_length=1500)
    file_path = serializers.CharField(max_length=1024)
    line_number = serializers.IntegerField(min_value=1)
    severity = serializers.ChoiceField(choices=["info", "warning", "critical"])
    evidence_status = serializers.ChoiceField(
        choices=["observation", "potential"],
    )
    why_it_matters = serializers.CharField(max_length=1000)
    recommended_improvement = serializers.CharField(max_length=1000)
    evidence = serializers.CharField(max_length=500)


class RecommendationSerializer(StrictSerializer):
    title = serializers.CharField(max_length=200)
    explanation = serializers.CharField(max_length=1500)
    priority = serializers.ChoiceField(choices=["Low", "Medium", "High", "Critical"])
    suggested_action = serializers.CharField(max_length=1000)
    evidence = serializers.ListField(
        child=serializers.CharField(max_length=500),
        max_length=5,
    )


class RecommendationsResponseSerializer(StrictSerializer):
    recommendations = RecommendationSerializer(many=True, max_length=12)


class CodeInsightsResponseSerializer(StrictSerializer):
    repository_explanation = serializers.CharField(max_length=2000)
    insights = CodeInsightExplanationSerializer(many=True, max_length=100)
    source_findings = SourceCodeFindingSerializer(many=True, max_length=12)
    recommendations = RecommendationSerializer(many=True, max_length=8)


class EvidenceItemSerializer(StrictSerializer):
    title = serializers.CharField(max_length=200)
    description = serializers.CharField(max_length=1000)
    evidence = serializers.CharField(max_length=1000)
    evidence_status = serializers.ChoiceField(
        choices=["verified", "assumption"],
    )


class ArchitectureFolderSerializer(StrictSerializer):
    path = serializers.CharField(max_length=1024)
    responsibility = serializers.CharField(max_length=1000)
    evidence = serializers.CharField(max_length=1000)
    evidence_status = serializers.ChoiceField(
        choices=["verified", "assumption"],
    )


class ArchitectureResponseSerializer(StrictSerializer):
    detected_architecture = serializers.CharField(max_length=1500)
    folders = ArchitectureFolderSerializer(many=True, max_length=20)
    framework_usage = EvidenceItemSerializer(many=True, max_length=20)
    api_database_indicators = EvidenceItemSerializer(many=True, max_length=20)
    potential_improvements = RecommendationSerializer(many=True, max_length=8)


class ReadmeResponseSerializer(StrictSerializer):
    description = serializers.CharField(max_length=2000)
    features = serializers.ListField(
        child=serializers.CharField(max_length=500),
        max_length=20,
    )
    project_structure = serializers.ListField(
        child=ArchitectureFolderSerializer(),
        max_length=20,
    )


class FileDocumentationResponseSerializer(StrictSerializer):
    purpose = serializers.CharField(max_length=1500)
    responsibilities = serializers.ListField(
        child=serializers.CharField(max_length=500),
        max_length=12,
    )
    important_logic = serializers.ListField(
        child=serializers.CharField(max_length=1000),
        max_length=12,
    )
    connections = serializers.ListField(
        child=serializers.CharField(max_length=500),
        max_length=12,
    )
    improvement_suggestions = serializers.ListField(
        child=serializers.CharField(max_length=1000),
        max_length=8,
    )
