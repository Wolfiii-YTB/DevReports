begin;

create table if not exists public.document_folders (
  id uuid primary key default gen_random_uuid(),
  name text not null check (char_length(btrim(name)) between 1 and 80),
  is_private boolean not null default false,
  created_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now()
);

create table if not exists public.team_documents (
  id uuid primary key default gen_random_uuid(),
  folder_id uuid not null references public.document_folders(id) on delete restrict,
  file_name text not null check (char_length(file_name) between 1 and 255),
  object_path text not null unique,
  file_size bigint not null check (file_size between 1 and 20971520),
  uploaded_by uuid references auth.users(id) on delete set null,
  created_at timestamptz not null default now(),
  constraint team_documents_storage_path_check check (object_path ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$')
);

create unique index if not exists document_folders_name_ci_idx on public.document_folders (lower(name));
create index if not exists document_folders_created_by_idx on public.document_folders(created_by);
create index if not exists team_documents_folder_created_idx on public.team_documents(folder_id, created_at desc);
create index if not exists team_documents_uploader_idx on public.team_documents(uploaded_by);

alter table public.document_folders enable row level security;
alter table public.team_documents enable row level security;
grant select, insert, update, delete on public.document_folders to authenticated;
grant select, insert, update, delete on public.team_documents to authenticated;

drop policy if exists "active members read visible document folders" on public.document_folders;
drop policy if exists "admins create document folders" on public.document_folders;
drop policy if exists "admins update document folders" on public.document_folders;
drop policy if exists "admins delete empty document folders" on public.document_folders;
create policy "active members read visible document folders" on public.document_folders
  for select to authenticated using (
    (select public.is_active_member()) and (not is_private or (select public.is_admin()))
  );
create policy "admins create document folders" on public.document_folders
  for insert to authenticated with check (
    (select public.is_admin()) and created_by = (select auth.uid())
  );
create policy "admins update document folders" on public.document_folders
  for update to authenticated using ((select public.is_admin()))
  with check ((select public.is_admin()));
create policy "admins delete empty document folders" on public.document_folders
  for delete to authenticated using (
    (select public.is_admin()) and not exists (
      select 1 from public.team_documents d where d.folder_id = document_folders.id
    )
  );

drop policy if exists "active members read visible documents" on public.team_documents;
drop policy if exists "active members upload documents to visible folders" on public.team_documents;
drop policy if exists "admins delete team documents" on public.team_documents;
create policy "active members read visible documents" on public.team_documents
  for select to authenticated using (
    (select public.is_active_member()) and exists (
      select 1 from public.document_folders f
      where f.id = team_documents.folder_id and (not f.is_private or (select public.is_admin()))
    )
  );
create policy "active members upload documents to visible folders" on public.team_documents
  for insert to authenticated with check (
    (select public.is_active_member()) and uploaded_by = (select auth.uid())
    and split_part(object_path, '/', 1) = folder_id::text
    and split_part(object_path, '/', 2) = uploaded_by::text
    and split_part(object_path, '/', 3) = id::text
    and exists (
      select 1 from public.document_folders f
      where f.id = team_documents.folder_id and (not f.is_private or (select public.is_admin()))
    )
  );
create policy "admins delete team documents" on public.team_documents
  for delete to authenticated using ((select public.is_admin()));

insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('team-documents', 'team-documents', false, 20971520, array['application/octet-stream'])
on conflict (id) do update set public = false, file_size_limit = 20971520,
  allowed_mime_types = array['application/octet-stream'];

drop policy if exists "active members upload team document objects" on storage.objects;
drop policy if exists "active members read visible team document objects" on storage.objects;
drop policy if exists "admins delete team document objects" on storage.objects;
drop policy if exists "members clean up failed document uploads" on storage.objects;
create policy "active members upload team document objects" on storage.objects
  for insert to authenticated with check (
    bucket_id = 'team-documents' and (select public.is_active_member())
    and name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and exists (
      select 1 from public.document_folders f
      where f.id::text = (storage.foldername(name))[1]
        and (not f.is_private or (select public.is_admin()))
    )
  );
create policy "active members read visible team document objects" on storage.objects
  for select to authenticated using (
    bucket_id = 'team-documents' and (select public.is_active_member())
    and exists (
      select 1 from public.team_documents d
      join public.document_folders f on f.id = d.folder_id
      where d.object_path = storage.objects.name and (not f.is_private or (select public.is_admin()))
    )
  );
create policy "admins delete team document objects" on storage.objects
  for delete to authenticated using (
    bucket_id = 'team-documents' and (select public.is_admin())
    and exists (select 1 from public.team_documents d where d.object_path = storage.objects.name)
  );
create policy "members clean up failed document uploads" on storage.objects
  for delete to authenticated using (
    bucket_id = 'team-documents' and (select public.is_active_member())
    and (storage.foldername(name))[2] = (select auth.uid())::text
    and not exists (select 1 from public.team_documents d where d.object_path = storage.objects.name)
  );

commit;
