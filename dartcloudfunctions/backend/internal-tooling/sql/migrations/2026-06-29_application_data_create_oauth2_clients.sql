-- Create the OAuth2 client credentials table for the Applications dashboard.
--
-- Run in the application_data database for each DartCloudFunctions environment.
-- The backend runtime reads and writes this table, but it must not create
-- public-schema objects during request handling.

BEGIN;

CREATE TABLE IF NOT EXISTS public.oauth2_clients (
  id TEXT PRIMARY KEY,
  tenant_id TEXT NOT NULL,
  project_id TEXT NULL,
  name TEXT NOT NULL,
  environment TEXT NOT NULL,
  scopes TEXT NOT NULL,
  secret_hash TEXT NOT NULL,
  last_four TEXT NOT NULL,
  status TEXT NOT NULL DEFAULT 'active',
  expires_at TIMESTAMPTZ NULL,
  created_at TIMESTAMPTZ NOT NULL DEFAULT NOW(),
  last_used_at TIMESTAMPTZ NULL
);

CREATE INDEX IF NOT EXISTS idx_oauth2_clients_tenant_status
ON public.oauth2_clients (tenant_id, status);

DO $$
DECLARE
  target_role text;
  target_roles text[] := ARRAY[
    'flux-gsa-dcf-dev@aortem-prod.iam',
    'flux-gsa-dartcloudfunctions@aortem-prod.iam',
    'sql-bastion-prod@aortem-prod.iam',
    'developerscore@aortem.io'
  ];
BEGIN
  FOREACH target_role IN ARRAY target_roles
  LOOP
    IF EXISTS (
      SELECT 1
      FROM pg_roles
      WHERE rolname = target_role
    ) THEN
      EXECUTE format('GRANT USAGE ON SCHEMA public TO %I', target_role);
      EXECUTE format(
        'GRANT SELECT, INSERT, REFERENCES, DELETE, TRIGGER, TRUNCATE, UPDATE ON TABLE public.oauth2_clients TO %I',
        target_role
      );
    END IF;
  END LOOP;
END $$;

COMMIT;

-- Verification helpers:
--
-- SELECT to_regclass('public.oauth2_clients') AS oauth2_clients;
--
-- SELECT grantee, table_name, privilege_type
-- FROM information_schema.role_table_grants
-- WHERE table_schema = 'public'
--   AND table_name = 'oauth2_clients'
-- ORDER BY grantee, privilege_type;
