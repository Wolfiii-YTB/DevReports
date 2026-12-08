begin;

create table if not exists public.team_entity_attachments (
  id uuid primary key default gen_random_uuid(),
  entity_type text not null check (entity_type in ('report','announcement','task','warning','sanction','absence','late','team_message')),
  entity_id uuid not null,
  object_path text not null unique,
  file_name text not null check (char_length(file_name) between 1 and 255),
  file_size bigint not null check (file_size > 0),
  uploaded_by uuid not null references public.profiles(id) on delete cascade,
  created_at timestamptz not null default now(),
  constraint team_entity_attachments_path_check check (object_path = uploaded_by::text || '/' || id::text)
);
create index if not exists team_entity_attachments_entity_idx on public.team_entity_attachments(entity_type,entity_id,created_at);
alter table public.team_entity_attachments enable row level security;
revoke all on public.team_entity_attachments from public, anon, authenticated;
grant select,insert,delete on public.team_entity_attachments to authenticated;

create or replace function public.can_view_attachment_entity(entity_kind text, entity_key uuid)
returns boolean language plpgsql stable security invoker set search_path = '' as $$
begin
  if not (select public.is_active_member()) then return false; end if;
  case entity_kind
    when 'report' then return exists(select 1 from public.reports r where r.id=entity_key);
    when 'announcement' then return exists(select 1 from public.team_announcements a where a.id=entity_key);
    when 'task' then return exists(select 1 from public.tasks t where t.id=entity_key);
    when 'warning' then return exists(select 1 from public.member_warnings w where w.id=entity_key);
    when 'sanction' then return exists(select 1 from public.member_sanctions s where s.id=entity_key);
    when 'absence' then return exists(select 1 from public.team_absences a where a.id=entity_key);
    when 'late' then return exists(select 1 from public.late_notices l where l.id=entity_key);
    when 'team_message' then return exists(select 1 from public.team_messages m where m.id=entity_key);
    else return false;
  end case;
end;
$$;

create or replace function public.can_add_attachment(entity_kind text, entity_key uuid, actor uuid)
returns boolean language plpgsql stable security invoker set search_path = '' as $$
begin
  if actor is distinct from (select auth.uid()) or not (select public.is_active_member()) then return false; end if;
  case entity_kind
    when 'announcement' then return (select public.is_admin()) and exists(select 1 from public.team_announcements a where a.id=entity_key);
    when 'task' then return exists(select 1 from public.tasks t where t.id=entity_key and ((select public.is_admin()) or t.created_by=actor or actor=any(t.assignee_ids)));
    when 'warning' then return (select public.is_admin()) and exists(select 1 from public.member_warnings w where w.id=entity_key);
    when 'sanction' then return (select public.is_admin()) and exists(select 1 from public.member_sanctions s where s.id=entity_key);
    when 'absence' then return exists(select 1 from public.team_absences a where a.id=entity_key and (a.user_id=actor or (select public.is_admin())));
    when 'late' then return exists(select 1 from public.late_notices l where l.id=entity_key and (l.user_id=actor or (select public.is_admin())));
    when 'report' then return exists(select 1 from public.reports r where r.id=entity_key and (r.user_id=actor or (select public.is_admin())));
    when 'team_message' then return exists(select 1 from public.team_messages m where m.id=entity_key and m.user_id=actor);
    else return false;
  end case;
end;
$$;
revoke all on function public.can_view_attachment_entity(text,uuid) from public,anon;
revoke all on function public.can_add_attachment(text,uuid,uuid) from public,anon;
grant execute on function public.can_view_attachment_entity(text,uuid) to authenticated;
grant execute on function public.can_add_attachment(text,uuid,uuid) to authenticated;

drop policy if exists "active members read attachments on visible items" on public.team_entity_attachments;
create policy "active members read attachments on visible items" on public.team_entity_attachments for select to authenticated
using ((select public.can_view_attachment_entity(entity_type,entity_id)));
drop policy if exists "authorized authors add attachments" on public.team_entity_attachments;
create policy "authorized authors add attachments" on public.team_entity_attachments for insert to authenticated
with check (uploaded_by=(select auth.uid()) and object_path=uploaded_by::text||'/'||id::text and (select public.can_add_attachment(entity_type,entity_id,uploaded_by)));
drop policy if exists "admins or uploaders remove attachment links" on public.team_entity_attachments;
create policy "admins or uploaders remove attachment links" on public.team_entity_attachments for delete to authenticated
using ((select public.is_admin()) or uploaded_by=(select auth.uid()));

insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types)
values ('team-attachments','team-attachments',false,null,null)
on conflict(id) do update set public=false,file_size_limit=null,allowed_mime_types=null;
drop policy if exists "active members upload entity attachments" on storage.objects;
create policy "active members upload entity attachments" on storage.objects for insert to authenticated
with check (bucket_id='team-attachments' and (select public.is_active_member()) and (storage.foldername(name))[1]=(select auth.uid())::text and name ~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}/[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$');
drop policy if exists "members read attachments for visible items" on storage.objects;
create policy "members read attachments for visible items" on storage.objects for select to authenticated
using (bucket_id='team-attachments' and (select public.is_active_member()) and exists(select 1 from public.team_entity_attachments a where a.object_path=storage.objects.name and (select public.can_view_attachment_entity(a.entity_type,a.entity_id))));
drop policy if exists "admins delete entity attachment objects" on storage.objects;
create policy "admins delete entity attachment objects" on storage.objects for delete to authenticated
using (bucket_id='team-attachments' and (select public.is_admin()));
drop policy if exists "uploaders clean failed entity attachments" on storage.objects;
create policy "uploaders clean failed entity attachments" on storage.objects for delete to authenticated
using (bucket_id='team-attachments' and (storage.foldername(name))[1]=(select auth.uid())::text and not exists(select 1 from public.team_entity_attachments a where a.object_path=storage.objects.name));

commit;
