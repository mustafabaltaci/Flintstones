-- Keep unverified browser uploads private. The API re-decodes, normalizes, and
-- strips metadata before publishing a WebP into the public community-assets bucket.
insert into storage.buckets (id, name, public, file_size_limit, allowed_mime_types)
values ('community-assets-staging', 'community-assets-staging', false, 5242880, array['image/webp'])
on conflict (id) do update
set public = excluded.public,
    file_size_limit = excluded.file_size_limit,
    allowed_mime_types = excluded.allowed_mime_types;

drop policy if exists community_assets_staging_upload_own_folder on storage.objects;
create policy community_assets_staging_upload_own_folder on storage.objects
  for insert to authenticated with check (
    bucket_id = 'community-assets-staging'
    and (storage.foldername(name))[1] = (select auth.uid())::text
    and lower(storage.filename(name)) ~ '^[0-9a-f-]{36}\.webp$'
  );

drop policy if exists community_assets_staging_read_own_folder on storage.objects;
create policy community_assets_staging_read_own_folder on storage.objects
  for select to authenticated using (
    bucket_id = 'community-assets-staging'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );

drop policy if exists community_assets_staging_delete_own_folder on storage.objects;
create policy community_assets_staging_delete_own_folder on storage.objects
  for delete to authenticated using (
    bucket_id = 'community-assets-staging'
    and (storage.foldername(name))[1] = (select auth.uid())::text
  );
