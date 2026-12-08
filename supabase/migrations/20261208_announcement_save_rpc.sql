begin;

-- Publish or edit announcements through a single, server-authorized operation.
-- This avoids the client-side INSERT ... SELECT requirement tripping the
-- announcement visibility RLS policy before a targeted announcement is visible.
create or replace function public.save_team_announcement(
  target_id uuid,
  title_value text,
  body_value text,
  recipient_value uuid,
  home_value boolean,
  banner_value boolean,
  expires_at timestamptz
)
returns uuid
language plpgsql
security definer
set search_path = ''
as $$
declare
  saved_id uuid;
begin
  if (select auth.uid()) is null or not (select public.is_admin()) then
    raise exception 'La publication est réservée aux administrateurs actifs.';
  end if;

  if char_length(trim(coalesce(title_value, ''))) not between 2 and 120 then
    raise exception 'Le titre doit contenir entre 2 et 120 caractères.';
  end if;
  if char_length(trim(coalesce(body_value, ''))) not between 2 and 4000 then
    raise exception 'Le message doit contenir entre 2 et 4000 caractères.';
  end if;
  if not coalesce(home_value, false) and not coalesce(banner_value, false) then
    raise exception 'Choisis au moins un emplacement pour cette annonce.';
  end if;
  if expires_at is not null and expires_at <= now() then
    raise exception 'La date d’expiration doit être dans le futur.';
  end if;
  if recipient_value is not null and not exists (
    select 1 from public.profiles where id = recipient_value
  ) then
    raise exception 'Le destinataire sélectionné est introuvable.';
  end if;

  if target_id is null then
    insert into public.team_announcements (
      title, body, recipient_id, display_home, display_banner, active, ends_at, created_by
    ) values (
      trim(title_value), trim(body_value), recipient_value, home_value, banner_value, true, expires_at, (select auth.uid())
    ) returning id into saved_id;
  else
    update public.team_announcements
       set title = trim(title_value),
           body = trim(body_value),
           recipient_id = recipient_value,
           display_home = home_value,
           display_banner = banner_value,
           active = true,
           ends_at = expires_at
     where id = target_id
     returning id into saved_id;
    if saved_id is null then
      raise exception 'Annonce introuvable.';
    end if;
  end if;

  return saved_id;
end;
$$;

revoke all on function public.save_team_announcement(uuid,text,text,uuid,boolean,boolean,timestamptz) from public, anon;
grant execute on function public.save_team_announcement(uuid,text,text,uuid,boolean,boolean,timestamptz) to authenticated;

commit;
