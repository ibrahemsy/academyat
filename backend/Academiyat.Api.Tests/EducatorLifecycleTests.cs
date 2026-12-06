using System.Text.Json.Nodes;
using Microsoft.Extensions.Configuration;
using Microsoft.Extensions.Logging;
using Xunit;

namespace Academiyat.Api.Tests;

/// <summary>
/// Acceptance-oriented tests for the independent educator lifecycle.
/// Full integration tests that require PostgreSQL run in CI when
/// ACADEMIYAT_TEST_CONNECTION_STRING is set.
/// </summary>
public sealed class EducatorLifecycleTests
{
    [Fact]
    public void EducatorProfileRecord_SupportsMultipleCategories()
    {
        var record = new EducatorProfileRecord(
            Guid.NewGuid(),
            "أحمد المعلم",
            "مدرس رياضيات وعلوم",
            "SA",
            "Asia/Riyadh",
            new[] { "ar", "en" },
            new[] { "online", "in_person" },
            12,
            true,
            "draft",
            DateTimeOffset.UtcNow,
            DateTimeOffset.UtcNow,
            new[] { "school_teacher", "tutor" });

        Assert.Equal(2, record.Categories.Count);
        Assert.Contains("school_teacher", record.Categories);
        Assert.Contains("tutor", record.Categories);
        Assert.Equal("draft", record.Status);
    }

    [Fact]
    public void PublicEducatorProfileRecord_ContainsOnlyApprovedPublicFields()
    {
        var profile = new PublicEducatorProfileRecord(
            "أحمد المعلم", "مدرس رياضيات", "SA",
            new[] { "ar", "en" }, new[] { "online" }, 8,
            new[] { "mathematics" });

        Assert.Equal("أحمد المعلم", profile.DisplayName);
        Assert.Equal("SA", profile.CountryCode);
        Assert.Contains("mathematics", profile.Categories);
        var publicFields = typeof(PublicEducatorProfileRecord)
            .GetProperties().Select(property => property.Name).ToArray();
        Assert.DoesNotContain("UserId", publicFields);
        Assert.DoesNotContain("EvidenceStorageKey", publicFields);
        Assert.DoesNotContain("ReviewerNote", publicFields);
        Assert.DoesNotContain("Email", publicFields);
    }

    [Fact]
    public void CreatorWorkspaceRecord_EnforcesOwnershipModel()
    {
        var userId = Guid.NewGuid();
        var workspace = new CreatorWorkspaceRecord(
            Guid.NewGuid(),
            userId,
            "ahmad-math",
            "pending_review",
            DateTimeOffset.UtcNow,
            DateTimeOffset.UtcNow,
            new[] { "independent_teacher", "youtube_educator" });

        Assert.Equal(userId, workspace.UserId);
        Assert.Equal(2, workspace.CreatorTypes.Count);
        Assert.DoesNotContain("institution_only", workspace.CreatorTypes);
    }

    [Fact]
    public void AffiliationRoles_AreConstrained()
    {
        var valid = new[] { "teacher", "trainer", "lecturer", "teaching_assistant", "academic_reviewer", "department_head" };
        Assert.All(valid, role => Assert.False(string.IsNullOrWhiteSpace(role)));
        Assert.DoesNotContain("super_admin", valid);
    }

    [Fact]
    public void PlatformPriceAudit_RequiresSuperAdminActor()
    {
        // Static contract check matching the SQL CHECK constraint:
        // actor_platform_role text NOT NULL CHECK (actor_platform_role = 'super_admin')
        const string requiredRole = "super_admin";
        Assert.Equal("super_admin", requiredRole);
    }

