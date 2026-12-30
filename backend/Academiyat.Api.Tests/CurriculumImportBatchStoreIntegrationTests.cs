using System.Buffers.Binary;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CurriculumImportBatchStoreIntegrationTests
{
    [PostgresFact]
    public async Task StageAsync_persists_batch_items_and_keeps_archive_outside_web_root()
    {
        var connectionString = Environment.GetEnvironmentVariable("ACADEMIYAT_TEST_CONNECTION_STRING")
            ?? throw new InvalidOperationException(
                "PostgreSQL integration tests require ACADEMIYAT_TEST_CONNECTION_STRING.");

        var configuration = new ConfigurationManager();
        configuration["ConnectionStrings:Academiyat"] = connectionString;

        await using var identity = new IdentityStore(
            configuration, Microsoft.Extensions.Logging.Abstractions.NullLogger<IdentityStore>.Instance);
        await identity.InitializeAsync(configuration);

        await using var dataSource = NpgsqlDataSource.Create(connectionString);
        var actorId = Guid.NewGuid();
        var academyId = "import-test-" + Guid.NewGuid().ToString("N");
        var email = $"curriculum-import-{actorId:N}@example.invalid";
        await using (var connection = await dataSource.OpenConnectionAsync())
        {
            await using (var createUser = new NpgsqlCommand("""
                INSERT INTO public.academy_users
                    (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
                VALUES (@id, @email, @normalized, 'integration-test-only', 'academy_admin', true, true);
                """, connection))
            {
                createUser.Parameters.AddWithValue("id", actorId);
                createUser.Parameters.AddWithValue("email", email);
                createUser.Parameters.AddWithValue("normalized", email.ToUpperInvariant());
                await createUser.ExecuteNonQueryAsync();
            }

            await using (var createAcademy = new NpgsqlCommand("""
                INSERT INTO public.academies
                    (id, display_name, stage, registration_mode, status)
                VALUES (@academy, '{"ar":"اختبار الاستيراد"}'::jsonb,
                        'professional', 'approval', 'active');
                """, connection))
            {
                createAcademy.Parameters.AddWithValue("academy", academyId);
                await createAcademy.ExecuteNonQueryAsync();
            }
        }

        var root = Path.Combine(Path.GetTempPath(), "academiyat-import-test-" + Guid.NewGuid().ToString("N"));
        var webRoot = Path.Combine(root, "wwwroot");
        Directory.CreateDirectory(webRoot);
        configuration["ContentImport:QuarantineRoot"] = Path.Combine(root, "private-imports");
        var environment = new TestWebHostEnvironment(root, webRoot);
        Guid stagedId = Guid.Empty;

        try
        {
            var assetBytes = Encoding.UTF8.GetBytes("test image content");
            var archiveBytes = BuildArchive(assetBytes);
            var preview = new CurriculumPackagePreview(
                true,
                "package-test-001",
                "course-test-001",
                "منهج اختبار",
                2,
                4,
                12,
                1,
                archiveBytes.Length,
                Array.Empty<string>(),
                Array.Empty<string>());

            await using var batches = new CurriculumImportBatchStore(configuration, environment);
            var staged = await batches.StageAsync(
                academyId, actorId, archiveBytes, preview, CancellationToken.None);
            stagedId = staged.BatchId;

            Assert.Equal("validated", staged.Status);
            Assert.Equal(1, staged.AssetCount);
            Assert.Equal(64, staged.ArchiveSha256.Length);
            Assert.Contains("معزولة", staged.Message);

            await using var connection = await dataSource.OpenConnectionAsync();
            await using (var batchQuery = new NpgsqlCommand("""
                SELECT status, manifest->>'archiveSha256', validation_report->>'malwareScan'
                FROM public.academy_content_import_batches
                WHERE id = @batch AND academy_id = @academy;
                """, connection))
            {
                batchQuery.Parameters.AddWithValue("batch", staged.BatchId);
                batchQuery.Parameters.AddWithValue("academy", academyId);
                await using var reader = await batchQuery.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal("validated", reader.GetString(0));
                Assert.Equal(staged.ArchiveSha256, reader.GetString(1));
                Assert.Equal("pending", reader.GetString(2));
            }

            await using (var itemQuery = new NpgsqlCommand("""
                SELECT count(*), min(status), min(relative_path)
                FROM public.academy_content_import_items
                WHERE batch_id = @batch;
                """, connection))
            {
                itemQuery.Parameters.AddWithValue("batch", staged.BatchId);
                await using var reader = await itemQuery.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal(1L, reader.GetInt64(0));
                Assert.Equal("quarantined", reader.GetString(1));
                Assert.Equal("assets/images/intro.png", reader.GetString(2));
            }

            var archivePath = Path.Combine(
                root, "private-imports", academyId, $"{staged.BatchId:N}.zip");
            Assert.True(File.Exists(archivePath));
            Assert.False(archivePath.StartsWith(webRoot, StringComparison.OrdinalIgnoreCase));

            using var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            var scannerPort = ((IPEndPoint)listener.LocalEndpoint).Port;
            var fakeClamd = Task.Run(async () =>
            {
                using var client = await listener.AcceptTcpClientAsync();
                await using var stream = client.GetStream();
                var command = new byte[10];
                await stream.ReadExactlyAsync(command);
                Assert.Equal("zINSTREAM\\0", Encoding.ASCII.GetString(command));
                var lengthBytes = new byte[4];
                using var scanned = new MemoryStream();
                while (true)
                {
                    await stream.ReadExactlyAsync(lengthBytes);
                    var length = BinaryPrimitives.ReadInt32BigEndian(lengthBytes);
                    if (length == 0) break;
                    var chunk = new byte[length];
                    await stream.ReadExactlyAsync(chunk);
                    await scanned.WriteAsync(chunk);
                }
                Assert.Equal(assetBytes, scanned.ToArray());
                await stream.WriteAsync(Encoding.ASCII.GetBytes("stream: OK\\n"));
            });

            configuration["ContentImport:Scanner:Host"] = "127.0.0.1";
            configuration["ContentImport:Scanner:Port"] = scannerPort.ToString();
            configuration["ContentImport:Scanner:TimeoutSeconds"] = "10";
            var scanner = new ClamAvScanner(configuration);
            var scanResult = await batches.ScanAsync(
                academyId, staged.BatchId, scanner, CancellationToken.None);
            await fakeClamd;
            Assert.Equal("clean", scanResult.Status);
            Assert.Equal(1, scanResult.ScannedAssets);
            Assert.Equal(0, scanResult.InfectedAssets);

            var rightsResult = await batches.UpdateRightsAsync(
                academyId, staged.BatchId, "asset-import-test-001",
                "owned", "academy-owned", "اختبار داخلي", CancellationToken.None);
            Assert.True(rightsResult.Complete);
            Assert.Equal(0, rightsResult.PendingAssets);

            var batchDetails = await batches.GetBatchDetailsAsync(
                academyId, staged.BatchId, CancellationToken.None);
            Assert.NotNull(batchDetails);
            Assert.Equal("clean", batchDetails["validationReport"]?["malwareScan"]?.GetValue<string>());
            Assert.Equal("complete", batchDetails["validationReport"]?["rightsReview"]?.GetValue<string>());
            var importedAssets = batchDetails["assets"] as JsonArray;
            Assert.NotNull(importedAssets);
            Assert.Equal("ready", importedAssets![0]?["status"]?.GetValue<string>());
            Assert.Equal("owned", importedAssets[0]?["rightsStatus"]?.GetValue<string>());
        }
        finally
        {
            await using (var cleanup = await dataSource.OpenConnectionAsync())
            {
                if (stagedId != Guid.Empty)
                {
                    await using var deleteBatch = new NpgsqlCommand(
                        "DELETE FROM public.academy_content_import_batches WHERE id = @batch;", cleanup);
                    deleteBatch.Parameters.AddWithValue("batch", stagedId);
                    await deleteBatch.ExecuteNonQueryAsync();
                }

                await using (var deleteAcademy = new NpgsqlCommand(
                    "DELETE FROM public.academies WHERE id = @academy;", cleanup))
                {
                    deleteAcademy.Parameters.AddWithValue("academy", academyId);
                    await deleteAcademy.ExecuteNonQueryAsync();
                }

                await using var deleteUser = new NpgsqlCommand(
                    "DELETE FROM public.academy_users WHERE id = @user;", cleanup);
                deleteUser.Parameters.AddWithValue("user", actorId);
                await deleteUser.ExecuteNonQueryAsync();
            }
            if (Directory.Exists(root)) Directory.Delete(root, recursive: true);
        }
    }

    private static byte[] BuildArchive(byte[] assetBytes)
    {
        var sha = Convert.ToHexString(SHA256.HashData(assetBytes)).ToLowerInvariant();
        var manifest = $$"""
        {
          "schemaVersion": "1.0.0",
          "importId": "import-test-001",
          "format": "academiyat-media-bundle",
          "assets": [
            {
              "assetId": "asset-import-test-001",
              "kind": "image",
              "relativePath": "assets/images/intro.png",
              "fileName": "intro.png",
              "mimeType": "image/png",
              "sizeBytes": {{assetBytes.Length}},
              "sha256": "{{sha}}",
              "source": { "provider": "direct_upload" },
              "rights": { "status": "owned" }
            }
          ]
        }
        """;

        using var output = new MemoryStream();
        using (var zip = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true))
        {
            var manifestEntry = zip.CreateEntry("media/manifest.json", CompressionLevel.Optimal);
            using (var writer = new StreamWriter(manifestEntry.Open(), new UTF8Encoding(false)))
                writer.Write(manifest);

            var assetEntry = zip.CreateEntry("assets/images/intro.png", CompressionLevel.NoCompression);
            using (var stream = assetEntry.Open()) stream.Write(assetBytes);
        }
        return output.ToArray();
    }

    private sealed class TestWebHostEnvironment(string root, string webRoot) : IWebHostEnvironment
    {
        public string ApplicationName { get; set; } = "Academiyat.Api.Tests";
        public IFileProvider WebRootFileProvider { get; set; } = new NullFileProvider();
        public string WebRootPath { get; set; } = webRoot;
        public string EnvironmentName { get; set; } = "Testing";
        public string ContentRootPath { get; set; } = root;
        public IFileProvider ContentRootFileProvider { get; set; } = new NullFileProvider();
    }
}
