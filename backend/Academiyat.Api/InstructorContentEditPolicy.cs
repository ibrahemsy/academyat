using System.Text.Json.Nodes;

namespace Academiyat.Api;

/// <summary>
/// Restricts instructors to editing content that is still in draft/review,
/// based on both the persisted resource and the submitted replacement.
/// </summary>
public static class InstructorContentEditPolicy
{
    public static bool CanAttachMedia(
        JsonObject persistedLevel, string levelId, string? lessonId, string? unitId)
    {
        if (!string.IsNullOrWhiteSpace(unitId)) return false;
        var documentType = string.IsNullOrWhiteSpace(lessonId) ? "level" : "lesson";
        var targetId = documentType == "level" ? levelId : lessonId!;
        var persistedDocument = FindPersistedDocument(persistedLevel, documentType, targetId);
        if (persistedDocument is null) return false;

        // Media attachment does not change the editorial state. Preserve the
        // persisted review metadata when applying the same edit policy used by
        // content updates.
        var requestedDocument = new JsonObject
        {
            ["id"] = targetId,
            ["status"] = persistedDocument["status"]?.DeepClone(),
            ["reviewStatus"] = persistedDocument["reviewStatus"]?.DeepClone(),
            ["provenance"] = persistedDocument["provenance"]?.DeepClone()
        };
        return CanEditWithoutPublishing(persistedLevel, documentType, requestedDocument);
    }

    public static bool CanAddLesson(JsonObject persistedLevel, string levelId)
    {
        if (string.IsNullOrWhiteSpace(levelId)) return false;
        var requestedLevel = new JsonObject
        {
            ["id"] = levelId,
            ["status"] = persistedLevel["status"]?.DeepClone(),
            ["reviewStatus"] = persistedLevel["reviewStatus"]?.DeepClone(),
            ["provenance"] = persistedLevel["provenance"]?.DeepClone()
        };
        return CanEditWithoutPublishing(persistedLevel, "level", requestedLevel);
    }

    private static JsonObject? FindPersistedDocument(
        JsonObject persistedLevel, string documentType, string documentId) =>
        documentType switch
        {
            "level" when persistedLevel["id"]?.GetValue<string>() == documentId => persistedLevel,
            "lesson" => (persistedLevel["units"] as JsonArray ?? new JsonArray())
                .OfType<JsonObject>()
                .SelectMany(unit => (unit["lessons"] as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                .FirstOrDefault(item => item["id"]?.GetValue<string>() == documentId),
            "assessment" => (persistedLevel["assessments"] as JsonArray ?? new JsonArray())
                .OfType<JsonObject>()
                .FirstOrDefault(item => item["id"]?.GetValue<string>() == documentId),
            _ => null
        };

    public static bool CanEditWithoutPublishing(
        JsonObject persistedLevel, string documentType, JsonObject requestedDocument)
    {
        if (persistedLevel is null || requestedDocument is null) return false;
        try
        {
            var documentId = requestedDocument["id"]?.GetValue<string>();
            if (string.IsNullOrWhiteSpace(documentId)) return false;

            var persistedDocument = FindPersistedDocument(persistedLevel, documentType, documentId);

            if (persistedDocument is null) return false;

            var persistedStatus = persistedDocument["status"]?.GetValue<string>();
            var persistedReview = persistedDocument["reviewStatus"]?.GetValue<string>()
                ?? persistedDocument["provenance"]?["reviewStatus"]?.GetValue<string>();
            var requestedStatus = requestedDocument["status"]?.GetValue<string>();
            var requestedReview = requestedDocument["reviewStatus"]?.GetValue<string>()
                ?? requestedDocument["provenance"]?["reviewStatus"]?.GetValue<string>();

            return (persistedStatus is "draft" or "review")
                && (persistedReview is null or "needs_review" or "in_review")
                && (requestedStatus is "draft" or "review")
                && (requestedReview is null or "needs_review" or "in_review")
                // An instructor may move an item through the review states, but
                // must not erase review tracking that already exists.
                && (persistedReview is null || requestedReview is not null);
        }
        catch (InvalidOperationException)
        {
            return false;
        }
        catch (System.Text.Json.JsonException)
        {
            return false;
        }
    }
}
