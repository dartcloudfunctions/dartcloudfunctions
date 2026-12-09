-- application_data only. Apply through the reviewed schema-owner path.
-- Existing standalone tenants, users and billing contracts are unchanged.
BEGIN;
CREATE TABLE aortem_suite_tenants (
  organization_id uuid PRIMARY KEY,
  tenant_id varchar(255) NOT NULL UNIQUE REFERENCES tenants(id),
  contract_revision bigint NOT NULL CHECK (contract_revision > 0),
  idempotency_key varchar(200) NOT NULL UNIQUE,
  input_sha256 char(64) NOT NULL,
  status text NOT NULL CHECK (status IN ('provisioned','suspended')),
  created_at timestamptz NOT NULL DEFAULT now()
);
CREATE TABLE aortem_suite_memberships (
  organization_id uuid NOT NULL REFERENCES aortem_suite_tenants(organization_id),
  auth_provider varchar(200) NOT NULL,
  external_subject varchar(128) NOT NULL,
  local_subject varchar(80) NOT NULL,
  role text NOT NULL CHECK (role IN ('owner','admin','viewer')),
  PRIMARY KEY (organization_id, auth_provider, external_subject),
  UNIQUE (organization_id, local_subject)
);
CREATE TABLE aortem_suite_applications (
  organization_id uuid NOT NULL REFERENCES aortem_suite_tenants(organization_id),
  application_id uuid NOT NULL,
  project_id varchar(255) NOT NULL UNIQUE REFERENCES projects(id),
  PRIMARY KEY (organization_id, application_id)
);
REVOKE ALL ON aortem_suite_tenants,aortem_suite_memberships,aortem_suite_applications FROM PUBLIC;
-- The deployment applies explicit DML grants to the existing product runtime.
-- No public/customer database role receives schema ownership.
COMMIT;
