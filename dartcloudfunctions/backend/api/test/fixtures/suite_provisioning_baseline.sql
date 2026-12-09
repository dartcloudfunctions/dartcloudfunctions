-- Disposable local/CI fixture from September 28 development metadata. Never deploy.
CREATE TABLE tenants (
  "id" character varying NOT NULL,
  "name" character varying NOT NULL,
  "primary_email" character varying NOT NULL DEFAULT ''::character varying,
  "contact_name" character varying,
  "owner_id" character varying NOT NULL,
  "is_active" boolean NOT NULL DEFAULT true,
  "is_sandbox" boolean NOT NULL DEFAULT false,
  "environments" jsonb NOT NULL DEFAULT '[]'::jsonb,
  "api_key" text,
  "subscription" jsonb NOT NULL DEFAULT '{}'::jsonb,
  "sandbox_account" jsonb,
  "stripe_customer_id" character varying,
  "stripe_customer_name" character varying,
  "gcs_bucket_name" character varying,
  "created_at" timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at" timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "tenants_pkey" PRIMARY KEY (id)
);
CREATE TABLE projects (
  "id" character varying NOT NULL,
  "uid" character varying NOT NULL,
  "tenant_id" character varying,
  "organization_name" character varying NOT NULL,
  "project_name" character varying NOT NULL,
  "is_default" boolean NOT NULL DEFAULT false,
  "is_sandbox" boolean NOT NULL DEFAULT false,
  "sandbox_expires_at" timestamp with time zone,
  "created_at" timestamp with time zone NOT NULL DEFAULT now(),
  "updated_at" timestamp with time zone NOT NULL DEFAULT now(),
  CONSTRAINT "projects_pkey" PRIMARY KEY (id)
);
