using System.Text.Json.Nodes;

namespace Academiyat.Api;

public static class ContentEditPolicy
{
    public static bool IsEditableWithoutPublishing(JsonObject document)
    {
        var status = ReadString(document["status"]);
        var reviewStatus = ReadString(document["reviewStatus"])
            ?? ReadString(document["provenance"]?["reviewStatus"]);

        return (status is "draft" or "review")
            && (reviewStatus is null or "needs_review" or "in_review");
    }

    private static string? ReadString(JsonNode? node) =>
        node is JsonValue value && value.TryGetValue<string>(out var text) ? text : null;
}
