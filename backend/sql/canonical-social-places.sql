-- Apply after schema.sql, separately authorized. Never run on boot.
-- Atomic and additive; enables RLS and revokes PUBLIC grants on all new tables.
-- Breaks google_place_id-only coupling by introducing provider-agnostic
-- canonical_places (keyed by savvy_place_id), canonical_place_aliases, and
-- many-to-many place_social_links with anti-shill quarantine enforcement.
begin;

create table if not exists canonical_places (
  savvy_place_id text primary key
    check (savvy_place_id ~ '^svp_[a-z0-9]+(?:_[a-z0-9]+)+$'),
  canonical_name text not null
    check (btrim(canonical_name) <> ''),
  localized_names jsonb not null default '{}'::jsonb
    check (jsonb_typeof(localized_names) = 'object'),
  category text not null
    check (category in (
      'restaurant',
      'cafe',
      'dessert',
      'bar',
      'night_market',
      'attraction',
      'hotel',
      'shopping',
      'street_walk',
      'other'
    )),
  amap_type_code text,
  city text not null
    check (city ~ '^[a-z0-9_-]+$'),
  district text,
  address text,
  nearest_transit text,
  region_jurisdiction text not null
    check (region_jurisdiction in ('CN_MAINLAND', 'TW', 'HK_MO', 'GLOBAL')),
  wgs84_lat double precision not null
    check (wgs84_lat between -90 and 90),
  wgs84_lng double precision not null
    check (wgs84_lng between -180 and 180),
  gcj02_lat double precision
    check (gcj02_lat is null or gcj02_lat between -90 and 90),
  gcj02_lng double precision
    check (gcj02_lng is null or gcj02_lng between -180 and 180),
  coord_precision text not null
    check (coord_precision in ('rooftop', 'street', 'station_anchor', 'city_centroid')),
  external_refs jsonb not null default '{"amap_id":null,"google_place_id":null,"apple_muid":null,"overture_id":null,"osm_id":null}'::jsonb
    check (jsonb_typeof(external_refs) = 'object'),
  inbound_china_kit jsonb
    check (inbound_china_kit is null or jsonb_typeof(inbound_china_kit) = 'object'),
  unbiased_consensus jsonb not null
    check (jsonb_typeof(unbiased_consensus) = 'object'),
  place_info jsonb
    check (place_info is null or jsonb_typeof(place_info) = 'object'),
  cover_image jsonb
    check (cover_image is null or jsonb_typeof(cover_image) = 'object'),
  reviews_refreshed_at timestamptz,
  pack_version text not null
    check (btrim(pack_version) <> ''),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint canonical_places_jurisdiction_coords_kit_check check (
    (
      region_jurisdiction = 'CN_MAINLAND'
      and gcj02_lat is not null
      and gcj02_lng is not null
      and inbound_china_kit is not null
    )
    or (
      region_jurisdiction <> 'CN_MAINLAND'
      and gcj02_lat is null
      and gcj02_lng is null
      and inbound_china_kit is null
    )
  )
);

alter table canonical_places enable row level security;
revoke all privileges on table canonical_places from public;

alter table canonical_places add column if not exists place_info jsonb;
alter table canonical_places add column if not exists cover_image jsonb;
alter table canonical_places add column if not exists reviews_refreshed_at timestamptz;

create index if not exists idx_canonical_places_city_jurisdiction
  on canonical_places(city, region_jurisdiction);
create index if not exists idx_canonical_places_city_rank
  on canonical_places(
    city,
    (coalesce((unbiased_consensus ->> 'creator_count')::int, 0)) desc,
    (coalesce((unbiased_consensus ->> 'source_count')::int, 0)) desc,
    savvy_place_id asc
  );
create index if not exists idx_canonical_places_category
  on canonical_places(category);
create index if not exists idx_canonical_places_wgs84
  on canonical_places(wgs84_lat, wgs84_lng);
create index if not exists idx_canonical_places_wgs84_rank
  on canonical_places(
    wgs84_lat,
    wgs84_lng,
    (coalesce((unbiased_consensus ->> 'source_count')::int, 0)) desc
  );
create index if not exists idx_canonical_places_rank_wgs84
  on canonical_places(
    (coalesce((unbiased_consensus ->> 'creator_count')::int, 0)) desc,
    (coalesce((unbiased_consensus ->> 'source_count')::int, 0)) desc,
    updated_at desc,
    savvy_place_id asc
  )
  include (wgs84_lat, wgs84_lng);
