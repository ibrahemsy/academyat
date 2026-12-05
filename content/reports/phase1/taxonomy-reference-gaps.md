# Taxonomy reference audit — Phase 1

Generated from `work/chatgpt-global-curriculum`.

## Result

- Education stages: 4
- Tracks: 16
- Unique specialization references in stage tracks: 94
- IDs found anywhere in the current taxonomy document: 23
- Unresolved stage references: **94**

The stage catalog and global taxonomy currently describe different identifier sets. The stage catalog references subject/track identifiers such as `english`, `mathematics`, and `physics`, while the taxonomy document currently contains broad specialization and subcategory identifiers. Do not assume these identifiers are interchangeable.

## Unresolved identifiers

- `accounting`
- `agricultural`
- `agriculture`
- `arabic`
- `arabic-literacy`
- `arabic-literature`
- `architecture`
- `architecture-design`
- `artificial-intelligence`
- `arts`
- `biology`
- `business-administration`
- `chemical-engineering`
- `chemistry`
- `civil-engineering`
- `cloud-computing`
- `commercial`
- `communication`
- `computer-science`
- `curriculum-design`
- `cybersecurity`
- `data-science`
- `dentistry`
- `digital-literacy`
- `digital-marketing`
- `earth-science`
- `economics`
- `educational-psychology`
- `educational-technology`
- `electrical-engineering`
- `electronics`
- `english`
- `entrepreneurship`
- `environmental-science`
- `film`
- `finance`
- `fine-arts`
- `food-science`
- `forestry`
- `geography`
- `graphic-design`
- `health-foundations`
- `history`
- `hospitality`
- `human-resources`
- `industrial`
- `information-systems`
- `information-technology`
- `international-relations`
- `languages`
- `law`
- `life-skills`
- `literature`
- `management-information-systems`
- `marketing`
- `mathematics`
- `mathematics-foundations`
- `mechanical-engineering`
- `mechatronics`
- `media`
- `medical-laboratory`
- `medicine`
- `music`
- `networks`
- `nursing`
- `nutrition`
- `office`
- `pharmacy`
- `philosophy`
- `photography`
- `physical-education`
- `physics`
- `physiotherapy`
- `political-science`
- `professional-certifications`
- `project-management`
- `psychology`
- `public-administration`
- `public-health`
- `renewable-energy`
- `science`
- `science-foundations`
- `second-languages`
- `social-sciences`
- `social-studies`
- `sociology`
- `software-engineering`
- `special-education`
- `statistics`
- `teacher-education`
- `technical-trades`
- `technology`
- `veterinary-science`
- `water-resources`

## Required resolution before publishing

1. Agree on a canonical taxonomy model and distinguish stage, track, subject, specialization, and subcategory IDs.
2. Either add the missing subject/specialization records with reviewed Arabic and English titles, or update stage references to canonical IDs. Do not auto-generate Arabic labels from slugs.
3. Add automated referential-integrity validation to CI so every stage reference resolves to exactly one canonical taxonomy node.
4. Keep imported and enriched course content in `draft` until academic review and licensing review are complete.

This report is a structural audit, not approval of the educational content or its distribution rights.
