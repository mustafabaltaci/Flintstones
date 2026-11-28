-- Only the authenticated image verifier Edge Function may publish to this
-- public bucket. Clients upload to the private staging bucket instead.
drop policy if exists community_assets_upload_own_folder on storage.objects;
