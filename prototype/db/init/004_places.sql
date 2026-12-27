-- Yer arama. Sunucu her açılışta da çalıştırır; tekrar çalıştırılabilir olmalı.
CREATE TABLE IF NOT EXISTS places (
  id       bigserial PRIMARY KEY,
  name     text NOT NULL,
  kind     text NOT NULL,      -- il, ilce, mahalle, koy, sanayi, isletme, liman, iskele, sinir_kapisi
  ilce     text,
  il       text NOT NULL,
  haystack text NOT NULL,      -- sadeleştirilmiş ' ad ilçe il' (search.ts fold)
  weight   int NOT NULL,       -- aramada öncelik
  location geography(Point, 4326) NOT NULL
);
ALTER TABLE facilities ADD COLUMN IF NOT EXISTS ilce text;
ALTER TABLE facilities ADD COLUMN IF NOT EXISTS il text;
ALTER TABLE facilities ADD COLUMN IF NOT EXISTS haystack text;
