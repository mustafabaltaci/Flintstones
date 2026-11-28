alter table auth.users
  add column terms_accepted_version text,
  add column terms_accepted_at timestamptz,
  add constraint users_terms_acceptance_pair check (
    (terms_accepted_version is null) = (terms_accepted_at is null)
  );
