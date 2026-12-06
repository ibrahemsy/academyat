using System.Text.Json.Nodes;
using Academiyat.Api;
using Xunit;

namespace Academiyat.Api.Tests;

public sealed class CreatorCourseDocumentTests
{
    private static JsonObject ValidDocument() => JsonNode.Parse("""
    {
      "schemaVersion": "1.0.0",
      "documentType": "course",
      "id": "intro-programming",
      "slug": "intro-programming",
      "title": { "ar": "مقدمة البرمجة", "en": "Introduction to Programming" },
      "description": { "ar": "وصف الدورة", "en": "Course description" },
      "academic": { "stage": "professional", "subjectId": "programming" },
      "delivery": { "mode": "self_paced" },
      "status": "draft",
      "visibility": "private",
      "language": "ar",
      "levelRefs": [],
      "contentVersion": 1,
      "provenance": { "license": "CC-BY-4.0", "reviewStatus": "needs_review" }
    }
    """)!.AsObject();

    [Fact]
    public void PublicCreatorCourseCatalogItem_ContainsOnlyStudentFacingSummary()
    {
        var item = new CreatorCourseCatalogItem(
            Guid.NewGuid(), "public-teacher", "مدرّس", "مقدمة البرمجة",
            "دورة للمبتدئين", "ar", 3, DateTimeOffset.UtcNow);

        Assert.Equal("public-teacher", item.PublicSlug);
        Assert.Equal(3, item.LevelCount);
        var fields = typeof(CreatorCourseCatalogItem).GetProperties()
            .Select(property => property.Name).ToArray();
        Assert.DoesNotContain("CourseDocument", fields);
        Assert.DoesNotContain("AnswerKey", fields);
        Assert.DoesNotContain("CreatorUserId", fields);
    }

