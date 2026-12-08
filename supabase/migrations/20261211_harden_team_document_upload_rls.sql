begin;

-- Evaluate document upload rights without being affected by the caller's
-- SELECT policy on document_folders. This helper grants no write privilege;
-- it only returns whether the authenticated uploader may use this folder.
create or replace function public.can_upload_team_document(folder_id_text text, uploader_id uuid)
returns boolean
language sql
stable
security definer
set search_path = ''
as $$
  select uploader_id = (select auth.uid())
    and exists (
      select 1
      from public.profiles p
      where p.id = (select auth.uid())
        and p.status = 'active'
    )
    and exists (
      select 1
      from public.document_folders f
      where f.id::text = folder_id_text
        and (
          not f.is_private
          or exists (
            select 1 from public.profiles p
            where p.id = (select auth.uid())
              and p.role = 'admin'
              and p.status = 'active'
          )
        )
    );
$$;

revoke all on function public.can_upload_team_document(text, uuid) from public, anon;
grant execute on function public.can_upload_team_document(text, uuid) to authenticated;

drop policy if exists "active members upload documents to visible folders" on public.team_documents;
create policy "active members upload documents to visible folders" on public.team_documents
  for insert to authenticated
  with check (
    uploaded_by = (select auth.uid())
    and object_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and split_part(object_path, '/', 1) = folder_id::text
    and split_part(object_path, '/', 2) = uploaded_by::text
    and split_part(object_path, '/', 3) = id::text
    and (select public.can_upload_team_document(folder_id::text, uploaded_by))
  );

drop policy if exists "active members upload team document objects" on storage.objects;
create policy "active members upload team document objects" on storage.objects
  for insert to authenticated
  with check (
    bucket_id = 'team-documents'
    and name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and (storage.foldername(storage.objects.name))[2] = (select auth.uid())::text
    and (select public.can_upload_team_document((storage.foldername(storage.objects.name))[1], (select auth.uid())))
  );

commit;
