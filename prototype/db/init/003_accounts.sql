-- Üyelik. Sunucu her açılışta da çalıştırır (mevcut veri tabanları için), bu yüzden tekrar çalıştırılabilir olmalı.
CREATE TABLE IF NOT EXISTS users (
  id            uuid PRIMARY KEY DEFAULT gen_random_uuid(),
  name          text NOT NULL,
  email         text NOT NULL UNIQUE,   -- küçük harfe çevrilmiş
  password_hash text NOT NULL,          -- scrypt: tuz:özet (base64)
  created_at    timestamptz NOT NULL DEFAULT now()
);

-- Oturum anahtarının kendisi saklanmaz, yalnızca SHA-256 özeti.
CREATE TABLE IF NOT EXISTS sessions (
  token_hash text PRIMARY KEY,
  user_id    uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  expires_at timestamptz NOT NULL
);
CREATE INDEX IF NOT EXISTS sessions_user_ix ON sessions (user_id);

-- Üyenin kaydettiği duraklar (hesap gerektiren özellik).
CREATE TABLE IF NOT EXISTS saved_facilities (
  user_id     uuid NOT NULL REFERENCES users(id) ON DELETE CASCADE,
  facility_id bigint NOT NULL REFERENCES facilities(id) ON DELETE CASCADE,
  saved_at    timestamptz NOT NULL DEFAULT now(),
  PRIMARY KEY (user_id, facility_id)
);
