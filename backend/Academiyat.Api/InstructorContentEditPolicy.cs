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
        if (persistedLevel is null || string.IsNullOrWhiteSpace(levelId)
            || !string.IsNullOrWhiteSpace(unitId)) return false;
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
        if (persistedLevel is null || string.IsNullOrWhiteSpace(levelId)) return false;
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
            "level" when ReadString(persistedLevel["id"]) == documentId => persistedLevel,
            "lesson" => (persistedLevel["units"] as JsonArray ?? new JsonArray())
                .OfType<JsonObject>()
                .SelectMany(unit => (unit["lessons"] as JsonArray ?? new JsonArray()).OfType<JsonObject>())
                .FirstOrDefault(item => ReadString(item["id"]) == documentId),
            "assessment" => (persistedLevel["assessments"] as JsonArray ?? new JsonArray())
                .OfType<JsonObject>()
                .FirstOrDefault(item => ReadString(item["id"]) == documentId),
            _ => null
        };

    private static string? ReadString(JsonNode? value)
    {
        try
        {
            return value?.GetValue<string>();
        }
        catch (Exception exception) when (exception is InvalidOperationException or System.Text.Json.JsonException)
        {
            return null;
        }
    }

    public static bool CanEditWithoutPublishing(
        JsonObject persistedLevel, string documentType, JsonObject requestedDocument)
    {
        if (persistedLevel is null || requestedDocument is null) return false;
        try
        {
            var documentId = ReadString(requestedDocument["id"]);
            if (string.IsNullOrWhiteSpace(documentId)) return false;

            var persistedDocument = FindPersistedDocument(persistedLevel, documentType, documentId);

            if (persistedDocument is null) return false;

            var persistedStatus = ReadString(persistedDocument["status"]);
            var persistedReview = ReadString(persistedDocument["reviewStatus"])
                ?? ReadString(persistedDocument["provenance"]?["reviewStatus"]);
            var requestedStatus = ReadString(requestedDocument["status"]);
            var requestedReview = ReadString(requestedDocument["reviewStatus"])
                ?? ReadString(requestedDocument["provenance"]?["reviewStatus"]);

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
