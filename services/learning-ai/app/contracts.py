import re
from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field, field_validator, model_validator
from pydantic.alias_generators import to_camel


class ContractModel(BaseModel):
    model_config = ConfigDict(
        extra="forbid",
        alias_generator=to_camel,
        populate_by_name=True,
    )


ShortText = Annotated[str, Field(min_length=1, max_length=100)]

LearnerLevel = Literal["unknown", "beginner", "intermediate", "advanced"]
CourseLevel = Literal["all_levels", "beginner", "intermediate", "advanced"]


class CourseCandidate(ContractModel):
    academy_id: str = Field(min_length=1, max_length=80)
    course_id: str = Field(min_length=1, max_length=80)
    title: str = Field(min_length=1, max_length=200)
    summary: str = Field(default="", max_length=1_000)
    topics: list[ShortText] = Field(default_factory=list, max_length=30)
    level: CourseLevel = "all_levels"

    @field_validator("title")
    @classmethod
    def validate_title_not_blank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("title_required")
        return value

    @field_validator("topics")
    @classmethod
    def validate_topics_not_blank(cls, values: list[str]) -> list[str]:
        if any(not value.strip() for value in values):
            raise ValueError("topic_required")
        return values

    @field_validator("academy_id", "course_id")
    @classmethod
    def validate_identifier(cls, value: str) -> str:
        if re.fullmatch(r"[A-Za-z0-9][A-Za-z0-9_-]{0,79}", value) is None:
            raise ValueError("identifier_format_invalid")
        return value


class CourseRecommendationRequest(ContractModel):
    goal: str = Field(min_length=2, max_length=300)
    interests: list[ShortText] = Field(default_factory=list, max_length=20)
    learner_level: LearnerLevel = "unknown"
    # The caller must supply only published courses visible to this user.
    candidates: list[CourseCandidate] = Field(min_length=1, max_length=100)

    @field_validator("goal")
    @classmethod
    def validate_goal_not_blank(cls, value: str) -> str:
        if not value.strip():
            raise ValueError("goal_required")
        return value

    @field_validator("interests")
    @classmethod
    def validate_interests_not_blank(cls, values: list[str]) -> list[str]:
        if any(not value.strip() for value in values):
            raise ValueError("interest_required")
        return values

    @model_validator(mode="after")
    def reject_duplicate_candidates(self):
        identities = [(item.academy_id.casefold(), item.course_id.casefold()) for item in self.candidates]
        if len(identities) != len(set(identities)):
            raise ValueError("duplicate_course_candidate")
        return self


class CourseRecommendation(ContractModel):
    academy_id: str
    course_id: str
    score: int = Field(ge=0, le=100)
    matched_terms: list[str]
    rationale: str


class CourseRecommendationResponse(ContractModel):
    ranking_method: Literal["transparent-rules-v1"] = "transparent-rules-v1"
    recommendations: list[CourseRecommendation]
