-- Install as the product mapping/journal schema owner before updating runtime.
-- The rollout grants EXECUTE only to that product's existing runtime role.
BEGIN;
CREATE FUNCTION public.aortem_suite_prune_terminal_records(
  p_organization uuid,p_tenant text,p_revision bigint
) RETURNS void LANGUAGE plpgsql SECURITY DEFINER SET search_path=pg_catalog AS $$
BEGIN
  IF NOT EXISTS(
    SELECT 1 FROM public.aortem_suite_tenants suite
    WHERE suite.organization_id=p_organization AND suite.tenant_id=p_tenant
      AND suite.contract_revision=p_revision AND suite.status='provisioned'
  ) THEN
    RAISE EXCEPTION USING ERRCODE='P1201',MESSAGE='SUITE_SCOPE_UNAVAILABLE';
  END IF;
  DELETE FROM public.aortem_suite_storage_deletions WHERE id IN (
    SELECT deletion.id FROM public.aortem_suite_storage_deletions deletion
    JOIN public.aortem_suite_resource_attempts operation ON operation.id=deletion.operation_id
    JOIN public.aortem_suite_resource_attempts allocation ON allocation.id=deletion.allocation_id
    WHERE operation.organization_id=p_organization AND allocation.organization_id=p_organization
      AND operation.status='reconciled' AND allocation.status='reconciled'
      AND deletion.reconciled AND deletion.created_at<clock_timestamp()-interval '1 day'
    ORDER BY deletion.created_at,deletion.id LIMIT 32
  );
  DELETE FROM public.aortem_suite_resource_attempts WHERE id IN (
    SELECT attempt.id FROM public.aortem_suite_resource_attempts attempt
    WHERE attempt.organization_id=p_organization AND attempt.status IN ('denied','reconciled')
      AND attempt.remaining_storage=0 AND attempt.created_at<clock_timestamp()-interval '1 day'
      AND NOT EXISTS(SELECT 1 FROM public.aortem_suite_storage_deletions deletion
        WHERE deletion.operation_id=attempt.id OR deletion.allocation_id=attempt.id)
    ORDER BY attempt.created_at,attempt.id LIMIT 32
  );
END $$;
REVOKE ALL ON FUNCTION public.aortem_suite_prune_terminal_records(uuid,text,bigint) FROM PUBLIC;
COMMIT;
