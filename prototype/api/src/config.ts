export const config = {
  databaseUrl: process.env.DATABASE_URL ?? 'postgres://tirmola:tirmola_dev@localhost:5433/tirmola',
  valhallaUrl: process.env.VALHALLA_URL ?? 'http://localhost:8002',
  port: Number(process.env.PORT ?? 3000),
};

/** Türkiye'de yaygın çekici + yarı römork (TIR) için yasal üst sınırlara yakın varsayılan profil. */
export const defaultVehicle: Vehicle = {
  height: 4.0, width: 2.55, length: 16.5, weight: 40, axleLoad: 11.5, hazmat: false,
};

export interface Vehicle {
  height: number; width: number; length: number; weight: number; axleLoad: number; hazmat: boolean;
}

export interface LatLon { lat: number; lon: number }
