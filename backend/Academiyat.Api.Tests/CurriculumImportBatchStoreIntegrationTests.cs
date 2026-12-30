using System.Buffers.Binary;
using System.IO.Compression;
using System.Net;
using System.Net.Sockets;
using System.Security.Cryptography;
using System.Text;
using System.Text.Json.Nodes;
using Academiyat.Api;
using Microsoft.AspNetCore.Hosting;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.FileProviders;
using Npgsql;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CurriculumImportBatchStoreIntegrationTests
{
    [Fact]
    public async Task Private_content_asset_store_accepts_open_document_files_outside_web_root()
    {
        var root = Path.Combine(Path.GetTempPath(), "academiyat-asset-format-test-" + Guid.NewGuid().ToString("N"));
        var webRoot = Path.Combine(root, "wwwroot");
        var mediaRoot = Path.Combine(root, "private-media");
        Directory.CreateDirectory(webRoot);
        var configuration = new ConfigurationManager();
        configuration["Media:Root"] = mediaRoot;
        var environment = new TestWebHostEnvironment(root, webRoot);
        try
        {
            var bytes = BuildOpenDocumentArchive("application/vnd.oasis.opendocument.text");
            var store = new PrivateContentAssetStore(environment, configuration);
            await using var input = new MemoryStream(bytes, writable: false);
            var saved = await store.SaveAsync(
                input, "academy-assets-test", Guid.NewGuid(), "lesson-notes.odt",
                "application/vnd.oasis.opendocument.text", bytes.Length, CancellationToken.None);

            Assert.Equal("document", saved.Kind);
            Assert.Equal("application/vnd.oasis.opendocument.text", saved.ContentType);
            Assert.Equal(bytes.Length, saved.SizeBytes);
            var storedPath = Path.Combine(mediaRoot, "content-assets",
                saved.StorageKey.Replace('/', Path.DirectorySeparatorChar));
            Assert.True(File.Exists(storedPath));
            Assert.False(storedPath.StartsWith(webRoot, StringComparison.OrdinalIgnoreCase));
            store.Delete(saved.StorageKey);
            Assert.False(File.Exists(storedPath));
        }
        finally
        {
            if (Directory.Exists(root)) Directory.Delete(root, recursive: true);
        }
    }

    [Fact]
    public async Task Private_content_asset_store_rejects_mime_spoofed_binary_files()
    {
        var root = Path.Combine(Path.GetTempPath(), "academiyat-asset-signature-test-" + Guid.NewGuid().ToString("N"));
        var webRoot = Path.Combine(root, "wwwroot");
        Directory.CreateDirectory(webRoot);
        var configuration = new ConfigurationManager();
        configuration["Media:Root"] = Path.Combine(root, "private-media");
        var environment = new TestWebHostEnvironment(root, webRoot);
        try
        {
            var fakePng = new byte[] { 0x42, 0x4D, 0x00, 0x00, 0x00, 0x00, 0x00, 0x00 };
            var store = new PrivateContentAssetStore(environment, configuration);
            await using var input = new MemoryStream(fakePng, writable: false);
            await Assert.ThrowsAsync<InvalidDataException>(() => store.SaveAsync(
                input, "academy-assets-test", Guid.NewGuid(), "spoofed.png",
                "image/png", fakePng.Length, CancellationToken.None));
            Assert.False(Directory.Exists(Path.Combine(root, "private-media", "content-assets", "academy-assets-test"))
                && Directory.EnumerateFiles(Path.Combine(root, "private-media", "content-assets", "academy-assets-test")).Any());
        }
        finally
        {
            if (Directory.Exists(root)) Directory.Delete(root, recursive: true);
        }
    }

    private static byte[] BuildOpenDocumentArchive(string mimeType)
    {
        using var output = new MemoryStream();
        using (var archive = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true))
        {
            var mime = archive.CreateEntry("mimetype", CompressionLevel.NoCompression);
            using (var writer = new StreamWriter(mime.Open(), Encoding.ASCII))
                writer.Write(mimeType);
            foreach (var name in new[] { "content.xml", "meta.xml" })
            {
                var entry = archive.CreateEntry(name, CompressionLevel.Optimal);
                using var writer = new StreamWriter(entry.Open(), new UTF8Encoding(false));
                writer.Write("<document/>");
            }
        }
        return output.ToArray();
    }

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
                Assert.Equal("zINSTREAM\0", Encoding.ASCII.GetString(command));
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
                await stream.WriteAsync(Encoding.ASCII.GetBytes("stream: OK\n"));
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

            var cancellation = await batches.CancelAsync(
                academyId, staged.BatchId, actorId, "اختبار إلغاء الدفعة", CancellationToken.None);
            Assert.Equal("cancelled", cancellation.Status);
            Assert.True(cancellation.ArchiveDeleted);
            Assert.False(File.Exists(archivePath));

            var cancelledDetails = await batches.GetBatchDetailsAsync(
                academyId, staged.BatchId, CancellationToken.None);
            Assert.NotNull(cancelledDetails);
            Assert.Equal("cancelled", cancelledDetails["status"]?.GetValue<string>());
            Assert.Equal(
                "اختبار إلغاء الدفعة",
                cancelledDetails["validationReport"]?["cancellationReason"]?.GetValue<string>());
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

                // Remove restrictive asset links before deleting an academy.
                // The platform intentionally uses RESTRICT for concept/document
                // media references so a live asset cannot be orphaned accidentally.
                await using (var deleteConceptLinks = new NpgsqlCommand("""
                    DELETE FROM public.academy_concept_assets link
                    USING public.academy_learning_concepts concept
                    WHERE link.concept_id = concept.id AND concept.academy_id = @academy;
                    """, cleanup))
                {
                    deleteConceptLinks.Parameters.AddWithValue("academy", academyId);
                    await deleteConceptLinks.ExecuteNonQueryAsync();
                }

                await using (var deleteDocumentLinks = new NpgsqlCommand("""
                    DELETE FROM public.academy_content_document_assets link
                    USING public.academy_content_documents document
                    WHERE link.content_document_id = document.id AND document.academy_id = @academy;
                    """, cleanup))
                {
                    deleteDocumentLinks.Parameters.AddWithValue("academy", academyId);
                    await deleteDocumentLinks.ExecuteNonQueryAsync();
                }

                await using (var deleteAssets = new NpgsqlCommand(
                    "DELETE FROM public.academy_content_assets WHERE academy_id = @academy;", cleanup))
                {
                    deleteAssets.Parameters.AddWithValue("academy", academyId);
                    await deleteAssets.ExecuteNonQueryAsync();
                }

                await using (var deleteCourseConceptLinks = new NpgsqlCommand("""
                    DELETE FROM public.academy_content_document_concepts link
                    USING public.academy_learning_concepts concept
                    WHERE link.concept_id = concept.id AND concept.academy_id = @academy;
                    """, cleanup))
                {
                    deleteCourseConceptLinks.Parameters.AddWithValue("academy", academyId);
                    await deleteCourseConceptLinks.ExecuteNonQueryAsync();
                }

                await using (var deleteConcepts = new NpgsqlCommand(
                    "DELETE FROM public.academy_learning_concepts WHERE academy_id = @academy;", cleanup))
                {
                    deleteConcepts.Parameters.AddWithValue("academy", academyId);
                    await deleteConcepts.ExecuteNonQueryAsync();
                }

                await using (var deleteDocuments = new NpgsqlCommand(
                    "DELETE FROM public.academy_content_documents WHERE academy_id = @academy;", cleanup))
                {
                    deleteDocuments.Parameters.AddWithValue("academy", academyId);
                    await deleteDocuments.ExecuteNonQueryAsync();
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

    [PostgresFact]
    public async Task ImportAsync_creates_private_course_levels_concepts_and_assets_atomically()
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
        var studentId = Guid.NewGuid();
        var academyId = "import-full-test-" + Guid.NewGuid().ToString("N");
        var email = $"curriculum-import-full-{actorId:N}@example.invalid";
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
                VALUES (@academy, '{"ar":"أكاديمية اختبار الاستيراد النهائي"}'::jsonb,
                        'professional', 'approval', 'active');
                """, connection))
            {
                createAcademy.Parameters.AddWithValue("academy", academyId);
                await createAcademy.ExecuteNonQueryAsync();
            }

            await using (var createMembership = new NpgsqlCommand("""
                INSERT INTO public.academy_memberships
                    (academy_id, user_id, role, status)
                VALUES (@academy, @user, 'academy_admin', 'active');
                """, connection))
            {
                createMembership.Parameters.AddWithValue("academy", academyId);
                createMembership.Parameters.AddWithValue("user", actorId);
                await createMembership.ExecuteNonQueryAsync();
            }
        }

        var root = Path.Combine(Path.GetTempPath(), "academiyat-import-full-test-" + Guid.NewGuid().ToString("N"));
        var webRoot = Path.Combine(root, "wwwroot");
        var contentRoot = Path.Combine(root, "content");
        var privateMediaRoot = Path.Combine(root, "private-media");
        Directory.CreateDirectory(webRoot);
        Directory.CreateDirectory(Path.Combine(contentRoot, "catalog"));
        configuration["Content:Root"] = contentRoot;
        configuration["Media:Root"] = privateMediaRoot;
        configuration["ContentImport:QuarantineRoot"] = Path.Combine(root, "private-imports");

        var catalog = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["academies"] = new JsonArray(new JsonObject
            {
                ["id"] = academyId,
                ["title"] = new JsonObject { ["ar"] = "أكاديمية اختبار الاستيراد النهائي" },
                ["stage"] = "professional",
                ["registrationMode"] = "approval"
            }),
            ["courses"] = new JsonArray()
        };
        await File.WriteAllTextAsync(
            Path.Combine(contentRoot, "catalog", "courses-index.json"),
            catalog.ToJsonString());

        var environment = new TestWebHostEnvironment(root, webRoot);
        Guid stagedId = Guid.Empty;
        try
        {
            var assetBytes = new byte[] { 0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A };
            var archiveBytes = BuildFullArchive(assetBytes);
            var inspector = new CurriculumPackageInspector();
            await using var previewStream = new MemoryStream(archiveBytes, writable: false);
            var preview = await inspector.InspectAsync(previewStream, CancellationToken.None);
            Assert.True(preview.IsValid, string.Join("; ", preview.Errors));

            await using var batches = new CurriculumImportBatchStore(configuration, environment);
            var staged = await batches.StageAsync(
                academyId, actorId, archiveBytes, preview, CancellationToken.None);
            stagedId = staged.BatchId;

            using var listener = new TcpListener(IPAddress.Loopback, 0);
            listener.Start();
            var scannerPort = ((IPEndPoint)listener.LocalEndpoint).Port;
            var fakeClamd = Task.Run(async () =>
            {
                using var client = await listener.AcceptTcpClientAsync();
                await using var stream = client.GetStream();
                var command = new byte[10];
                await stream.ReadExactlyAsync(command);
                Assert.Equal("zINSTREAM\0", Encoding.ASCII.GetString(command));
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
                await stream.WriteAsync(Encoding.ASCII.GetBytes("stream: OK\n"));
            });

            configuration["ContentImport:Scanner:Host"] = "127.0.0.1";
            configuration["ContentImport:Scanner:Port"] = scannerPort.ToString();
            configuration["ContentImport:Scanner:TimeoutSeconds"] = "10";
            var scanner = new ClamAvScanner(configuration);
            var scanResult = await batches.ScanAsync(
                academyId, staged.BatchId, scanner, CancellationToken.None);
            await fakeClamd;
            Assert.Equal("clean", scanResult.Status);

            var rights = await batches.UpdateRightsAsync(
                academyId, staged.BatchId, "asset-import-test-001",
                "owned", "academy-owned", "اختبار داخلي", CancellationToken.None);
            Assert.True(rights.Complete);

            var approval = await batches.ApproveAsync(
                academyId, staged.BatchId, actorId, CancellationToken.None);
            Assert.Equal("approved", approval.Status);

            var authoring = new ContentAuthoringStore(environment, configuration);
            var privateAssets = new PrivateContentAssetStore(environment, configuration);
            var imported = await batches.ImportAsync(
                academyId, staged.BatchId, actorId, inspector, authoring,
                privateAssets, CancellationToken.None);

            Assert.Equal("course-test-001", imported.CourseId);
            Assert.Equal(1, imported.ImportedLevels);
            Assert.Equal(1, imported.ImportedAssets);
            Assert.Equal(1, imported.ImportedConcepts);
            Assert.Equal(0, imported.ReusedAssets);

            var coursePath = Path.Combine(
                contentRoot, "academies", academyId, "courses", "course-test-001", "course.json");
            var levelPath = Path.Combine(
                contentRoot, "academies", academyId, "courses", "course-test-001",
                "levels", "level-test-001.json");
            Assert.True(File.Exists(coursePath));
            Assert.True(File.Exists(levelPath));

            var importedCourse = JsonNode.Parse(await File.ReadAllTextAsync(coursePath))!.AsObject();
            Assert.Equal("draft", importedCourse["status"]?.GetValue<string>());
            Assert.Equal("private", importedCourse["visibility"]?.GetValue<string>());
            Assert.Equal("needs_review", importedCourse["provenance"]?["reviewStatus"]?.GetValue<string>());
            Assert.Single((JsonArray)importedCourse["levelRefs"]!);

            await using var connection = await dataSource.OpenConnectionAsync();
            await using (var resultQuery = new NpgsqlCommand("""
                SELECT
                    (SELECT count(*) FROM public.academy_content_assets
                     WHERE academy_id = @academy AND status = 'ready' AND malware_scan_status = 'clean'),
                    (SELECT count(*) FROM public.academy_content_documents
                     WHERE academy_id = @academy AND course_id = 'course-test-001'
                       AND status = 'draft' AND visibility = 'private'),
                    (SELECT count(*) FROM public.academy_learning_concepts
                     WHERE academy_id = @academy AND concept_key = 'concept-accounting-001'
                       AND status = 'draft'),
                    (SELECT count(*) FROM public.academy_vocabulary_entries v
                     JOIN public.academy_learning_concepts c ON c.id = v.concept_id
                     WHERE c.academy_id = @academy AND v.entry_key = 'entry-ar-001'
                       AND v.status = 'draft'),
                    (SELECT count(*) FROM public.academy_concept_assets ca
                     JOIN public.academy_learning_concepts c ON c.id = ca.concept_id
                     WHERE c.academy_id = @academy AND ca.role = 'primary_image'),
                    (SELECT count(*) FROM public.academy_content_import_batches
                     WHERE id = @batch AND status = 'imported')
                """, connection))
            {
                resultQuery.Parameters.AddWithValue("academy", academyId);
                resultQuery.Parameters.AddWithValue("batch", staged.BatchId);
                await using var reader = await resultQuery.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                Assert.Equal(1L, reader.GetInt64(0));
                Assert.Equal(2L, reader.GetInt64(1));
                Assert.Equal(1L, reader.GetInt64(2));
                Assert.Equal(1L, reader.GetInt64(3));
                Assert.Equal(1L, reader.GetInt64(4));
                Assert.Equal(1L, reader.GetInt64(5));
            }

            await using (var assetQuery = new NpgsqlCommand("""
                SELECT id, storage_key FROM public.academy_content_assets
                WHERE academy_id = @academy AND sha256 = @sha;
                """, connection))
            {
                assetQuery.Parameters.AddWithValue("academy", academyId);
                assetQuery.Parameters.AddWithValue(
                    "sha", Convert.ToHexString(SHA256.HashData(assetBytes)).ToLowerInvariant());
                await using var reader = await assetQuery.ExecuteReaderAsync();
                Assert.True(await reader.ReadAsync());
                var assetId = reader.GetGuid(0);
                var storageKey = reader.GetString(1);
                var storedAssetPath = Path.Combine(
                    privateMediaRoot, "content-assets",
                    storageKey.Replace('/', Path.DirectorySeparatorChar));
                Assert.True(File.Exists(storedAssetPath));
                Assert.False(storedAssetPath.StartsWith(webRoot, StringComparison.OrdinalIgnoreCase));
                await reader.CloseAsync();

                var record = await identity.GetContentAssetAsync(assetId, CancellationToken.None);
                Assert.NotNull(record);
                Assert.Equal("image", record!.Kind);
                Assert.Equal("ready", record.Status);
                Assert.Equal("clean", record.MalwareScanStatus);
                Assert.True(await identity.CanAccessContentAssetAsync(
                    actorId, assetId, CancellationToken.None));
                Assert.False(await identity.CanAccessContentAssetAsync(
                    Guid.NewGuid(), assetId, CancellationToken.None));

                var studentEmail = $"curriculum-import-student-{studentId:N}@example.invalid";
                await using (var createStudent = new NpgsqlCommand("""
                    INSERT INTO public.academy_users
                        (id, email, normalized_email, password_hash, global_role, email_confirmed, is_active)
                    VALUES (@id, @email, @normalized, 'integration-test-only', 'student', true, true);
                    """, connection))
                {
                    createStudent.Parameters.AddWithValue("id", studentId);
                    createStudent.Parameters.AddWithValue("email", studentEmail);
                    createStudent.Parameters.AddWithValue("normalized", studentEmail.ToUpperInvariant());
                    await createStudent.ExecuteNonQueryAsync();
                }

                await using (var createStudentMembership = new NpgsqlCommand("""
                    INSERT INTO public.academy_memberships (academy_id, user_id, role, status)
                    VALUES (@academy, @student, 'student', 'active');
                    """, connection))
                {
                    createStudentMembership.Parameters.AddWithValue("academy", academyId);
                    createStudentMembership.Parameters.AddWithValue("student", studentId);
                    await createStudentMembership.ExecuteNonQueryAsync();
                }

                await using (var createEnrollment = new NpgsqlCommand("""
                    INSERT INTO public.course_enrollments
                        (id, academy_id, course_id, user_id, status)
                    VALUES (@id, @academy, 'course-test-001', @student, 'active');
                    """, connection))
                {
                    createEnrollment.Parameters.AddWithValue("id", Guid.NewGuid());
                    createEnrollment.Parameters.AddWithValue("academy", academyId);
                    createEnrollment.Parameters.AddWithValue("student", studentId);
                    await createEnrollment.ExecuteNonQueryAsync();
                }

                var levelAssetId = Guid.NewGuid();
                var levelAssetSha = Convert.ToHexString(
                    SHA256.HashData(Encoding.UTF8.GetBytes("level-only-publication-test")))
                    .ToLowerInvariant();
                await using (var insertLevelAsset = new NpgsqlCommand("""
                    INSERT INTO public.academy_content_assets
                        (id, asset_key, tenant_scope, academy_id, owner_user_id, kind,
                         original_file_name, mime_type, size_bytes, sha256, storage_provider,
                         storage_key, source_provider, rights_status, malware_scan_status,
                         processing_status, status)
                    VALUES
                        (@id, @key, 'academy', @academy, @owner, 'image',
                         'level-only.png', 'image/png', 8, @sha, 'private_local',
                         @storage, 'direct_upload', 'owned', 'clean', 'ready', 'ready');
                    """, connection))
                {
                    insertLevelAsset.Parameters.AddWithValue("id", levelAssetId);
                    insertLevelAsset.Parameters.AddWithValue("key", "level-only-" + levelAssetId.ToString("N"));
                    insertLevelAsset.Parameters.AddWithValue("academy", academyId);
                    insertLevelAsset.Parameters.AddWithValue("owner", actorId);
                    insertLevelAsset.Parameters.AddWithValue("sha", levelAssetSha);
                    insertLevelAsset.Parameters.AddWithValue("storage", "level-test/" + levelAssetId.ToString("N") + ".png");
                    await insertLevelAsset.ExecuteNonQueryAsync();
                }
                await using (var insertLevelAssetLink = new NpgsqlCommand("""
                    INSERT INTO public.academy_content_document_assets
                        (id, content_document_id, asset_id, block_id, role, order_index)
                    SELECT @id, document.id, @asset, 'block-level-only', 'inline_image', 0
                    FROM public.academy_content_documents document
                    WHERE document.academy_id = @academy
                      AND document.document_type = 'level'
                      AND document.document_key = 'level-test-001';
                    """, connection))
                {
                    insertLevelAssetLink.Parameters.AddWithValue("id", Guid.NewGuid());
                    insertLevelAssetLink.Parameters.AddWithValue("asset", levelAssetId);
                    insertLevelAssetLink.Parameters.AddWithValue("academy", academyId);
                    Assert.Equal(1, await insertLevelAssetLink.ExecuteNonQueryAsync());
                }

                Assert.False(await identity.CanAccessContentAssetAsync(
                    studentId, levelAssetId, CancellationToken.None));
                Assert.False(await identity.CanAccessMediaAsync(
                    studentId, academyId, "course-test-001", false, null, false, null, false, CancellationToken.None));
                Assert.True(await identity.CanAccessMediaAsync(
                    studentId, academyId, "course-test-001", true, null, true, null, true, CancellationToken.None));
                Assert.False(await identity.CanAccessMediaAsync(
                    studentId, academyId, "course-test-001", true, "level-test-001", false, null, true, CancellationToken.None));
                Assert.True(await identity.CanAccessMediaAsync(
                    studentId, academyId, "course-test-001", true, "level-test-001", true, null, true, CancellationToken.None));

                Assert.False(await identity.CanAccessContentAssetAsync(
                    studentId, assetId, CancellationToken.None));

                await using (var publishCourse = new NpgsqlCommand("""
                    UPDATE public.academy_content_documents
                    SET status = 'published', visibility = 'public', published_at = now()
                    WHERE academy_id = @academy
                      AND document_type = 'course'
                      AND document_key = 'course-test-001';
                    """, connection))
                {
                    publishCourse.Parameters.AddWithValue("academy", academyId);
                    Assert.Equal(1, await publishCourse.ExecuteNonQueryAsync());
                }

                Assert.True(await identity.CanAccessContentAssetAsync(
                    studentId, assetId, CancellationToken.None));
                Assert.False(await identity.CanAccessContentAssetAsync(
                    studentId, levelAssetId, CancellationToken.None),
                    "A published course must not expose media attached to an unpublished level.");

                Assert.Equal(1, await batches.SyncLevelPublicationAsync(
                    academyId, "course-test-001", "level-test-001", true, CancellationToken.None));
                Assert.True(await identity.CanAccessContentAssetAsync(
                    studentId, levelAssetId, CancellationToken.None));

                Assert.Equal(1, await batches.SyncLevelPublicationAsync(
                    academyId, "course-test-001", "level-test-001", false, CancellationToken.None));
                Assert.False(await identity.CanAccessContentAssetAsync(
                    studentId, levelAssetId, CancellationToken.None),
                    "Unpublishing a level must revoke access to its linked assets.");

                await using (var unpublishCourse = new NpgsqlCommand("""
                    UPDATE public.academy_content_documents
                    SET status = 'draft', visibility = 'private', published_at = NULL
                    WHERE academy_id = @academy
                      AND document_type = 'course'
                      AND document_key = 'course-test-001';
                    """, connection))
                {
                    unpublishCourse.Parameters.AddWithValue("academy", academyId);
                    Assert.Equal(1, await unpublishCourse.ExecuteNonQueryAsync());
                }

                Assert.False(await identity.CanAccessContentAssetAsync(
                    studentId, assetId, CancellationToken.None));
            }

            var cancellationError = await Assert.ThrowsAsync<InvalidOperationException>(
                () => batches.CancelAsync(
                    academyId, staged.BatchId, actorId, "لا يجوز إلغاء مستورد", CancellationToken.None));
            Assert.Equal("imported_batch_cannot_be_cancelled", cancellationError.Message);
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

                await using (var deleteConceptLinks = new NpgsqlCommand("""
                    DELETE FROM public.academy_concept_assets link
                    USING public.academy_learning_concepts concept
                    WHERE link.concept_id = concept.id AND concept.academy_id = @academy;
                    """, cleanup))
                {
                    deleteConceptLinks.Parameters.AddWithValue("academy", academyId);
                    await deleteConceptLinks.ExecuteNonQueryAsync();
                }

                await using (var deleteDocumentLinks = new NpgsqlCommand("""
                    DELETE FROM public.academy_content_document_assets link
                    USING public.academy_content_documents document
                    WHERE link.content_document_id = document.id AND document.academy_id = @academy;
                    """, cleanup))
                {
                    deleteDocumentLinks.Parameters.AddWithValue("academy", academyId);
                    await deleteDocumentLinks.ExecuteNonQueryAsync();
                }

                await using (var deleteAssets = new NpgsqlCommand(
                    "DELETE FROM public.academy_content_assets WHERE academy_id = @academy;", cleanup))
                {
                    deleteAssets.Parameters.AddWithValue("academy", academyId);
                    await deleteAssets.ExecuteNonQueryAsync();
                }

                await using (var deleteCourseConceptLinks = new NpgsqlCommand("""
                    DELETE FROM public.academy_content_document_concepts link
                    USING public.academy_learning_concepts concept
                    WHERE link.concept_id = concept.id AND concept.academy_id = @academy;
                    """, cleanup))
                {
                    deleteCourseConceptLinks.Parameters.AddWithValue("academy", academyId);
                    await deleteCourseConceptLinks.ExecuteNonQueryAsync();
                }

                await using (var deleteConcepts = new NpgsqlCommand(
                    "DELETE FROM public.academy_learning_concepts WHERE academy_id = @academy;", cleanup))
                {
                    deleteConcepts.Parameters.AddWithValue("academy", academyId);
                    await deleteConcepts.ExecuteNonQueryAsync();
                }

                await using (var deleteDocuments = new NpgsqlCommand(
                    "DELETE FROM public.academy_content_documents WHERE academy_id = @academy;", cleanup))
                {
                    deleteDocuments.Parameters.AddWithValue("academy", academyId);
                    await deleteDocuments.ExecuteNonQueryAsync();
                }

                await using (var deleteAcademy = new NpgsqlCommand(
                    "DELETE FROM public.academies WHERE id = @academy;", cleanup))
                {
                    deleteAcademy.Parameters.AddWithValue("academy", academyId);
                    await deleteAcademy.ExecuteNonQueryAsync();
                }

                await using (var deleteStudent = new NpgsqlCommand(
                    "DELETE FROM public.academy_users WHERE id = @user;", cleanup))
                {
                    deleteStudent.Parameters.AddWithValue("user", studentId);
                    await deleteStudent.ExecuteNonQueryAsync();
                }

                await using var deleteUser = new NpgsqlCommand(
                    "DELETE FROM public.academy_users WHERE id = @user;", cleanup);
                deleteUser.Parameters.AddWithValue("user", actorId);
                await deleteUser.ExecuteNonQueryAsync();
            }
            if (Directory.Exists(root)) Directory.Delete(root, recursive: true);
        }
    }

    private static byte[] BuildFullArchive(byte[] assetBytes)
    {
        var sha = Convert.ToHexString(SHA256.HashData(assetBytes)).ToLowerInvariant();
        var package = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["format"] = "academiyat-content-package",
            ["packageId"] = "package-full-import-001",
            ["coursePath"] = "courses/course-test-001/course.json",
            ["levelPaths"] = new JsonArray(JsonValue.Create("courses/course-test-001/levels/level-test-001.json")),
            ["conceptLibraryPaths"] = new JsonArray(JsonValue.Create("concepts/accounting.json")),
            ["mediaManifestPath"] = "media/manifest.json",
            ["assetsRoot"] = "assets"
        };
        var course = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["documentType"] = "course",
            ["id"] = "course-test-001",
            ["slug"] = "course-test-001",
            ["title"] = new JsonObject { ["ar"] = "منهج اختبار الاستيراد" },
            ["academic"] = new JsonObject
            {
                ["stage"] = "professional",
                ["subjectId"] = "accounting"
            },
            ["delivery"] = new JsonObject { ["mode"] = "self_paced" },
            ["status"] = "draft",
            ["visibility"] = "private",
            ["language"] = "ar",
            ["levelRefs"] = new JsonArray(new JsonObject
            {
                ["id"] = "level-test-001",
                ["path"] = "levels/level-test-001.json",
                ["title"] = new JsonObject { ["ar"] = "المستوى الأول" },
                ["order"] = 1,
                ["status"] = "draft",
                ["version"] = 1
            }),
            ["contentVersion"] = 1,
            ["provenance"] = new JsonObject
            {
                ["license"] = "unknown",
                ["reviewStatus"] = "needs_review"
            }
        };
        var level = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["documentType"] = "level",
            ["id"] = "level-test-001",
            ["courseId"] = "course-test-001",
            ["title"] = new JsonObject { ["ar"] = "المستوى الأول" },
            ["status"] = "draft",
            ["version"] = 1,
            ["units"] = new JsonArray(new JsonObject
            {
                ["id"] = "unit-test-001",
                ["title"] = new JsonObject { ["ar"] = "الوحدة الأولى" },
                ["order"] = 1,
                ["lessons"] = new JsonArray(new JsonObject
                {
                    ["id"] = "lesson-test-001",
                    ["title"] = new JsonObject { ["ar"] = "درس الاختبار" },
                    ["order"] = 1,
                    ["status"] = "draft",
                    ["contentVersion"] = 1,
                    ["content"] = new JsonObject
                    {
                        ["blocks"] = new JsonArray(new JsonObject
                        {
                            ["id"] = "block-test-001",
                            ["type"] = "image",
                            ["imageAssetId"] = "asset-import-test-001"
                        })
                    }
                })
            }),
            ["assessments"] = new JsonArray()
        };
        var concepts = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["libraryId"] = "accounting-vocabulary",
            ["domain"] = "accounting",
            ["categoryId"] = "fundamentals",
            ["imagePolicy"] = "one_primary_image_per_concept_shared_across_locales",
            ["items"] = new JsonArray(new JsonObject
            {
                ["conceptId"] = "concept-accounting-001",
                ["imageAssetId"] = "asset-import-test-001",
                ["tags"] = new JsonArray(JsonValue.Create("accounting"), JsonValue.Create("fundamentals")),
                ["lexicalEntries"] = new JsonArray(new JsonObject
                {
                    ["entryId"] = "entry-ar-001",
                    ["locale"] = "ar",
                    ["lemma"] = "الأصول",
                    ["definitions"] = new JsonObject
                    {
                        ["ar"] = "موارد اقتصادية تسيطر عليها المنشأة."
                    },
                    ["grammaticalFeatures"] = new JsonObject(),
                    ["variants"] = new JsonArray(),
                    ["synonyms"] = new JsonArray(JsonValue.Create("الموجودات")),
                    ["exampleSentenceIds"] = new JsonArray("example-001")
                })
            })
        };
        var manifest = new JsonObject
        {
            ["schemaVersion"] = "1.0.0",
            ["importId"] = "import-test-001",
            ["format"] = "academiyat-media-bundle",
            ["assets"] = new JsonArray(new JsonObject
            {
                ["assetId"] = "asset-import-test-001",
                ["kind"] = "image",
                ["relativePath"] = "assets/images/intro.png",
                ["fileName"] = "intro.png",
                ["mimeType"] = "image/png",
                ["sizeBytes"] = assetBytes.Length,
                ["sha256"] = sha,
                ["source"] = new JsonObject { ["provider"] = "direct_upload" },
                ["rights"] = new JsonObject { ["status"] = "owned" }
            })
        };

        using var output = new MemoryStream();
        using (var zip = new ZipArchive(output, ZipArchiveMode.Create, leaveOpen: true))
        {
            AddJsonEntry(zip, "package.json", package);
            AddJsonEntry(zip, "courses/course-test-001/course.json", course);
            AddJsonEntry(zip, "courses/course-test-001/levels/level-test-001.json", level);
            AddJsonEntry(zip, "concepts/accounting.json", concepts);
            AddJsonEntry(zip, "media/manifest.json", manifest);

            var assetEntry = zip.CreateEntry("assets/images/intro.png", CompressionLevel.NoCompression);
            using var assetStream = assetEntry.Open();
            assetStream.Write(assetBytes);
        }
        return output.ToArray();
    }

    private static void AddJsonEntry(ZipArchive zip, string path, JsonObject value)
    {
        var entry = zip.CreateEntry(path, CompressionLevel.Optimal);
        using var writer = new StreamWriter(entry.Open(), new UTF8Encoding(false));
        writer.Write(value.ToJsonString());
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
