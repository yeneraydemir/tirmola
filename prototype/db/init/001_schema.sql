-- TırMola prototip şeması: yalnızca rota üstü tesis ve kısıtlama ölçümleri için gereken alt küme.
CREATE EXTENSION IF NOT EXISTS postgis;
CREATE EXTENSION IF NOT EXISTS pg_trgm;
CREATE EXTENSION IF NOT EXISTS unaccent;

CREATE TABLE facilities (
  id          bigserial PRIMARY KEY,
  source      text NOT NULL CHECK (source IN ('osm', 'synthetic', 'founder', 'user', 'business', 'admin')),
  source_ref  text,
  name        text,
  category    text NOT NULL,          -- akaryakit, dinlenme_tesisi, mola_alani, tir_parki, otopark
  location    geography(Point, 4326) NOT NULL,
  props       jsonb NOT NULL DEFAULT '{}',
  UNIQUE (source, source_ref)
);
CREATE INDEX facilities_location_gix ON facilities USING gist (location);
CREATE INDEX facilities_location_geom_gix ON facilities USING gist ((location::geometry));

-- Admin onaylı yol kısıtlamaları (Valhalla isteğine exclude_polygons olarak eklenir).
CREATE TABLE road_restrictions (
  id          bigserial PRIMARY KEY,
  kind        text NOT NULL CHECK (kind IN ('maxheight', 'maxweight', 'maxwidth', 'maxlength', 'maxaxleload', 'hgv_no', 'hazmat_no')),
  value       numeric,                -- metre veya ton; hgv_no / hazmat_no için NULL
  geom        geography(Geometry, 4326) NOT NULL,
  note        text,
  verified_at timestamptz NOT NULL DEFAULT now()
);
CREATE INDEX road_restrictions_geom_gix ON road_restrictions USING gist (geom);