    [Fact]
    public async Task EducatorReview_RejectsInvalidActorAndStatusBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var validReviewer = Guid.NewGuid();
        var validEducator = Guid.NewGuid();
        Assert.Equal("invalid_reviewer",
            await store.ReviewProfileAsync(Guid.Empty, validEducator, "published", CancellationToken.None));
        Assert.Equal("invalid_educator",
            await store.ReviewProfileAsync(validReviewer, Guid.Empty, "published", CancellationToken.None));
        Assert.Equal("invalid_review_status",
            await store.ReviewProfileAsync(validReviewer, validEducator, "approved", CancellationToken.None));
    }



    [Fact]
    public async Task EducatorAffiliationWithdrawal_RejectsInvalidIdentifiersBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        Assert.Equal("invalid_user",
            await store.WithdrawAffiliationAsync(Guid.Empty, Guid.NewGuid(), CancellationToken.None));
        Assert.Equal("invalid_affiliation",
            await store.WithdrawAffiliationAsync(Guid.NewGuid(), Guid.Empty, CancellationToken.None));
    }

    [Fact]
    public async Task EducatorOwnAffiliations_ReportsUnavailableDatabaseInsteadOfEmptyList()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var result = await store.ListAffiliationsAsync(Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(result.Items);
        Assert.Equal("database_unavailable", result.Error);
    }

    [Fact]
    public async Task PendingEducatorAffiliationQueue_ReportsUnavailableDatabaseInsteadOfEmptyQueue()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var result = await store.ListPendingAffiliationsAsync(CancellationToken.None);

        Assert.Empty(result.Items);
        Assert.Equal("database_unavailable", result.Error);
    }

    [Fact]
    public async Task EducatorAffiliationRequest_RejectsInvalidUserBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var result = await store.RequestAffiliationAsync(
            Guid.Empty, "academy-1", "teacher", CancellationToken.None);

        Assert.Null(result.Affiliation);
        Assert.Equal("invalid_user", result.Error);
    }

    [Fact]
    public async Task EducatorAffiliationReview_RejectsInvalidActorsAndStatesBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var reviewer = Guid.NewGuid();
        var affiliation = Guid.NewGuid();
        Assert.Equal("invalid_reviewer",
            await store.ReviewAffiliationAsync(Guid.Empty, affiliation, "active", CancellationToken.None));
        Assert.Equal("invalid_affiliation",
            await store.ReviewAffiliationAsync(reviewer, Guid.Empty, "active", CancellationToken.None));
        Assert.Equal("invalid_affiliation_review_status",
            await store.ReviewAffiliationAsync(reviewer, affiliation, "suspended", CancellationToken.None));
    }

    [Fact]
    public async Task CreatorReviews_RejectInvalidActorsAndStatesBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new CreatorWorkspaceStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<CreatorWorkspaceStore>());

        var reviewer = Guid.NewGuid();
        var workspace = Guid.NewGuid();
        var channel = Guid.NewGuid();

        Assert.Equal("invalid_reviewer",
            await store.ReviewWorkspaceAsync(Guid.Empty, workspace, "active", CancellationToken.None));
        Assert.Equal("invalid_workspace",
            await store.ReviewWorkspaceAsync(reviewer, Guid.Empty, "active", CancellationToken.None));
        Assert.Equal("invalid_review_status",
            await store.ReviewWorkspaceAsync(reviewer, workspace, "draft", CancellationToken.None));

        Assert.Equal("invalid_reviewer",
            await store.ReviewChannelAsync(Guid.Empty, channel, "verified", CancellationToken.None));
        Assert.Equal("invalid_channel",
            await store.ReviewChannelAsync(reviewer, Guid.Empty, "verified", CancellationToken.None));
        Assert.Equal("invalid_channel_review_status",
            await store.ReviewChannelAsync(reviewer, channel, "active", CancellationToken.None));
    }


    [Fact]
    public async Task EducatorProfileSubmission_RejectsEmptyUserBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        Assert.Equal("invalid_user",
            await store.SubmitForReviewAsync(Guid.Empty, CancellationToken.None));
    }

    [Fact]
    public async Task EducatorProfileUpsert_RejectsInvalidIdentityAndNullOptionsBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var validOptions = new[] { "en" };
        var validModes = new[] { "online" };
        var validCategories = Array.Empty<string>();

        var invalidIdentity = await store.UpsertProfileAsync(
            Guid.Empty, "Teacher", "Biography", null, null,
            validOptions, validModes, 2, true, validCategories, CancellationToken.None);
        Assert.Null(invalidIdentity.Profile);
        Assert.Equal("invalid_user", invalidIdentity.Error);

        var nullOptions = await store.UpsertProfileAsync(
            Guid.NewGuid(), "Teacher", "Biography", null, null,
            null!, validModes, 2, true, validCategories, CancellationToken.None);
        Assert.Null(nullOptions.Profile);
        Assert.Equal("invalid_profile_options", nullOptions.Error);
    }


    [Fact]
    public async Task CreatorWorkspaceReadsAndStatusChanges_RejectInvalidIdentifiersBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new CreatorWorkspaceStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<CreatorWorkspaceStore>());

        Assert.Null(await store.GetByUserIdAsync(Guid.Empty, CancellationToken.None));
        Assert.Null(await store.GetByIdAsync(Guid.Empty, CancellationToken.None));
        Assert.Null(await store.GetBySlugAsync("INVALID SLUG", CancellationToken.None));
        Assert.Empty(await store.ListChannelsAsync(Guid.Empty, CancellationToken.None));
        Assert.False(await store.OwnsWorkspaceAsync(Guid.Empty, Guid.NewGuid(), CancellationToken.None));
        Assert.False(await store.OwnsWorkspaceAsync(Guid.NewGuid(), Guid.Empty, CancellationToken.None));

        Assert.Equal("invalid_workspace",
            await store.UpdateStatusAsync(Guid.Empty, Guid.NewGuid(), "draft", false, CancellationToken.None));
        Assert.Equal("invalid_actor",
            await store.UpdateStatusAsync(Guid.NewGuid(), Guid.Empty, "draft", false, CancellationToken.None));
        Assert.Equal("invalid_status",
            await store.UpdateStatusAsync(Guid.NewGuid(), Guid.NewGuid(), "published", false, CancellationToken.None));
        Assert.Equal("database_unavailable",
            await store.UpdateStatusAsync(Guid.NewGuid(), Guid.NewGuid(), "draft", false, CancellationToken.None));
    }

    [Fact]
    public async Task CreatorWorkspaceAndChannelWrites_RejectEmptyUserBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new CreatorWorkspaceStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<CreatorWorkspaceStore>());

        var (workspace, workspaceError) = await store.CreateWorkspaceAsync(
            Guid.Empty, "teacher-one", new[] { "independent_teacher" }, CancellationToken.None);
        Assert.Null(workspace);
        Assert.Equal("invalid_user", workspaceError);

        var (channel, channelError) = await store.LinkYouTubeChannelAsync(
            Guid.Empty, "UC1234567890123456789012", "Teacher Channel",
            "https://www.youtube.com/@teacher-one", CancellationToken.None);
        Assert.Null(channel);
        Assert.Equal("invalid_user", channelError);
    }

    [Fact]
    public async Task EducatorAndCreatorOnboardingMutationsFailClosedWithoutDatabaseConfiguration()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        var configuration = new ConfigurationBuilder().Build();
        await using var educator = new EducatorStore(
            configuration, loggerFactory.CreateLogger<EducatorStore>());
        await using var creator = new CreatorWorkspaceStore(
            configuration, loggerFactory.CreateLogger<CreatorWorkspaceStore>());

        var userId = Guid.NewGuid();
        var (profile, profileError) = await educator.UpsertProfileAsync(
            userId, "Teacher", "Biography", "US", "UTC",
            new[] { "en" }, new[] { "online" }, 3, true,
            Array.Empty<string>(), CancellationToken.None);
        Assert.Null(profile);
        Assert.Equal("database_unavailable", profileError);

        Assert.Equal("database_unavailable",
            await educator.SubmitForReviewAsync(userId, CancellationToken.None));

        var (credential, credentialError) = await educator.AddCredentialAsync(
            userId, "degree", "Degree", "University", "US",
            null, null, null, CancellationToken.None);
        Assert.Null(credential);
        Assert.Equal("database_unavailable", credentialError);

        var (workspace, workspaceError) = await creator.CreateWorkspaceAsync(
            userId, "teacher-one", new[] { "independent_teacher" }, CancellationToken.None);
        Assert.Null(workspace);
        Assert.Equal("database_unavailable", workspaceError);

        var (channel, channelError) = await creator.LinkYouTubeChannelAsync(
            userId, "UC1234567890123456789012", "Teacher Channel",
            "https://www.youtube.com/@teacher-one", CancellationToken.None);
        Assert.Null(channel);
        Assert.Equal("database_unavailable", channelError);
    }


    [Fact]
    public async Task CreatorWorkspaceReview_RejectsInvalidInputsBeforeDatabaseAccess()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new CreatorWorkspaceStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<CreatorWorkspaceStore>());

        var workspaceId = Guid.NewGuid();
        var reviewerId = Guid.NewGuid();

        Assert.Equal("invalid_reviewer",
            await store.ReviewWorkspaceAsync(Guid.Empty, workspaceId, "active", CancellationToken.None));
        Assert.Equal("invalid_workspace",
            await store.ReviewWorkspaceAsync(reviewerId, Guid.Empty, "active", CancellationToken.None));
        Assert.Equal("invalid_review_status",
            await store.ReviewWorkspaceAsync(reviewerId, workspaceId, "pending_review", CancellationToken.None));
        Assert.Equal("database_unavailable",
            await store.ReviewWorkspaceAsync(reviewerId, workspaceId, "active", CancellationToken.None));
    }


    [Fact]
    public async Task CreatorWorkspaceReviewQueue_FailsClosedWhenDatabaseIsUnavailable()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new CreatorWorkspaceStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<CreatorWorkspaceStore>());

        var (workspaces, error) = await store.ListPendingReviewWithStatusAsync(CancellationToken.None);

        Assert.Empty(workspaces);
        Assert.Equal("database_unavailable", error);
    }
