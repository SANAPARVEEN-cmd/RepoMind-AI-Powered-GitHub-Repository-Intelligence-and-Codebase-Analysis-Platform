from django.core.validators import MaxValueValidator
from django.db import models


class RepositoryAnalysis(models.Model):
    repository_url = models.URLField(max_length=2048)
    repository_name = models.CharField(max_length=255)
    repository_full_name = models.CharField(max_length=255)
    description = models.TextField(blank=True)
    stars = models.PositiveIntegerField(default=0)
    forks = models.PositiveIntegerField(default=0)
    detected_technologies = models.JSONField(default=list)
    language_distribution = models.JSONField(default=list)
    code_health_score = models.PositiveSmallIntegerField(
        null=True,
        blank=True,
        validators=[MaxValueValidator(100)],
    )
    code_metrics = models.JSONField(default=dict)
    analysis_findings = models.JSONField(default=list)
    technical_debt_findings = models.JSONField(default=list)
    architecture_insights = models.JSONField(default=list)
    ai_insights = models.JSONField(default=dict)
    ai_insights_status = models.CharField(
        max_length=16,
        choices=[
            ("pending", "Pending"),
            ("completed", "Completed"),
            ("unavailable", "Unavailable"),
        ],
        default="unavailable",
    )
    ai_insights_error = models.CharField(max_length=500, blank=True)
    created_at = models.DateTimeField(auto_now_add=True)

    class Meta:
        ordering = ["-created_at", "-id"]

    def __str__(self):
        return self.repository_full_name
