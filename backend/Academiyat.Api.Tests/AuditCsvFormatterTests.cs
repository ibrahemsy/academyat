using System.Text;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class AuditCsvFormatterTests
{
    [Fact]
    public void Csv_export_includes_utf8_bom_and_column_header()
    {
        var bytes = AuditCsvFormatter.CreateUtf8File([]);

        Assert.StartsWith("\uFEFFid,created_at,actor_email,academy_id,action,resource_type,resource_id,metadata_json",
            Encoding.UTF8.GetString(bytes));
    }

    [Fact]
    public void Csv_export_quotes_fields_and_escapes_embedded_quotes_commas_and_newlines()
    {
        var item = new AuditEventRecord(
            Guid.Parse("11111111-1111-1111-1111-111111111111"),
            Guid.Parse("22222222-2222-2222-2222-222222222222"),
            "admin, \"Ops\"\nteam@example.com",
            "academy-1",
            "course.updated",
            "course",
            "course-1",
            "{\"note\":\"a, \\\"quoted\\\" value\"}",
            DateTimeOffset.Parse("2026-12-06T00:00:00Z"));

        var csv = Encoding.UTF8.GetString(AuditCsvFormatter.CreateUtf8File([item]));

        var expectedActor = "\"" + item.ActorEmail!.Replace("\"", "\"\"") + "\"";
        var expectedMetadata = "\"" + item.MetadataJson.Replace("\"", "\"\"") + "\"";
        Assert.Contains(expectedActor, csv);
        Assert.Contains(expectedMetadata, csv);
    }

    [Fact]
    public void Csv_export_handles_null_optional_fields_as_empty_quoted_values()
    {
        var item = new AuditEventRecord(
            Guid.NewGuid(), null, null, null, "account.login_succeeded",
            "user", "user-1", "{}", DateTimeOffset.UtcNow);

        var csv = Encoding.UTF8.GetString(AuditCsvFormatter.CreateUtf8File([item]));

        Assert.Contains(",\"\",", csv);
    }
}