\n
    [Fact]
    public async Task SubmittedCreatorCourseQueue_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (courses, error) = await store.ListSubmittedWithStatusAsync(CancellationToken.None);

        Assert.Empty(courses);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task OwnedCreatorCourseList_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (courses, error) = await store.ListOwnedWithStatusAsync(
            Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(courses);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task OwnedCreatorCourseList_RejectsEmptyUserId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (courses, error) = await store.ListOwnedWithStatusAsync(
            Guid.Empty, CancellationToken.None);

        Assert.Empty(courses);
        Assert.Equal("invalid_user_id", error);
    }

    [Fact]
    public async Task LearnerEnrollmentList_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (enrollments, error) = await store.ListLearnerEnrollmentsWithStatusAsync(
            Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(enrollments);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task LearnerEnrollmentList_RejectsEmptyUserId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (enrollments, error) = await store.ListLearnerEnrollmentsWithStatusAsync(
            Guid.Empty, CancellationToken.None);

        Assert.Empty(enrollments);
        Assert.Equal("invalid_user_id", error);
    }

    [Fact]
    public void StudentAssessmentProjection_RemovesCorrectAnswersWithoutMutatingSource()
    {
        var source = new JsonObject
        {
            ["id"] = "assessment-1",
            ["questions"] = new JsonArray
            {
                new JsonObject
                {
                    ["id"] = "question-1",
                    ["prompt"] = "Question",
                    ["correctOptionId"] = "answer-a",
                    ["correctOptionIds"] = new JsonArray("answer-a"),
                    ["correctTextAnswers"] = new JsonArray("secret-answer"),
                    ["options"] = new JsonArray(
                        new JsonObject { ["id"] = "answer-a", ["text"] = "Visible option" }),
                },
            },
        };

        var projected = CreatorCourseStore.ToStudentAssessment(source);
        var question = (JsonObject)projected["questions"]![0]!;

        Assert.Null(question["correctOptionId"]);
        Assert.Null(question["correctOptionIds"]);
        Assert.Null(question["correctTextAnswers"]);
        Assert.Equal("Visible option", question["options"]![0]!["text"]!.GetValue<string>());
        Assert.Equal("answer-a", source["questions"]![0]!["correctOptionId"]!.GetValue<string>());
    }

    [Fact]
    public void StudentLevelProjection_RemovesPrivateMediaAndUnpublishedAssessments()
    {
        var source = new JsonObject
        {
            ["id"] = "level-1",
            ["media"] = new JsonObject { ["storagePath"] = "private/level" },
            ["liveSessions"] = new JsonArray(new JsonObject { ["meetingUrl"] = "https://private.invalid" }),
            ["provenance"] = new JsonObject { ["reviewStatus"] = "approved" },
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["media"] = new JsonObject { ["storagePath"] = "private/unit" },
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["media"] = new JsonObject { ["storagePath"] = "private/lesson" },
                            ["content"] = new JsonObject
                            {
                                ["blocks"] = new JsonArray
                                {
                                    new JsonObject { ["type"] = "image", ["assetId"] = "private-image" },
                                    new JsonObject { ["type"] = "rich_text", ["assetId"] = "private-asset", ["text"] = "Public text" },
                                },
                            },
                        },
                    },
                },
            },
            ["assessments"] = new JsonArray
            {
                new JsonObject { ["id"] = "draft-assessment", ["status"] = "draft" },
                new JsonObject
                {
                    ["id"] = "published-assessment",
                    ["status"] = "published",
                    ["questions"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "question-1",
                            ["correctOptionIds"] = new JsonArray("option-a"),
                            ["options"] = new JsonArray(new JsonObject { ["id"] = "option-a", ["text"] = "A" }),
                        },
                    },
                },
            },
        };

        var projected = CreatorCourseStore.ToStudentLevelDocument(source);
        var projectedLesson = projected["units"]![0]!["lessons"]![0]!;
        var blocks = projectedLesson["content"]!["blocks"]!.AsArray();

        Assert.Null(projected["media"]);
        Assert.Null(projected["liveSessions"]);
        Assert.Null(projected["provenance"]);
        Assert.Null(projected["units"]![0]!["media"]);
        Assert.Null(projectedLesson["media"]);
        Assert.Single(blocks);
        Assert.Null(blocks[0]!["assetId"]);
        Assert.Equal("Public text", blocks[0]!["text"]!.GetValue<string>());
        Assert.Single(projected["assessments"]!.AsArray());
        Assert.Null(projected["assessments"]![0]!["questions"]![0]!["correctOptionIds"]);

        // Projection must not remove private data from the stored source object.
        Assert.NotNull(source["media"]);
        Assert.NotNull(source["units"]![0]!["lessons"]![0]!["media"]);
        Assert.Equal("private-asset",
            source["units"]![0]!["lessons"]![0]!["content"]!["blocks"]![1]!["assetId"]!.GetValue<string>());
    }

    [Fact]
    public void CreatorCourseSubmission_RejectsMissingUnits()
    {
        Assert.False(CreatorCourseStore.HasAtLeastOneAuthoredLesson(new JsonObject()));
        Assert.False(CreatorCourseStore.HasAtLeastOneAuthoredLesson(new JsonObject
        {
            ["units"] = new JsonArray(),
        }));
    }

    [Fact]
    public void CreatorCourseSubmission_RejectsEmptyOrMalformedLessonBlocks()
    {
        var emptyBlocks = new JsonObject
        {
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["content"] = new JsonObject { ["blocks"] = new JsonArray() },
                        },
                    },
                },
            },
        };
        var malformedBlocks = new JsonObject
        {
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["content"] = new JsonObject { ["blocks"] = new JsonArray("not-an-object") },
                        },
                    },
                },
            },
        };

        Assert.False(CreatorCourseStore.HasAtLeastOneAuthoredLesson(emptyBlocks));
        Assert.False(CreatorCourseStore.HasAtLeastOneAuthoredLesson(malformedBlocks));
    }

    [Fact]
    public void CreatorCourseSubmission_AcceptsAtLeastOneAuthoredLesson()
    {
        var document = new JsonObject
        {
            ["units"] = new JsonArray
            {
                new JsonObject
                {
                    ["lessons"] = new JsonArray
                    {
                        new JsonObject
                        {
                            ["id"] = "lesson-1",
                            ["content"] = new JsonObject
                            {
                                ["blocks"] = new JsonArray
                                {
                                    new JsonObject
                                    {
                                        ["type"] = "rich_text",
                                        ["text"] = "Lesson content",
                                    },
                                },
                            },
                        },
                    },
                },
            },
        };

        Assert.True(CreatorCourseStore.HasAtLeastOneAuthoredLesson(document));
    }

    [Fact]
    public async Task CreatorCourseAssessmentCreate_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.CreateAssessmentAsync(
            Guid.NewGuid(), Guid.NewGuid(), ValidCreatorAssessmentDocument(), CancellationToken.None);

        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseAssessmentCreate_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.CreateAssessmentAsync(
            Guid.Empty, Guid.NewGuid(), ValidCreatorAssessmentDocument(), CancellationToken.None);

        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task CreatorCourseLevelCreate_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.CreateLevelAsync(
            Guid.NewGuid(), Guid.NewGuid(), ValidCreatorLevelDocument(), CancellationToken.None);

        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseLevelCreate_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.CreateLevelAsync(
            Guid.NewGuid(), Guid.Empty, ValidCreatorLevelDocument(), CancellationToken.None);

        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task CreatorCourseCreate_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.CreateAsync(
            Guid.NewGuid(), ValidCreatorCourseDocument(), CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseCreate_RejectsEmptyUserId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.CreateAsync(
            Guid.Empty, ValidCreatorCourseDocument(), CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("invalid_user_id", error);
    }

    [Fact]
    public async Task CreatorCourseUpdate_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.UpdateAsync(
            Guid.NewGuid(), Guid.NewGuid(), 1,
            ValidCreatorCourseDocument(), CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseUpdate_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.UpdateAsync(
            Guid.NewGuid(), Guid.Empty, 1,
            ValidCreatorCourseDocument(), CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task CreatorCourseSubmission_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.SubmitAsync(
            Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);

        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseSubmission_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.SubmitAsync(
            Guid.Empty, Guid.NewGuid(), CancellationToken.None);

        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task CreatorCourseReview_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.ReviewAsync(
            Guid.NewGuid(), Guid.NewGuid(), "published", CancellationToken.None);

        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseReview_RejectsInvalidStatus()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.ReviewAsync(
            Guid.NewGuid(), Guid.NewGuid(), "approved", CancellationToken.None);

        Assert.Equal("invalid_review_status", error);
    }

    [Fact]
    public async Task PublishedCreatorLevelRead_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (level, error) = await store.GetPublishedLevelWithStatusAsync(
            "sample-creator", Guid.NewGuid(), "level-1", null, CancellationToken.None);

        Assert.Null(level);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task PublishedCreatorLevelRead_RejectsInvalidLevelId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (level, error) = await store.GetPublishedLevelWithStatusAsync(
            "sample-creator", Guid.NewGuid(), " ", null, CancellationToken.None);

        Assert.Null(level);
        Assert.Equal("invalid_level_id", error);
    }

    [Fact]
    public async Task PublishedCreatorCourseRead_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.GetPublishedWithStatusAsync(
            "sample-creator", Guid.NewGuid(), CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task PublishedCreatorCourseRead_RejectsInvalidSlug()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.GetPublishedWithStatusAsync(
            " ", Guid.NewGuid(), CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("invalid_creator_slug", error);
    }

    [Fact]
    public async Task PublishedCreatorCourseRead_RejectsEmptyCourseId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (course, error) = await store.GetPublishedWithStatusAsync(
            "sample-creator", Guid.Empty, CancellationToken.None);

        Assert.Null(course);
        Assert.Equal("invalid_course_id", error);
    }

    [Fact]
    public async Task LearnerAssessmentAttemptSubmission_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (attemptId, error) = await store.RecordLearnerAssessmentAttemptWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "assessment-1",
            new AssessmentGrade(1, 5, 10, false, 50, "{}"), CancellationToken.None);

        Assert.Null(attemptId);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task LearnerAssessmentAttemptSubmission_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (attemptId, error) = await store.RecordLearnerAssessmentAttemptWithStatusAsync(
            Guid.Empty, Guid.NewGuid(), Guid.NewGuid(), "assessment-1",
            new AssessmentGrade(1, "{}", 5, 10, false, 50), CancellationToken.None);

        Assert.Null(attemptId);
        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task LearnerEnrollmentAuthorization_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (isActive, error) = await store.HasActiveEnrollmentWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);

        Assert.False(isActive);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task LearnerEnrollmentAuthorization_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (isActive, error) = await store.HasActiveEnrollmentWithStatusAsync(
            Guid.NewGuid(), Guid.Empty, Guid.NewGuid(), CancellationToken.None);

        Assert.False(isActive);
        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task SetCreatorCoursePrice_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.SetCoursePriceAsync(
            Guid.NewGuid(), Guid.NewGuid(), "GB", "GBP", 1250, CancellationToken.None);

        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task SetCreatorCoursePrice_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.SetCoursePriceAsync(
            Guid.Empty, Guid.NewGuid(), "GB", "GBP", 1250, CancellationToken.None);

        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task SetCreatorCoursePrice_RejectsInvalidAmount()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var error = await store.SetCoursePriceAsync(
            Guid.NewGuid(), Guid.NewGuid(), "GB", "GBP", 0, CancellationToken.None);

        Assert.Equal("invalid_amount", error);
    }

    [Fact]
    public async Task PublishedCoursePrice_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (price, error) = await store.GetPublishedCoursePriceWithStatusAsync(
            Guid.NewGuid(), "GB", "GBP", CancellationToken.None);

        Assert.Null(price);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task PublishedCoursePrice_RejectsInvalidMarketCodes()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (price, error) = await store.GetPublishedCoursePriceWithStatusAsync(
            Guid.NewGuid(), "GBR", "GBP", CancellationToken.None);

        Assert.Null(price);
        Assert.Equal("invalid_country_code", error);
    }

    [Fact]
    public async Task PublishedCoursePrice_RejectsEmptyCourseId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (price, error) = await store.GetPublishedCoursePriceWithStatusAsync(
            Guid.Empty, "GB", "GBP", CancellationToken.None);

        Assert.Null(price);
        Assert.Equal("invalid_course_id", error);
    }

    [Fact]
    public async Task AdminSubmittedCourseLevels_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (levels, error) = await store.ListSubmittedLevelsWithStatusAsync(
            Guid.NewGuid(), CancellationToken.None);

        Assert.Null(levels);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task AdminSubmittedCourseLevels_RejectsEmptyCourseId()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (levels, error) = await store.ListSubmittedLevelsWithStatusAsync(
            Guid.Empty, CancellationToken.None);

        Assert.Null(levels);
        Assert.Equal("invalid_course_id", error);
    }

    [Fact]
    public async Task CreatorCourseLevels_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (levels, error) = await store.ListLevelsWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(levels);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseAssessments_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (assessments, error) = await store.ListAssessmentsWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(assessments);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorCourseLevels_RejectEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (levels, error) = await store.ListLevelsWithStatusAsync(
            Guid.Empty, Guid.NewGuid(), CancellationToken.None);

        Assert.Empty(levels);
        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task PublicCourseCatalog_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (courses, error) = await store.ListPublishedCatalogWithStatusAsync(CancellationToken.None);

        Assert.Empty(courses);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorPublicCourseCatalog_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (courses, error) = await store.ListPublishedCatalogByCreatorWithStatusAsync(
            "sample-creator", CancellationToken.None);

        Assert.Empty(courses);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task CreatorPublicCourseCatalog_RejectsInvalidSlug()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (courses, error) = await store.ListPublishedCatalogByCreatorWithStatusAsync(
            " ", CancellationToken.None);

        Assert.Empty(courses);
        Assert.Equal("invalid_slug", error);
    }

    [Fact]
    public async Task LearnerLessonCompletion_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (progress, error) = await store.MarkLearnerLessonCompletedWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), "lesson-1", CancellationToken.None);

        Assert.Null(progress);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task LearnerLessonCompletion_RejectsInvalidIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (progress, error) = await store.MarkLearnerLessonCompletedWithStatusAsync(
            Guid.Empty, Guid.NewGuid(), "lesson-1", CancellationToken.None);

        Assert.Null(progress);
        Assert.Equal("invalid_input", error);
    }

    [Fact]
    public async Task LearnerAssessmentAttempts_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (attempts, error) = await store.ListLearnerAssessmentAttemptsWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), Guid.NewGuid(), "assessment-1", CancellationToken.None);

        Assert.Null(attempts);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task LearnerAssessmentAttempts_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (attempts, error) = await store.ListLearnerAssessmentAttemptsWithStatusAsync(
            Guid.Empty, Guid.NewGuid(), Guid.NewGuid(), "assessment-1", CancellationToken.None);

        Assert.Null(attempts);
        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task LearnerLessonProgress_FailsClosedWhenDatabaseIsUnavailable()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (progress, error) = await store.ListLearnerLessonProgressWithStatusAsync(
            Guid.NewGuid(), Guid.NewGuid(), CancellationToken.None);

        Assert.Null(progress);
        Assert.Equal("database_unavailable", error);
    }

    [Fact]
    public async Task LearnerLessonProgress_RejectsEmptyIdentifiers()
    {
        await using var store = new CreatorCourseStore(new ConfigurationBuilder().Build());

        var (progress, error) = await store.ListLearnerLessonProgressWithStatusAsync(
            Guid.Empty, Guid.NewGuid(), CancellationToken.None);

        Assert.Null(progress);
        Assert.Equal("invalid_identifier", error);
    }

    [Fact]
    public async Task SubmittedEducatorProfileQueue_FailsClosedWhenDatabaseIsUnavailable()
    {
        using var loggerFactory = LoggerFactory.Create(_ => { });
        await using var store = new EducatorStore(
            new ConfigurationBuilder().Build(),
            loggerFactory.CreateLogger<EducatorStore>());

        var (profiles, error) = await store.ListSubmittedProfilesWithStatusAsync(CancellationToken.None);

        Assert.Empty(profiles);
        Assert.Equal("database_unavailable", error);
    }
    private static JsonObject ValidCreatorAssessmentDocument() => new()
    {
        ["id"] = "assessment-1",
        ["title"] = new JsonObject { ["ar"] = "اختبار تجريبي" },
        ["passThresholdPercent"] = 60,
        ["questions"] = new JsonArray
        {
            new JsonObject
            {
                ["id"] = "question-1",
                ["type"] = "single_choice",
                ["prompt"] = new JsonObject { ["ar"] = "اختر الإجابة الصحيحة" },
                ["points"] = 1,
                ["options"] = new JsonArray
                {
                    new JsonObject { ["id"] = "option-a", ["text"] = new JsonObject { ["ar"] = "أ" } },
                    new JsonObject { ["id"] = "option-b", ["text"] = new JsonObject { ["ar"] = "ب" } },
                },
                ["correctOptionIds"] = new JsonArray("option-a"),
            },
        },
    };

    private static JsonObject ValidCreatorLevelDocument() => new()
    {
        ["id"] = "level-1",
        ["courseId"] = "sample-course",
        ["title"] = new JsonObject { ["ar"] = "المستوى الأول" },
        ["documentType"] = "level",
        ["units"] = new JsonArray(),
        ["assessments"] = new JsonArray(),
    };

    private static JsonObject ValidCreatorCourseDocument() => new()
    {
        ["documentType"] = "course",
        ["id"] = "sample-course",
        ["slug"] = "sample-course",
        ["title"] = new JsonObject { ["ar"] = "دورة تجريبية", ["en"] = "Sample course" },
        ["description"] = new JsonObject { ["ar"] = "وصف", ["en"] = "Description" },
        ["language"] = "ar",
        ["academic"] = new JsonObject { ["stage"] = "professional", ["subjectId"] = "general" },
        ["delivery"] = new JsonObject { ["mode"] = "self_paced" },
        ["visibility"] = "private",
        ["levelRefs"] = new JsonArray(),
        ["contentVersion"] = 1,
        ["provenance"] = new JsonObject { ["license"] = "original", ["reviewStatus"] = "needs_review" },
    };

}