create index if not exists idx_canonical_places_social_wgs84
  on canonical_places(wgs84_lat, wgs84_lng)
  where coalesce((unbiased_consensus ->> 'source_count')::int, 0) > 0;
create index if not exists idx_canonical_places_google_ref
  on canonical_places((external_refs ->> 'google_place_id'))
  where external_refs ->> 'google_place_id' is not null;
create index if not exists idx_canonical_places_amap_ref
  on canonical_places((external_refs ->> 'amap_id'))
  where external_refs ->> 'amap_id' is not null;
create index if not exists idx_canonical_places_apple_ref
  on canonical_places((external_refs ->> 'apple_muid'))
  where external_refs ->> 'apple_muid' is not null;

create table if not exists canonical_place_aliases (
  savvy_place_id text not null
    references canonical_places(savvy_place_id) on delete cascade,
  alias text not null
    check (btrim(alias) <> ''),
  normalized_alias text not null
    check (btrim(normalized_alias) <> ''),
  locale text,
  created_at timestamptz not null default now(),
  primary key (savvy_place_id, normalized_alias)
);

alter table canonical_place_aliases enable row level security;
revoke all privileges on table canonical_place_aliases from public;

create index if not exists idx_canonical_place_aliases_normalized
  on canonical_place_aliases(normalized_alias);

create table if not exists place_social_links (
  link_id text primary key
    check (link_id ~ '^psl_[a-z0-9]{12,32}$'),
  savvy_place_id text not null
    references canonical_places(savvy_place_id) on delete cascade,
  canonical_url text not null
    check (canonical_url ~ '^https?://'),
  platform text not null
    check (platform in ('threads', 'instagram', 'youtube', 'xiaohongshu', 'douyin', 'tiktok', 'reddit', 'blog', 'other')),
  creator_id text not null
    check (creator_id ~ '^[a-z0-9._-]+$'),
  creator_handle text not null
    check (creator_handle ~ '^@[A-Za-z0-9._-]+$'),
  creator_display_name text,
  ownership text not null
    check (ownership in ('owned', 'external_public', 'external_viral')),
  trust_tier text not null
    check (trust_tier in ('verified_creator', 'verified_viral', 'quarantine')),
  relation text not null
    check (relation in ('same_place', 'mentions_place')),
  anti_shill_flags text[] not null default '{}',
  virality_signals jsonb not null default '{"is_viral_threshold_met":false}'::jsonb
    check (jsonb_typeof(virality_signals) = 'object'),
  evidence_quote text not null
    check (char_length(evidence_quote) between 1 and 220),
  extracted_facts jsonb not null default '{}'::jsonb
    check (jsonb_typeof(extracted_facts) = 'object'),
  source_title text,
  published_at timestamptz not null,
  freshness_weight double precision not null default 1
    check (freshness_weight between 0 and 1),
  attribution_required boolean not null default true,
  media_rehosted boolean not null default false,
  pack_version text not null
    check (btrim(pack_version) <> ''),
  created_at timestamptz not null default now(),
  updated_at timestamptz not null default now(),
  constraint place_social_links_place_url_unique unique (savvy_place_id, canonical_url),
  constraint place_social_links_anti_shill_quarantine_check check (
    cardinality(anti_shill_flags) = 0 or trust_tier = 'quarantine'
  ),
  constraint place_social_links_external_copyright_check check (
    ownership = 'owned'
    or (
      attribution_required = true
      and media_rehosted = false
      and char_length(evidence_quote) <= 160
    )
  )
);

alter table place_social_links enable row level security;
revoke all privileges on table place_social_links from public;

create index if not exists idx_place_social_links_place_tier
  on place_social_links(savvy_place_id, trust_tier, published_at desc);
create index if not exists idx_place_social_links_creator_tier
  on place_social_links(creator_id, trust_tier, published_at desc);
create index if not exists idx_place_social_links_handle_tier
  on place_social_links(lower(creator_handle), trust_tier);

-- Optional additive linkage column on user-saved places so CN/TW/Global places
-- can bind to canonical_places without requiring google_place_id.
alter table places add column if not exists savvy_place_id text;
create index if not exists idx_places_savvy_place_id
  on places(savvy_place_id)
  where savvy_place_id is not null;

commit;
