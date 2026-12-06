using System.Text;

namespace Academiyat.Api;

public static class AuditCsvFormatter
{
    private const string Header =
        "id,created_at,actor_email,academy_id,action,resource_type,resource_id,metadata_json";

    public static byte[] CreateUtf8File(IEnumerable<AuditEventRecord> events)
    {
        ArgumentNullException.ThrowIfNull(events);
        var csv = new StringBuilder();
        csv.AppendLine(Header);
        foreach (var item in events)
        {
            csv.Append(Field(item.Id.ToString())).Append(',')
                .Append(Field(item.CreatedAt.ToString("O"))).Append(',')
                .Append(Field(item.ActorEmail)).Append(',')
                .Append(Field(item.AcademyId)).Append(',')
                .Append(Field(item.Action)).Append(',')
                .Append(Field(item.ResourceType)).Append(',')
                .Append(Field(item.ResourceId)).Append(',')
                .Append(Field(item.MetadataJson)).AppendLine();
        }

        return Encoding.UTF8.GetPreamble()
            .Concat(Encoding.UTF8.GetBytes(csv.ToString()))
            .ToArray();
    }

    private static string Field(string? value) =>
        "\"" + (value ?? string.Empty).Replace("\"", "\"\"") + "\"";
}
