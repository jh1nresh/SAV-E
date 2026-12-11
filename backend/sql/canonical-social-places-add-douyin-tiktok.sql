-- One-time migration for existing databases that created place_social_links
-- before 'douyin' and 'tiktok' were added to SOCIAL_LINK_PLATFORMS.
-- Apply manually with: bash scripts/apply-sql.sh sql/canonical-social-places-add-douyin-tiktok.sql --apply
begin;

alter table place_social_links
  drop constraint if exists place_social_links_platform_check;

alter table place_social_links
  add constraint place_social_links_platform_check
  check (platform in ('threads', 'instagram', 'youtube', 'xiaohongshu', 'douyin', 'tiktok', 'reddit', 'blog', 'other'));

commit;
