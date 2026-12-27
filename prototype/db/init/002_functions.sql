-- Rota üstü tesis sorgusunun iki sürümü. Prototip, hangisinin yeterince hızlı olduğunu ölçer.
-- Tekrar çalıştırılabilir: psql -f db/init/002_functions.sql
DROP FUNCTION IF EXISTS facilities_along_route_naive(geography, double precision, int);
DROP FUNCTION IF EXISTS facilities_along_route(geography, double precision, int);

-- A) Doğrudan: geography üzerinde ST_DWithin. Uzun, çapraz rotalarda sınır kutusu büyür ve aday sayısı patlayabilir.
CREATE OR REPLACE FUNCTION facilities_along_route_naive(route geography, max_dist_m double precision, max_rows int DEFAULT 200)
RETURNS TABLE (id bigint, name text, category text, lon double precision, lat double precision, dist_m double precision, along_m double precision)
LANGUAGE sql STABLE AS $$
  WITH r AS (SELECT route AS g, route::geometry AS gm, ST_Length(route) AS len)
  SELECT f.id, f.name, f.category, ST_X(f.location::geometry), ST_Y(f.location::geometry),
         ST_Distance(f.location, r.g) AS dist_m,
         ST_LineLocatePoint(r.gm, f.location::geometry) * r.len AS along_m
  FROM facilities f, r
  WHERE ST_DWithin(f.location, r.g, max_dist_m)
  ORDER BY along_m
  LIMIT max_rows;
$$;

-- B) Parçalı: rota tamponu küçük poligonlara bölünür, her parça indeksi dar bir kutuyla tarar.
--    Tampon metrik (EPSG:3857 yerine yerel UTM 35/36N) hesaplanır; Türkiye 26–45° boylamda olduğu için
--    boylama göre UTM dilimi seçilir. Mesafe ve rota üstü konum yine geography ile kesin hesaplanır.
CREATE OR REPLACE FUNCTION facilities_along_route(route geography, max_dist_m double precision, max_rows int DEFAULT 200)
RETURNS TABLE (id bigint, name text, category text, lon double precision, lat double precision, dist_m double precision, along_m double precision)
LANGUAGE sql STABLE AS $$
  WITH r AS (
    SELECT route AS g, route::geometry AS gm, ST_Length(route) AS len,
           (32600 + floor((ST_X(ST_Centroid(route::geometry)) + 180) / 6)::int + 1) AS srid
  ),
  parts AS (
    SELECT ST_Transform(ST_Subdivide(ST_Buffer(ST_Transform(r.gm, r.srid), max_dist_m), 64), 4326) AS p FROM r
  ),
  cand AS (
    SELECT DISTINCT f.id FROM facilities f JOIN parts ON ST_Intersects(f.location::geometry, parts.p)
  )
  SELECT f.id, f.name, f.category, ST_X(f.location::geometry), ST_Y(f.location::geometry),
         ST_Distance(f.location, r.g) AS dist_m,
         ST_LineLocatePoint(r.gm, f.location::geometry) * r.len AS along_m
  FROM cand JOIN facilities f USING (id), r
  WHERE ST_DWithin(f.location, r.g, max_dist_m)
  ORDER BY along_m
  LIMIT max_rows;
$$;

-- Araç profilinin aştığı kısıtlamalar, rota koridorunda (ilk rotanın çevresinde) küçük poligonlar olarak.
CREATE OR REPLACE FUNCTION restrictions_for_vehicle(
  corridor geography, corridor_m double precision,
  v_height numeric, v_weight numeric, v_width numeric, v_length numeric, v_axle numeric, v_hazmat boolean)
RETURNS TABLE (id bigint, kind text, value numeric, ring geometry)
LANGUAGE sql STABLE AS $$
  SELECT rr.id, rr.kind, rr.value,
         -- Valhalla exclude_polygons dış halka bekler; nokta/çizgi kısıtlamayı 15 m tampona çevir.
         ST_ExteriorRing((ST_Dump(ST_Buffer(rr.geom, 15)::geometry)).geom) AS ring
  FROM road_restrictions rr
  WHERE ST_DWithin(rr.geom, corridor, corridor_m)
    AND (
         (rr.kind = 'maxheight'   AND v_height > rr.value)
      OR (rr.kind = 'maxweight'   AND v_weight > rr.value)
      OR (rr.kind = 'maxwidth'    AND v_width  > rr.value)
      OR (rr.kind = 'maxlength'   AND v_length > rr.value)
      OR (rr.kind = 'maxaxleload' AND v_axle   > rr.value)
      OR  rr.kind = 'hgv_no'
      OR (rr.kind = 'hazmat_no'   AND v_hazmat)
    );
$$;
