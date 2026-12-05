-- Run after 20261206_educator_lifecycle.sql against a disposable or target Academiyat database.
DO $$
BEGIN
    IF to_regclass('public.educator_profiles') IS NULL
       OR to_regclass('public.educator_categories') IS NULL
       OR to_regclass('public.educator_profile_categories') IS NULL
       OR to_regclass('public.educator_credentials') IS NULL
       OR to_regclass('public.educator_affiliations') IS NULL THEN
        RAISE EXCEPTION 'Educator lifecycle migration is incomplete: one or more tables are missing';
    END IF;

    IF NOT EXISTS (
        SELECT 1 FROM educator_categories
        WHERE code = 'university_faculty'
    ) OR NOT EXISTS (
        SELECT 1 FROM educator_categories
        WHERE code = 'professional_trainer'
    ) OR NOT EXISTS (
        SELECT 1 FROM educator_categories
        WHERE code = 'school_teacher'
    ) THEN
        RAISE EXCEPTION 'Educator category seed data is incomplete';
    END IF;

    IF NOT EXISTS (
        SELECT 1
        FROM information_schema.columns
        WHERE table_schema = 'public'
          AND table_name = 'academy_course_instructors'
          AND column_name = 'responsibility'
    ) THEN
        RAISE EXCEPTION 'Course educator responsibility column is missing';
    END IF;
END
$$;

SELECT
    (SELECT count(*) FROM educator_categories WHERE is_active) AS active_educator_categories,
    (SELECT count(*) FROM information_schema.tables
     WHERE table_schema = 'public'
       AND table_name IN (
           'educator_profiles',
           'educator_categories',
           'educator_profile_categories',
           'educator_credentials',
           'educator_affiliations'
       )) AS educator_tables_present;