    [Fact]
    public void ToStudentAssessment_RemovesAllAnswerKeysButKeepsQuestionOptions()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz",
          "questions": [
            {
              "id": "q1",
              "options": [{"id": "a", "text": {"ar": "أ"}}, {"id": "b", "text": {"ar": "ب"}}],
              "correctOptionId": "a",
              "correctOptionIds": ["a"],
              "correctTextAnswers": ["answer"]
            }
          ]
        }
        """)!.AsObject();

        var projected = CreatorCourseStore.ToStudentAssessment(assessment);
        var question = projected["questions"]![0]!.AsObject();

        Assert.Null(question["correctOptionId"]);
        Assert.Null(question["correctOptionIds"]);
        Assert.Null(question["correctTextAnswers"]);
        Assert.Equal(2, question["options"]!.AsArray().Count);
        Assert.NotNull(assessment["questions"]![0]!["correctOptionIds"]);
    }

    [Fact]
    public void ToStudentLevelDocument_OnlyIncludesPublishedAssessmentsAndSanitizesKeys()
    {
        var level = JsonNode.Parse("""
        {
          "id": "level-1",
          "assessments": [
            {
              "id": "published-quiz",
              "status": "published",
              "questions": [{"id": "q1", "correctOptionIds": ["a"]}]
            },
            {
              "id": "draft-quiz",
              "status": "draft",
              "questions": [{"id": "q2", "correctOptionIds": ["b"]}]
            }
          ]
        }
        """)!.AsObject();

        var projected = CreatorCourseStore.ToStudentLevelDocument(level);
        var assessments = projected["assessments"]!.AsArray();

        Assert.Single(assessments);
        Assert.Equal("published-quiz", assessments[0]!["id"]!.GetValue<string>());
        Assert.Null(assessments[0]!["questions"]![0]!["correctOptionIds"]);
        Assert.Equal(2, level["assessments"]!.AsArray().Count);
    }

    [Fact]
    public void IsValidCourseDocument_AcceptsCanonicalLocalizedCourseDocument()
    {
        Assert.True(CreatorCourseStore.IsValidCourseDocument(ValidDocument()));
    }

    [Fact]
    public void IsValidCourseDocument_RejectsMissingLevelReferences()
    {
        var document = ValidDocument();
        document.Remove("levelRefs");

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }

    [Theory]
    [InlineData("unsupported")]
    [InlineData("EN-us")]
    [InlineData("")]
    public void IsValidCourseDocument_RejectsInvalidLanguageCode(string language)
    {
        var document = ValidDocument();
        document["language"] = language;

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }

    [Fact]
    public void IsValidCourseDocument_RejectsWrongJsonValueTypesWithoutThrowing()
    {
        var document = ValidDocument();
        document["language"] = 42;
        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));

        document = ValidDocument();
        document["academic"] = "not-an-object";
        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }

    [Fact]
    public void IsValidAssessmentDocument_AcceptsMultipleChoiceWithCorrectOptionIds()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار", "en": "Quiz" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "points": 1,
              "prompt": { "ar": "اختر الإجابة", "en": "Choose the answer" },
              "options": [
                { "id": "a", "text": { "ar": "أ", "en": "A" } },
                { "id": "b", "text": { "ar": "ب", "en": "B" } }
              ],
              "correctOptionIds": ["a"]
            }
          ]
        }
        """)!.AsObject();

        Assert.True(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_RejectsOptionsWithoutLocalizedLabels()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "points": 1,
              "prompt": { "ar": "سؤال" },
              "options": [
                { "id": "a", "text": { "ar": "الخيار أ" } },
                { "id": "b", "text": {} }
              ],
              "correctOptionIds": ["a"]
            }
          ]
        }
        """)!.AsObject();

        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_RejectsUnknownCorrectOptionAndDuplicateQuestionIds()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "points": 1,
              "prompt": { "ar": "سؤال" },
              "options": [{ "id": "a" }, { "id": "b" }],
              "correctOptionIds": ["missing"]
            }
          ]
        }
        """)!.AsObject();
        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));

        var questions = assessment["questions"]!.AsArray();
        questions.Add(questions[0]!.DeepClone());
        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_RejectsMultipleCorrectAnswersForSingleChoice()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-1",
          "title": { "ar": "اختبار" },
          "questions": [
            {
              "id": "q1",
              "type": "single_choice",
              "points": 1,
              "prompt": { "ar": "سؤال" },
              "options": [{ "id": "a" }, { "id": "b" }],
              "correctOptionIds": ["a", "b"]
            }
          ]
        }
        """)!.AsObject();

        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
        assessment["passThresholdPercent"] = 120;
        assessment["questions"]![0]!["correctOptionIds"] = new JsonArray("a");
        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_AcceptsShortAnswerWithTextAnswerKey()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-short",
          "title": { "ar": "إجابة قصيرة", "en": "Short answer" },
          "questions": [
            {
              "id": "q-short",
              "type": "short_answer",
              "points": 2,
              "prompt": { "ar": "ما عاصمة فرنسا؟", "en": "What is the capital of France?" },
              "correctTextAnswers": ["Paris", "City of Paris"]
            }
          ]
        }
        """)!.AsObject();

        Assert.True(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Theory]
    [InlineData("[]")]
    [InlineData("[\"\"]")]
    [InlineData("[\"Paris\", \" paris \"]")]
    public void IsValidAssessmentDocument_RejectsInvalidShortAnswerKeys(string answersJson)
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-short",
          "title": { "ar": "إجابة قصيرة" },
          "questions": [
            {
              "id": "q-short",
              "type": "short_answer",
              "points": 1,
              "prompt": { "ar": "سؤال" },
              "correctTextAnswers": ["Paris"]
            }
          ]
        }
        """)!.AsObject();
        assessment["questions"]![0]!["correctTextAnswers"] = JsonNode.Parse(answersJson);

        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    [Fact]
    public void IsValidAssessmentDocument_RejectsShortAnswerWithoutTextAnswerKey()
    {
        var assessment = JsonNode.Parse("""
        {
          "id": "quiz-short",
          "title": { "ar": "إجابة قصيرة" },
          "questions": [
            {
              "id": "q-short",
              "type": "short_answer",
              "points": 1,
              "prompt": { "ar": "سؤال" }
            }
          ]
        }
        """)!.AsObject();

        Assert.False(CreatorCourseStore.IsValidAssessmentDocument(assessment));
    }

    private static JsonObject ValidLevelDocument() => JsonNode.Parse("""
    {
      "schemaVersion": "1.0.0",
      "documentType": "level",
      "id": "beginner",
      "courseId": "course-guid",
      "title": { "ar": "المبتدئ", "en": "Beginner" },
      "status": "draft",
      "version": 1,
      "units": [
        {
          "id": "unit-1",
          "title": { "ar": "الوحدة الأولى", "en": "Unit One" },
          "order": 0,
          "lessons": [
            {
              "id": "lesson-1",
              "title": { "ar": "الدرس الأول", "en": "Lesson One" },
              "order": 0,
              "status": "draft",
              "contentVersion": 1,
              "content": { "blocks": [
                { "type": "text", "text": { "ar": "محتوى", "en": "Content" } }
              ] }
            }
          ]
        }
      ],
      "assessments": [],
      "provenance": { "license": "all-rights-reserved", "reviewStatus": "needs_review" }
    }
    """)!.AsObject();

    [Fact]
    public void IsValidLevelDocument_AcceptsCanonicalNestedLevelAndLesson()
    {
        Assert.True(CreatorCourseStore.IsValidLevelDocument(ValidLevelDocument()));
    }

    [Fact]
    public void HasAtLeastOneAuthoredLesson_RequiresNonEmptyLessonBlocks()
    {
        Assert.True(CreatorCourseStore.HasAtLeastOneAuthoredLesson(ValidLevelDocument()));

        var emptyUnits = ValidLevelDocument();
        emptyUnits["units"] = new JsonArray();
        Assert.False(CreatorCourseStore.HasAtLeastOneAuthoredLesson(emptyUnits));

        var emptyLesson = ValidLevelDocument();
        emptyLesson["units"]![0]!["lessons"]![0]!["content"]!["blocks"] = new JsonArray();
        Assert.False(CreatorCourseStore.HasAtLeastOneAuthoredLesson(emptyLesson));
    }

    [Fact]
    public void IsValidLevelDocument_RejectsDuplicateNestedIdsAndInvalidLessonBlocks()
    {
        var document = ValidLevelDocument();
        var unit = document["units"]![0]!;
        unit["lessons"]!.AsArray().Add(unit["lessons"]![0]!.DeepClone());
        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));

        document = ValidLevelDocument();
        document["units"]![0]!["lessons"]![0]!["content"]!["blocks"]![0]!["type"] = "script";
        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Theory]
    [InlineData("")]
    [InlineData("../outside")]
    [InlineData("level with spaces")]
    public void IsValidLevelDocument_RejectsUnsafeIds(string id)
    {
        var document = ValidLevelDocument();
        document["id"] = id;

        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Fact]
    public void IsValidLevelDocument_RejectsMoreThanOneHundredUnits()
    {
        var document = ValidLevelDocument();
        var template = document["units"]![0]!.DeepClone();
        for (var index = 1; index < 101; index++)
        {
            var unit = template.DeepClone().AsObject();
            unit["id"] = "unit-" + index;
            unit["order"] = index * 1000;
            document["units"]!.AsArray().Add(unit);
        }

        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Fact]
    public void IsValidLevelDocument_RejectsMissingUnitsOrLocalizedTitle()
    {
        var document = ValidLevelDocument();
        document.Remove("units");
        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));

        document = ValidLevelDocument();
        document["title"] = new JsonObject();
        Assert.False(CreatorCourseStore.IsValidLevelDocument(document));
    }

    [Fact]
    public void ToStudentLevelDocument_RemovesPrivateMediaMeetingAndReviewMetadata()
    {
        var level = JsonNode.Parse("""
        {
          "id":"level-1",
          "media":{"videos":[{"assetId":"private-video-asset","provider":"private_storage","streamingOnly":true}],"pdfs":[]},
          "liveSessions":[{"id":"session-1","meetingUrl":"https://meet.google.com/private-room"}],
          "provenance":{"license":"private-license","sourceRepository":"internal-repo","reviewStatus":"approved"},
          "units":[
            {
              "id":"unit-1",
              "media":{"pdfs":[{"assetId":"private-unit-pdf","placement":"unit_resource","allowDownload":false}]},
              "lessons":[
                {
                  "id":"lesson-1",
                  "media":{"videos":[{"assetId":"private-lesson-video","provider":"private_storage","streamingOnly":true}]},
                  "content":{"blocks":[
                    {"type":"text","text":{"ar":"نص الدرس"}},
                    {"type":"image","assetId":"private-inline-image"},
                    {"type":"code","code":"print('hello')","assetId":"private-code-asset"}
                  ]}
                }
              ]
            }
          ],
          "assessments":[
            {"id":"published-quiz","status":"published","questions":[{"id":"q1","type":"single_choice","correctOptionIds":["a"],"options":[{"id":"a","text":{"ar":"أ"}}]}]},
            {"id":"draft-quiz","status":"draft","questions":[]}
          ]
        }
        """)!.AsObject();

        var result = CreatorCourseStore.ToStudentLevelDocument(level);
        Assert.Null(result["media"]);
        Assert.Null(result["liveSessions"]);
        Assert.Null(result["provenance"]);
        var unit = result["units"]![0]!;
        Assert.Null(unit["media"]);
        var lesson = unit["lessons"]![0]!;
        Assert.Null(lesson["media"]);
        var blocks = lesson["content"]!["blocks"]!.AsArray();
        Assert.Equal(2, blocks.Count);
        Assert.Null(blocks[1]!["assetId"]);
        Assert.Equal("published-quiz", result["assessments"]![0]!["id"]!.GetValue<string>());
        Assert.Null(result["assessments"]![0]!["questions"]![0]!["correctOptionIds"]);
    }

    [Fact]
    public void IsValidCourseDocument_RejectsMissingRightsProvenance()
    {
        var document = ValidDocument();
        document.Remove("provenance");

        Assert.False(CreatorCourseStore.IsValidCourseDocument(document));
    }
}
