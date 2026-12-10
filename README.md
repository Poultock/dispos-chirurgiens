# Dispos chirurgiens

Web app (installable sur iPhone et Android) pour que les 8 chirurgiens remplissent leurs activités de la semaine
(lundi à vendredi, matin et après-midi) et voient le planning commun.

- Appli : https://poultock.github.io/dispos-chirurgiens/
- Données : Supabase (scripts dans `supabase/`), accès protégé par le code d'équipe
- Relance par mail le jeudi à 8 h (Brevo, via pg_cron)
- Mode d'emploi : `GUIDE-INSTALLATION.md`
