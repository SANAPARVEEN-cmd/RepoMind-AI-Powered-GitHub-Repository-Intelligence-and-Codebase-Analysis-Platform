from django.db import migrations, models


class Migration(migrations.Migration):

    dependencies = [
        ("repositories", "0001_initial"),
    ]

    operations = [
        migrations.AddField(
            model_name="repositoryanalysis",
            name="ai_insights",
            field=models.JSONField(default=dict),
        ),
        migrations.AddField(
            model_name="repositoryanalysis",
            name="ai_insights_status",
            field=models.CharField(
                choices=[
                    ("pending", "Pending"),
                    ("completed", "Completed"),
                    ("unavailable", "Unavailable"),
                ],
                default="unavailable",
                max_length=16,
            ),
        ),
        migrations.AddField(
            model_name="repositoryanalysis",
            name="ai_insights_error",
            field=models.CharField(blank=True, max_length=500),
        ),
    ]
