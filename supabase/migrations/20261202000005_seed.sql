-- 0005 — seed: institution profile, current session, examination subjects
-- Idempotent. Figures come from decision D12 and are editable in the admin UI.

insert into public.settings (id, school_name, short_name, address, phone, email, website, primary_color, accent_color, registrar_title)
values (
  1,
  'Lariken International College',
  'Lariken',
  'Harmony Gold Estate, Opp. Olonde Estate, Ologuneru, Ibadan, Oyo State.',
  '08034015600, 07066063262, 09060003940',
  'internationalexams@larikencollege.com',
  'www.larikencollege.com',
  '#3C0830',
  '#FCC410',
  'Registrar'
)
on conflict (id) do nothing;

insert into public.portal_state (id, admissions_open)
values (1, false)
on conflict (id) do nothing;

insert into public.sessions (name, status, application_fee, pin_price, pin_required, form_prefix)
values ('2026/2027', 'DRAFT', 0, 10000, true, 'LAR')
on conflict (name) do nothing;

update public.portal_state ps
   set current_session_id = s.id
  from public.sessions s
 where ps.id = 1
   and s.name = '2026/2027'
   and ps.current_session_id is null;

insert into public.exam_subjects (session_id, name, code, max_score, is_compulsory, sort_order)
select s.id, v.name, v.code, 100, v.compulsory, v.sort_order
  from public.sessions s
 cross join (values
   ('English Language', 'ENG', true,  1),
   ('Mathematics',      'MTH', true,  2),
   ('Basic Science',    'BSC', false, 3),
   ('Social Studies',   'SST', false, 4)
 ) as v(name, code, compulsory, sort_order)
 where s.name = '2026/2027'
on conflict (session_id, name) do nothing;
