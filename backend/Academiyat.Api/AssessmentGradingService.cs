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
    private const long MaxContentDocumentBytes = 5 * 1024 * 1024;
    private const int MaxAssessmentQuestions = 500;
    private const int MaxQuestionOptions = 100;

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
            if (stream.Length > MaxContentDocumentBytes)
                return (null, "content_document_too_large");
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
            || !root.TryGetProperty("id", out var levelIdValue)
            || levelIdValue.ValueKind != JsonValueKind.String
            || !string.Equals(levelIdValue.GetString(), levelId, StringComparison.Ordinal)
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
            if (stream.Length > MaxContentDocumentBytes)
                return (null, "content_document_too_large");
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
            || !root.TryGetProperty("id", out var courseIdValue)
            || courseIdValue.ValueKind != JsonValueKind.String
            || !string.Equals(courseIdValue.GetString(), courseId, StringComparison.Ordinal)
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
        // Bound untrusted submission work before normalization, set creation, or grading.
        // These limits prevent oversized answer payloads from consuming disproportionate CPU/memory.
        if (answers is null || answers.Count > 500
            || answers.Any(pair => string.IsNullOrWhiteSpace(pair.Key)
                || pair.Key.Length > 80 || pair.Value is null
                || pair.Value.Length > 20
                || pair.Value.Any(value => value is null || value.Length > 2048)))
            return (null, "invalid_answers");

        var submittedTextLength = 0L;
        foreach (var pair in answers)
        {
            foreach (var value in pair.Value)
            {
                submittedTextLength += value.Length;
                if (submittedTextLength > 65_536)
                    return (null, "invalid_answers");
            }
        }

        if (!root.TryGetProperty("assessments", out var assessments)
            || assessments.ValueKind != JsonValueKind.Array)
            return (null, "assessment_not_found");

        var assessment = assessments.EnumerateArray().FirstOrDefault(item =>
            item.ValueKind == JsonValueKind.Object
            && TryGetString(item, "id", out var id)
            && id == assessmentId);
        if (assessment.ValueKind != JsonValueKind.Object)
            return (null, "assessment_not_found");
        if (!TryGetString(assessment, "status", out var status) || status != "published"
            || !TryGetString(assessment, "reviewStatus", out var reviewStatus)
            || reviewStatus != "approved")
            return (null, "assessment_not_published");
        if (!assessment.TryGetProperty("questions", out var questions)
            || questions.ValueKind != JsonValueKind.Array
            || questions.GetArrayLength() == 0)
            return (null, "assessment_has_no_questions");
        if (questions.GetArrayLength() > MaxAssessmentQuestions)
            return (null, "assessment_has_too_many_questions");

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
                || !TryGetString(question, "id", out var questionId)
                || !SafeId.IsMatch(questionId))
                return (null, "invalid_assessment_question");
            if (!questionIds.Add(questionId))
                return (null, "duplicate_question_id");

            var required = true;
            if (question.TryGetProperty("required", out var requiredValue))
            {
                if (requiredValue.ValueKind is not (JsonValueKind.True or JsonValueKind.False))
                    return (null, "invalid_question_required_flag");
                required = requiredValue.GetBoolean();
            }

            var hasAnswer = answers.TryGetValue(questionId, out var submittedValues)
                && submittedValues.Any(value => !string.IsNullOrWhiteSpace(value));
            var points = 1m;
            if (question.TryGetProperty("points", out var pointsValue)
                && (pointsValue.ValueKind != JsonValueKind.Number
                    || !pointsValue.TryGetDecimal(out points) || points < 0))
                return (null, "invalid_question_points");
            if (maximum > decimal.MaxValue - points)
                return (null, "invalid_assessment_score");
            maximum += points;

            var questionType = "single_choice";
            if (question.TryGetProperty("type", out var typeElement))
            {
                if (typeElement.ValueKind != JsonValueKind.String)
                    return (null, "invalid_question_type");
                questionType = typeElement.GetString() ?? string.Empty;
            }

            if (questionType == "short_answer")
            {
                if (!question.TryGetProperty("correctTextAnswers", out var textAnswers)
                    || textAnswers.ValueKind != JsonValueKind.Array
                    || textAnswers.GetArrayLength() == 0)
                    return (null, "question_has_no_answer_key");

                var expected = new HashSet<string>(StringComparer.Ordinal);
                foreach (var item in textAnswers.EnumerateArray())
                {
                    if (item.ValueKind != JsonValueKind.String)
                        return (null, "invalid_answer_key");
                    var normalized = NormalizeAnswer(item.GetString() ?? string.Empty);
                    if (normalized.Length > 0) expected.Add(normalized);
                }
                if (expected.Count == 0)
                    return (null, "question_has_no_answer_key");

                if (hasAnswer)
                {
                    var suppliedText = submittedValues!;
                    if (suppliedText.Length != 1)
                        return (null, "short_answer_accepts_one_answer");
                    if (expected.Contains(NormalizeAnswer(suppliedText[0])))
                        score += points;
                }
                if (required && !hasAnswer)
                    return (null, "required_question_unanswered");
                continue;
            }

            if (questionType is not ("single_choice" or "multiple_choice" or "true_false"))
                return (null, "unsupported_question_type");
            if (!question.TryGetProperty("options", out var options)
                || options.ValueKind != JsonValueKind.Array)
                return (null, "choice_question_requires_two_options");
            if (options.GetArrayLength() > MaxQuestionOptions)
                return (null, "question_has_too_many_options");

            var validOptions = new HashSet<string>(StringComparer.Ordinal);
            foreach (var option in options.EnumerateArray())
            {
                if (option.ValueKind != JsonValueKind.Object
                    || !TryGetString(option, "id", out var optionId)
                    || !SafeId.IsMatch(optionId)
                    || !validOptions.Add(optionId))
                    return (null, "invalid_or_duplicate_options");
            }
            if (validOptions.Count < 2)
                return (null, "choice_question_requires_two_options");
            if (questionType == "true_false"
                && (validOptions.Count != 2
                    || !validOptions.Contains("true")
                    || !validOptions.Contains("false")))
                return (null, "true_false_requires_true_and_false_options");

            var correct = new HashSet<string>(StringComparer.Ordinal);
            if (question.TryGetProperty("correctOptionIds", out var correctIds))
            {
                if (correctIds.ValueKind != JsonValueKind.Array)
                    return (null, "invalid_answer_key");
                foreach (var item in correctIds.EnumerateArray())
                {
                    if (item.ValueKind != JsonValueKind.String
                        || !correct.Add(item.GetString() ?? string.Empty))
                        return (null, "invalid_answer_key");
                }
            }
            else if (question.TryGetProperty("correctOptionId", out var correctId))
            {
                if (correctId.ValueKind != JsonValueKind.String)
                    return (null, "invalid_answer_key");
                correct.Add(correctId.GetString() ?? string.Empty);
            }

            if (correct.Count == 0)
                return (null, "question_has_no_answer_key");
            if (correct.Any(optionId => !validOptions.Contains(optionId)))
                return (null, "answer_key_references_unknown_option");
            if ((questionType is "single_choice" or "true_false") && correct.Count != 1)
                return (null, "single_choice_requires_one_correct_option");

            if (hasAnswer)
            {
                var supplied = submittedValues!;
                if (supplied.Any(optionId => !validOptions.Contains(optionId)))
                    return (null, "invalid_answer_option");
                var suppliedSet = new HashSet<string>(supplied, StringComparer.Ordinal);
                if (suppliedSet.Count != supplied.Length)
                    return (null, "duplicate_answer_option");
                if (questionType == "single_choice" && supplied.Length > 1)
                    return (null, "single_choice_accepts_one_answer");
                if (suppliedSet.SetEquals(correct))
                    score += points;
            }
            if (required && !hasAnswer)
                return (null, "required_question_unanswered");
        }

        if (answers.Keys.Any(answerId => !questionIds.Contains(answerId)))
            return (null, "unknown_question_answer");
        if (maximum <= 0 || score > maximum)
            return (null, "invalid_assessment_score");

        var percentage = score / maximum * 100m;
        var safeAnswers = JsonSerializer.Serialize(answers);
        return (new AssessmentGrade(
            assessmentVersion, score, maximum, percentage >= threshold, threshold, safeAnswers), null);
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
