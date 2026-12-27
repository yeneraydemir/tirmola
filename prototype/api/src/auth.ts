// Üyelik: e-posta + şifre, 60 günlük oturum. Prototip kapsamı: e-posta doğrulama ve şifre sıfırlama yok
// (e-posta gönderimi gerekir), Apple ile giriş yok (ayrı App ID kaydı gerekir).
import crypto from 'node:crypto';
import fs from 'node:fs/promises';
import type http from 'node:http';
import { promisify } from 'node:util';
import { pool } from './db.ts';

export interface User { id: string; name: string; email: string }

/** Kullanıcıya gösterilecek, durumu belli hata. */
export class ApiError extends Error {
  readonly status: number;
  constructor(status: number, message: string) { super(message); this.status = status; }
}

const scrypt = promisify(crypto.scrypt) as (p: string, salt: Buffer, len: number) => Promise<Buffer>;
const sha256 = (s: string) => crypto.createHash('sha256').update(s).digest('hex');

async function hashPassword(password: string) {
  const salt = crypto.randomBytes(16);
  return `${salt.toString('base64')}:${(await scrypt(password, salt, 64)).toString('base64')}`;
}

async function verifyPassword(password: string, stored: string) {
  const [salt, hash] = stored.split(':').map((x) => Buffer.from(x, 'base64'));
  return crypto.timingSafeEqual(await scrypt(password, salt, 64), hash);
}
// E-posta kayıtlı değilken de aynı süre harcanır; yanıt süresinden üyelik anlaşılmasın.
const dummyHash = hashPassword(crypto.randomBytes(16).toString('hex'));

export async function migrate() {
  for (const f of ['003_accounts.sql', '004_places.sql']) {
    await pool.query(await fs.readFile(new URL(`../../db/init/${f}`, import.meta.url), 'utf8'));
  }
}

// Basit deneme sınırı: anahtar başına 15 dakikada en fazla `max`. Bellekte; tek sunucu için yeterli.
const attempts = new Map<string, { count: number; until: number }>();
export function limit(key: string, max: number) {
  const now = Date.now();
  if (attempts.size > 10_000) for (const [k, v] of attempts) if (v.until < now) attempts.delete(k);
  const a = attempts.get(key);
  if (!a || a.until < now) { attempts.set(key, { count: 1, until: now + 15 * 60_000 }); return; }
  if (++a.count > max) throw new ApiError(429, 'Çok fazla deneme yapıldı. 15 dakika sonra tekrar deneyin.');
}

const text = (v: unknown) => (typeof v === 'string' ? v : '');
const cleanEmail = (v: unknown) => text(v).trim().toLowerCase();

async function openSession(user: User) {
  const token = crypto.randomBytes(32).toString('base64url');
  await pool.query('DELETE FROM sessions WHERE expires_at < now()');
  await pool.query(`INSERT INTO sessions VALUES ($1, $2, now() + interval '60 days')`, [sha256(token), user.id]);
  return { token, user };
}

export async function register(body: any, ip: string) {
  limit(`register:${ip}`, 20);
  const name = text(body.name).trim(), email = cleanEmail(body.email), password = text(body.password);
  if (name.length < 2 || name.length > 40) throw new ApiError(400, 'Adınızı yazın.');
  if (email.length > 254 || !/^[^\s@]+@[^\s@]+\.[^\s@]{2,}$/.test(email)) throw new ApiError(400, 'E-posta adresi hatalı görünüyor. Kontrol edin.');
  if (password.length < 10 || password.length > 200) throw new ApiError(400, 'Şifre en az 10 karakter olmalı.');
  const { rows } = await pool.query(
    `INSERT INTO users (name, email, password_hash) VALUES ($1, $2, $3)
     ON CONFLICT (email) DO NOTHING RETURNING id, name, email`, [name, email, await hashPassword(password)]);
  if (!rows.length) throw new ApiError(409, 'Bu e-posta ile zaten üyelik var. "Zaten üyeyim" ile giriş yapın.');
  return openSession(rows[0]);
}

export async function login(body: any, ip: string) {
  const email = cleanEmail(body.email), password = text(body.password).slice(0, 200);
  limit(`login:${ip}:${email}`, 8);
  const { rows } = await pool.query('SELECT id, name, email, password_hash FROM users WHERE email = $1', [email]);
  const ok = await verifyPassword(password, rows[0]?.password_hash ?? await dummyHash);
  if (!rows.length || !ok) throw new ApiError(401, 'E-posta ya da şifre yanlış.');
  attempts.delete(`login:${ip}:${email}`);
  return openSession({ id: rows[0].id, name: rows[0].name, email: rows[0].email });
}

const bearer = (req: http.IncomingMessage) => /^Bearer ([\w-]{20,100})$/.exec(req.headers.authorization ?? '')?.[1] ?? '';

/** Üye değilse 401 fırlatır. */
export async function requireUser(req: http.IncomingMessage): Promise<User> {
  const { rows } = await pool.query(
    `SELECT u.id, u.name, u.email FROM sessions s JOIN users u ON u.id = s.user_id
      WHERE s.token_hash = $1 AND s.expires_at > now()`, [sha256(bearer(req))]);
  if (!rows.length) throw new ApiError(401, 'Devam etmek için giriş yapın.');
  return rows[0];
}

export async function logout(req: http.IncomingMessage) {
  await pool.query('DELETE FROM sessions WHERE token_hash = $1', [sha256(bearer(req))]);
}

export async function deleteAccount(user: User) {
  await pool.query('DELETE FROM users WHERE id = $1', [user.id]); // oturumlar da silinir (CASCADE)
}

export async function savedFacilities(user: User) {
  const { rows } = await pool.query(
    `SELECT f.id::int, f.name, f.category, concat_ws(', ', f.ilce, f.il) AS area, ST_X(f.location::geometry) AS lon, ST_Y(f.location::geometry) AS lat
       FROM saved_facilities s JOIN facilities f ON f.id = s.facility_id
      WHERE s.user_id = $1 ORDER BY s.saved_at DESC LIMIT 500`, [user.id]);
  return rows;
}

export async function setSaved(user: User, facilityId: number, saved: boolean) {
  if (!saved) { await pool.query('DELETE FROM saved_facilities WHERE user_id = $1 AND facility_id = $2', [user.id, facilityId]); return; }
  const { rowCount } = await pool.query('SELECT 1 FROM facilities WHERE id = $1', [facilityId]);
  if (!rowCount) throw new ApiError(404, 'Bu durak artık listede yok.');
  await pool.query('INSERT INTO saved_facilities (user_id, facility_id) VALUES ($1, $2) ON CONFLICT DO NOTHING', [user.id, facilityId]);
}
