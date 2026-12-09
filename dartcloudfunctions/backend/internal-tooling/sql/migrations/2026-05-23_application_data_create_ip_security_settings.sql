BEGIN;

CREATE TABLE IF NOT EXISTS public.ip_security_settings (
    tenant_id character varying PRIMARY KEY,
    mode character varying NOT NULL DEFAULT 'ALLOW_ALL',
    allowed_ips text[] NOT NULL DEFAULT ARRAY[]::text[],
    created_at timestamptz NOT NULL DEFAULT now(),
    updated_at timestamptz NOT NULL DEFAULT now(),
    CONSTRAINT ip_security_settings_mode_check
        CHECK (mode IN ('ALLOW_ALL', 'ALLOW_LISTED'))
);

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
        'GRANT SELECT, INSERT, REFERENCES, DELETE, TRIGGER, TRUNCATE, UPDATE ON TABLE public.ip_security_settings TO %I',
        target_role
      );
    END IF;
  END LOOP;
END $$;

COMMIT;
