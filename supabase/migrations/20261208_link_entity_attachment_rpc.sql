begin;

-- Link a successfully uploaded object using explicit server-side authorization.
create or replace function public.link_team_entity_attachment(
  attachment_id uuid,
  entity_kind text,
  entity_key uuid,
  object_path text,
  file_name text,
  file_size bigint
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  actor uuid := (select auth.uid());
begin
  if actor is null or not (select public.is_active_member()) then
    raise exception 'Session invalide ou compte inactif.';
  end if;
  if object_path is distinct from actor::text || '/' || attachment_id::text then
    raise exception 'Chemin de fichier invalide.';
  end if;
  if char_length(trim(coalesce(file_name, ''))) not between 1 and 255 or file_size is null or file_size <= 0 then
    raise exception 'Nom ou taille de fichier invalide.';
  end if;
  if not (select public.can_add_attachment(entity_kind, entity_key, actor)) then
    raise exception 'Tu n’as pas l’autorisation d’ajouter un document à cet élément.';
  end if;

  insert into public.team_entity_attachments(id, entity_type, entity_id, object_path, file_name, file_size, uploaded_by)
  values (attachment_id, entity_kind, entity_key, object_path, trim(file_name), file_size, actor);
  return attachment_id;
end;
$$;

revoke all on function public.link_team_entity_attachment(uuid,text,uuid,text,text,bigint) from public, anon;
grant execute on function public.link_team_entity_attachment(uuid,text,uuid,text,text,bigint) to authenticated;

commit;
