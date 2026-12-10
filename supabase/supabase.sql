-- À coller dans Supabase > SQL Editor > New query, puis "Run".
-- Remplacer CODE_EQUIPE par le code choisi (dernière ligne).

create table if not exists team (
  id int primary key default 1 check (id = 1),
  code text not null,
  names text[] not null default array['Chirurgien 1','Chirurgien 2','Chirurgien 3','Chirurgien 4','Chirurgien 5','Chirurgien 6','Chirurgien 7','Chirurgien 8'],
  emails text[] not null default array['','','','','','','','']
);
create table if not exists responses (
  week date not null,
  idx int not null check (idx between 0 and 19),
  slots int[] not null check (array_length(slots,1) = 10),
  updated_at timestamptz not null default now(),
  primary key (week, idx)
);
-- Personne ne lit les tables directement : tout passe par les fonctions ci-dessous, qui vérifient le code.
alter table team enable row level security;
alter table responses enable row level security;

create or replace function check_code(p_code text) returns boolean
language sql security definer set search_path = public as $$
  select exists(select 1 from team where code = p_code);
$$;

create or replace function get_week(p_code text, p_week date) returns json
language plpgsql security definer set search_path = public as $$
begin
  if not check_code(p_code) then raise exception 'code invalide'; end if;
  return json_build_object(
    'names', (select names from team where id = 1),
    'emails', (select emails from team where id = 1),
    'resp', coalesce((select json_object_agg(idx, slots) from responses where week = p_week), '{}'::json),
    'prev', coalesce((select json_object_agg(idx, slots) from responses where week = p_week - 7), '{}'::json)
  );
end $$;

create or replace function save_resp(p_code text, p_week date, p_idx int, p_slots int[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not check_code(p_code) then raise exception 'code invalide'; end if;
  if exists(select 1 from unnest(p_slots) v where v not between 1 and 9) then raise exception 'valeur invalide'; end if;
  insert into responses(week, idx, slots, updated_at) values (p_week, p_idx, p_slots, now())
  on conflict (week, idx) do update set slots = excluded.slots, updated_at = now();
end $$;

create or replace function save_team(p_code text, p_names text[], p_emails text[]) returns void
language plpgsql security definer set search_path = public as $$
begin
  if not check_code(p_code) then raise exception 'code invalide'; end if;
  if array_length(p_names,1) not between 1 and 20 or array_length(p_emails,1) <> array_length(p_names,1) then raise exception 'liste invalide'; end if;
  update team set names = p_names, emails = p_emails where id = 1;
end $$;

revoke all on function check_code(text) from public, anon, authenticated;
grant execute on function get_week(text, date), save_resp(text, date, int, int[]), save_team(text, text[], text[]) to anon;

insert into team(id, code) values (1, 'CODE_EQUIPE')
on conflict (id) do update set code = excluded.code;


-- ============================================================
-- Relance par mail le jeudi à 8 h (heure de Paris)
-- Prérequis : compte gratuit Brevo (brevo.com), adresse d'expéditeur vérifiée, clé API.
-- Dans Supabase > Database > Extensions : activer pg_cron et pg_net.
-- ============================================================
create table if not exists mail_config (
  id int primary key default 1 check (id = 1),
  brevo_key text not null,
  sender_email text not null,
  sender_name text not null default 'Dispos chirurgiens',
  app_url text not null
);
alter table mail_config enable row level security;

create or replace function send_reminders(p_force boolean default false) returns int
language plpgsql security definer set search_path = public, extensions as $$
declare
  t timestamp := now() at time zone 'Europe/Paris';
  nextw date := (date_trunc('week', t) + interval '7 days')::date;
  c mail_config; tm team; i int; n int := 0;
begin
  -- Le cron tourne chaque jeudi à 6 h et 7 h UTC ; on n'envoie qu'à 8 h heure de Paris (été comme hiver).
  if not p_force and (extract(isodow from t) <> 4 or extract(hour from t) <> 8) then return 0; end if;
  select * into c from mail_config where id = 1; if not found then return 0; end if;
  select * into tm from team where id = 1;
  for i in 1 .. array_length(tm.names, 1) loop
    if coalesce(tm.emails[i], '') <> ''
       and not exists (select 1 from responses where week = nextw and idx = i - 1) then
      perform net.http_post(
        url := 'https://api.brevo.com/v3/smtp/email',
        headers := jsonb_build_object('api-key', c.brevo_key, 'Content-Type', 'application/json', 'accept', 'application/json'),
        body := jsonb_build_object(
          'sender', jsonb_build_object('email', c.sender_email, 'name', c.sender_name),
          'to', jsonb_build_array(jsonb_build_object('email', tm.emails[i], 'name', tm.names[i])),
          'subject', 'Attention : planning de la semaine prochaine non rempli',
          'htmlContent', format('<p>Bonjour %s,</p><p><b>Attention, vous n''avez pas rempli le planning pour la semaine prochaine</b> (semaine du %s).</p><p><a href="%s">Ouvrir l''application</a></p>',
                                tm.names[i], to_char(nextw, 'DD/MM/YYYY'), c.app_url)
        )
      );
      n := n + 1;
    end if;
  end loop;
  return n;
end $$;
revoke all on function send_reminders(boolean) from public, anon, authenticated;

-- Planification (à lancer une fois les extensions activées) :
-- select cron.schedule('relance-jeudi', '0 6,7 * * 4', $$select send_reminders()$$);
-- Configuration (Claude la remplit) :
-- insert into mail_config values (1, 'CLE_BREVO', 'expediteur@exemple.fr', 'Dispos chirurgiens', 'https://LIEN_DE_L_APPLI');
