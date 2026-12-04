using System.Text.Json;

namespace Academiyat.Api;

public sealed record AssessmentGrade(
    int AssessmentVersion,
    decimal Score,
    decimal MaxScore,
    bool Passed,
    decimal PassThresholdPercent,
    string AnswersJson);

public sealed class AssessmentGradingService(
    IWebHostEnvironment environment,
    IConfiguration configuration)
{
    private static readonly System.Text.RegularExpressions.Regex SafeId = new(
        "^[a-zA-Z0-9][a-zA-Z0-9_-]{0,79}$",
        System.Text.RegularExpressions.RegexOptions.Compiled);

    private string ContentRoot
    {
        get
        {
            var configured = configuration["Content:Root"];
            if (!string.IsNullOrWhiteSpace(configured)) return Path.GetFullPath(configured);
            var candidates = new[]
            {
                Path.Combine(environment.ContentRootPath, "content"),
                Path.GetFullPath(Path.Combine(environment.ContentRootPath, "..", "..", "content")),
                Path.GetFullPath(Path.Combine(AppContext.BaseDirectory, "..", "..", "..", "..", "..", "content"))
            };
            return candidates.FirstOrDefault(Directory.Exists) ?? candidates[0];
        }
    }

    public async Task<(AssessmentGrade? Grade, string? Error)> GradeLevelAssessmentAsync(
        string academyId, string courseId, string levelId, string assessmentId,
        Dictionary<string, string[]> answers, CancellationToken cancellationToken)
    {
        if (!SafeId.IsMatch(academyId) || !SafeId.IsMatch(courseId)
            || !SafeId.IsMatch(levelId) || !SafeId.IsMatch(assessmentId))
            return (null, "invalid_identifier");

        var path = Path.Combine(ContentRoot, "academies", academyId, "courses", courseId,
            "levels", $"{levelId}.json");
        if (!File.Exists(path)) return (null, "level_not_found");

        JsonDocument document;
        try
        {
            await using var stream = File.OpenRead(path);
            document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        }
        catch (JsonException)
        {
            return (null, "invalid_content_document");
        }
        using (document)
        {
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object
            || !root.TryGetProperty("status", out var levelStatus)
            || levelStatus.ValueKind != JsonValueKind.String
            || levelStatus.GetString() != "published"
            || !IsApproved(root))
            return (null, "level_not_published");

        return GradeAssessment(root, assessmentId, answers);
        }
    }

    public async Task<(AssessmentGrade? Grade, string? Error)> GradeCourseAssessmentAsync(
        string academyId, string courseId, string assessmentId,
        Dictionary<string, string[]> answers, CancellationToken cancellationToken)
    {
        if (!SafeId.IsMatch(academyId) || !SafeId.IsMatch(courseId) || !SafeId.IsMatch(assessmentId))
            return (null, "invalid_identifier");

        var path = Path.Combine(ContentRoot, "academies", academyId, "courses", courseId, "course.json");
        if (!File.Exists(path)) return (null, "course_not_found");

        JsonDocument document;
        try
        {
            await using var stream = File.OpenRead(path);
            document = await JsonDocument.ParseAsync(stream, cancellationToken: cancellationToken);
        }
        catch (JsonException)
        {
            return (null, "invalid_content_document");
        }
        using (document)
        {
        var root = document.RootElement;
        if (root.ValueKind != JsonValueKind.Object
            || !root.TryGetProperty("status", out var courseStatus)
            || courseStatus.ValueKind != JsonValueKind.String
            || courseStatus.GetString() != "published"
            || !root.TryGetProperty("visibility", out var visibility)
            || visibility.ValueKind != JsonValueKind.String
            || visibility.GetString() != "public"
            || !IsApproved(root))
            return (null, "course_not_published");

        return GradeAssessment(root, assessmentId, answers);
        }
    }

    private static (AssessmentGrade? Grade, string? Error) GradeAssessment(
        JsonElement root, string assessmentId, Dictionary<string, string[]> answers)
    {
        if (answers is null || answers.Any(pair => string.IsNullOrWhiteSpace(pair.Key) || pair.Value is null))
            return (null, "invalid_answers");
        if (!root.TryGetProperty("assessments", out var assessments)
            || assessments.ValueKind != JsonValueKind.Array)
            return (null, "assessment_not_found");
        var assessment = assessments.EnumerateArray().FirstOrDefault(item =>
            item.ValueKind == JsonValueKind.Object
            && TryGetString(item, "id", out var id)
            && id == assessmentId);
        if (assessment.ValueKind != JsonValueKind.Object) return (null, "assessment_not_found");
        if (!assessment.TryGetProperty("status", out var assessmentStatus)
            || assessmentStatus.ValueKind != JsonValueKind.String
            || assessmentStatus.GetString() != "published")
            return (null, "assessment_not_published");
        if (!assessment.TryGetProperty("questions", out var questions)
            || questions.ValueKind != JsonValueKind.Array
            || questions.GetArrayLength() == 0)
            return (null, "assessment_has_no_questions");

        var assessmentVersion = 1;
        if (assessment.TryGetProperty("version", out var version)
            && (!version.TryGetInt32(out assessmentVersion) || assessmentVersion < 1))
            return (null, "invalid_assessment_version");
        var threshold = 70m;
        if (assessment.TryGetProperty("passThresholdPercent", out var thresholdValue)
            && (!thresholdValue.TryGetDecimal(out threshold) || threshold is < 0 or > 100))
            return (null, "invalid_pass_threshold");
        decimal score = 0;
        decimal maximum = 0;
        var questionIds = new HashSet<string>(StringComparer.Ordinal);

        foreach (var question in questions.EnumerateArray())
        {
            if (question.ValueKind != JsonValueKind.Object
                || !question.TryGetProperty("id", out var questionIdElement)
                || questionIdElement.ValueKind != JsonValueKind.String)
                return (null, "invalid_assessment_question");
            var questionId = questionIdElement.GetString()!;
            if (!SafeId.IsMatch(questionId)) return (null, "invalid_assessment_question");
            if (!questionIds.Add(questionId)) return (null, "duplicate_question_id");

            var points = 1m;
            if (question.TryGetProperty("points", out var pointsValue)
                && (!pointsValue.TryGetDecimal(out points) || points < 0))
                return (null, "invalid_question_points");
            if (maximum > decimal.MaxValue - points)
                return (null, "invalid_assessment_score");
            maximum += points;
            var questionType = "single_choice";
            if (question.TryGetProperty("type", out var typeElement))
            {
                if (typeElement.ValueKind != JsonValueKind.String)
                    return (null, "invalid_question_type");
                questionType = typeElement.GetString()!;
            }
            if (questionType == "short_answer")
            {
                if (!question.TryGetProperty("correctTextAnswers", out var textAnswers)
                    || textAnswers.ValueKind != JsonValueKind.Array
                    || textAnswers.GetArrayLength() == 0)
                    return (null, "question_has_no_answer_key");
                var expected = textAnswers.EnumerateArray()
                    .Where(item => item.ValueKind == JsonValueKind.String)
                    .Select(item => NormalizeAnswer(item.GetString()!))
                    .ToHashSet(StringComparer.Ordinal);
                if (answers.TryGetValue(questionId, out var suppliedText)
                    && suppliedText.Length == 1
                    && suppliedText[0] is not null
                    && expected.Contains(NormalizeAnswer(suppliedText[0])))
                    score += points;
                continue;
            }
            if (questionType is not ("single_choice" or "multiple_choice"))
                return (null, "unsupported_question_type");
            var validOptions = new HashSet<string>(StringComparer.Ordinal);
            if (question.TryGetProperty("options", out var options)
                && options.ValueKind == JsonValueKind.Array)
            {
                foreach (var option in options.EnumerateArray())
                    if (option.ValueKind == JsonValueKind.Object
                        && option.TryGetProperty("id", out var optionId)
                        && optionId.ValueKind == JsonValueKind.String)
                        validOptions.Add(optionId.GetString()!);
            }
            if (question.TryGetProperty("options", out options)
                && options.ValueKind == JsonValueKind.Array
                && validOptions.Count != options.GetArrayLength())
                return (null, "invalid_or_duplicate_options");
            if (validOptions.Count < 2) return (null, "choice_question_requires_two_options");
            var correct = new HashSet<string>(StringComparer.Ordinal);
            if (question.TryGetProperty("correctOptionIds", out var correctIds)
                && correctIds.ValueKind == JsonValueKind.Array)
            {
                foreach (var item in correctIds.EnumerateArray())
                    if (item.ValueKind == JsonValueKind.String) correct.Add(item.GetString()!);
            }
            else if (question.TryGetProperty("correctOptionId", out var correctId)
                && correctId.ValueKind == JsonValueKind.String)
            {
                correct.Add(correctId.GetString()!);
            }

            if (correct.Count == 0) return (null, "question_has_no_answer_key");
            if (correct.Any(optionId => !validOptions.Contains(optionId)))
                return (null, "answer_key_references_unknown_option");
            if (questionType == "single_choice" && correct.Count != 1)
                return (null, "single_choice_requires_one_correct_option");
            if (answers.TryGetValue(questionId, out var supplied))
            {
                if (questionType == "single_choice" && supplied.Length > 1)
                    return (null, "single_choice_accepts_one_answer");
                if (supplied.Any(optionId => !validOptions.Contains(optionId)))
                    return (null, "invalid_answer_option");
                var suppliedSet = new HashSet<string>(supplied, StringComparer.Ordinal);
                if (suppliedSet.Count != supplied.Length)
                    return (null, "duplicate_answer_option");
                if (suppliedSet.SetEquals(correct)) score += points;
            }
        }
        if (answers.Keys.Any(answerId => !questionIds.Contains(answerId)))
            return (null, "unknown_question_answer");
        if (maximum <= 0) return (null, "invalid_assessment_score");

        var percentage = maximum <= 0 ? 0 : score / maximum * 100m;
        var passed = percentage >= threshold;
        var safeAnswers = JsonSerializer.Serialize(answers);
        return (new AssessmentGrade(assessmentVersion, score, maximum, passed, threshold, safeAnswers), null);
    }
    
    private static bool TryGetString(JsonElement element, string propertyName, out string value)
    {
        value = string.Empty;
        if (!element.TryGetProperty(propertyName, out var property)
            || property.ValueKind != JsonValueKind.String)
            return false;
        value = property.GetString() ?? string.Empty;
        return value.Length > 0;
    }

    private static string NormalizeAnswer(string value) =>
        string.Join(" ", value.Trim().Split((char[]?)null, StringSplitOptions.RemoveEmptyEntries))
            .ToUpperInvariant();

    private static bool IsApproved(JsonElement document) =>
        document.TryGetProperty("provenance", out var provenance)
        && provenance.ValueKind == JsonValueKind.Object
        && provenance.TryGetProperty("reviewStatus", out var status)
        && status.ValueKind == JsonValueKind.String
        && status.GetString() == "approved";
}
