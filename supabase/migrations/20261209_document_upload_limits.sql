begin;

alter table public.team_documents drop constraint if exists team_documents_file_size_check;
alter table public.team_documents add constraint team_documents_file_size_positive_check check (file_size > 0);
update storage.buckets set file_size_limit = null, allowed_mime_types = null where id = 'team-documents';

commit;
