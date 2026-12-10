-- Relance par mail du jeudi 8 h. Remplace les 2 valeurs en MAJUSCULES tout en bas avant de cliquer sur Run.
create extension if not exists pg_cron;
create extension if not exists pg_net;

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

select cron.schedule('relance-jeudi', '0 6,7 * * 4', $$select send_reminders()$$);

insert into mail_config values (1, 'COLLE_ICI_TA_CLE_BREVO', 'TON_ADRESSE_MAIL_BREVO', 'Planning chirurgiens', 'https://poultock.github.io/dispos-chirurgiens/')
on conflict (id) do update set brevo_key = excluded.brevo_key, sender_email = excluded.sender_email, sender_name = excluded.sender_name, app_url = excluded.app_url;
