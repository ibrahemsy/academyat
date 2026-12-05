from typing import Annotated, Literal

from pydantic import BaseModel, ConfigDict, Field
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


class CourseRecommendationRequest(ContractModel):
    goal: str = Field(min_length=2, max_length=300)
    interests: list[ShortText] = Field(default_factory=list, max_length=20)
    learner_level: LearnerLevel = "unknown"
    # The caller must supply only published courses visible to this user.
    candidates: list[CourseCandidate] = Field(min_length=1, max_length=100)


class CourseRecommendation(ContractModel):
    academy_id: str
    course_id: str
    score: int = Field(ge=0, le=100)
    matched_terms: list[str]
    rationale: str


class CourseRecommendationResponse(ContractModel):
    ranking_method: Literal["transparent-rules-v1"] = "transparent-rules-v1"
    recommendations: list[CourseRecommendation]
