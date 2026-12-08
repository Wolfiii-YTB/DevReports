begin;

drop policy if exists "active members upload team document objects" on storage.objects;
create policy "active members upload team document objects" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'team-documents' and (select public.is_active_member())
    and name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and exists (
      select 1 from public.document_folders f
      where f.id::text = (storage.foldername(storage.objects.name))[1]
        and (not f.is_private or (select public.is_admin()))
    )
  );

commit;
