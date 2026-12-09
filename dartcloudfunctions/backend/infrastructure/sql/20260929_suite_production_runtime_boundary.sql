-- Production prerequisite for suite mappings and resource receipts.
-- Run with existing role-administration authority before enabling suite access.
-- The production runtime already has direct native table/function grants.
-- Remove its inherited schema ownership while preserving those operations.
-- First run 20260929_suite_user_profiles_boundary_preflight.sql on user_profiles;
-- its rollback-only check must pass with this exact runtime and current grants.
BEGIN;
SET LOCAL lock_timeout = '3s';
SET LOCAL statement_timeout = '30s';
DO $$ BEGIN
  IF current_database() <> 'application_data' THEN
    RAISE EXCEPTION 'Wrong database';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_database WHERE datallowconn
             AND datname NOT IN ('application_data','user_profiles','postgres','cloudsqladmin')
             AND NOT datistemplate) THEN
    RAISE EXCEPTION 'Other application databases require an ownership review';
  END IF;
  IF EXISTS (SELECT 1 FROM pg_class WHERE relowner='dcf_schema_owner'::regrole AND relrowsecurity) THEN
    RAISE EXCEPTION 'Owner-dependent row security requires separate review';
  END IF;
  IF NOT pg_has_role('flux-gsa-dartcloudfunctions@aortem-prod.iam',
                     'dcf_schema_owner','MEMBER') THEN
    RAISE EXCEPTION 'Runtime owner membership already absent; inspect without replay';
  END IF;
  IF to_regclass('public.tenants') IS NULL OR to_regclass('public.projects') IS NULL
     OR EXISTS (SELECT 1 FROM pg_class WHERE relnamespace='public'::regnamespace
                AND relname LIKE 'aortem_suite_%') THEN
    RAISE EXCEPTION 'Expected native baseline before suite installation';
  END IF;
END $$;

-- Snapshot effective data operations across every non-system schema.
CREATE TEMP TABLE suite_native_privileges_before ON COMMIT DROP AS
SELECT c.oid AS object_id, c.relkind AS object_kind,
       CASE WHEN c.relkind='S' THEN
         ARRAY[has_sequence_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'USAGE'),
               has_sequence_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'SELECT'),
               has_sequence_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'UPDATE')]
       ELSE ARRAY[has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'SELECT'),
                  has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'INSERT'),
                  has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'UPDATE'),
                  has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'DELETE'),
                  has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'TRUNCATE'),
                  has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'REFERENCES'),
                  has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',c.oid,'TRIGGER')]
       END AS privileges
FROM pg_class c JOIN pg_namespace n ON n.oid=c.relnamespace
WHERE n.nspname NOT LIKE 'pg_%' AND n.nspname<>'information_schema'
  AND c.relkind IN ('r','p','v','m','S');
CREATE TEMP TABLE suite_function_privileges_before ON COMMIT DROP AS
SELECT p.oid AS object_id,
       has_function_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',p.oid,'EXECUTE') AS can_execute
FROM pg_proc p JOIN pg_namespace n ON n.oid=p.pronamespace
WHERE n.nspname NOT LIKE 'pg_%' AND n.nspname<>'information_schema';

REVOKE dcf_schema_owner FROM "flux-gsa-dartcloudfunctions@aortem-prod.iam";

DO $$ DECLARE item record; actual boolean[]; BEGIN
  IF pg_has_role('flux-gsa-dartcloudfunctions@aortem-prod.iam','dcf_schema_owner','MEMBER') THEN
    RAISE EXCEPTION 'An indirect owner membership remains';
  END IF;
  FOR item IN SELECT * FROM suite_native_privileges_before LOOP
    IF item.object_kind='S' THEN
      actual:=ARRAY[has_sequence_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'USAGE'),
                    has_sequence_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'SELECT'),
                    has_sequence_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'UPDATE')];
    ELSE
      actual:=ARRAY[has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'SELECT'),
                    has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'INSERT'),
                    has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'UPDATE'),
                    has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'DELETE'),
                    has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'TRUNCATE'),
                    has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'REFERENCES'),
                    has_table_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',item.object_id,'TRIGGER')];
    END IF;
    IF actual IS DISTINCT FROM item.privileges THEN
      RAISE EXCEPTION 'Native privileges changed for relation %',item.object_id::regclass;
    END IF;
  END LOOP;
  IF EXISTS (SELECT 1 FROM suite_function_privileges_before b WHERE b.can_execute IS DISTINCT FROM
             has_function_privilege('flux-gsa-dartcloudfunctions@aortem-prod.iam',b.object_id,'EXECUTE')) THEN
    RAISE EXCEPTION 'Native function privileges changed';
  END IF;
END $$;
COMMIT;
