// Protomaps basemaps şemasından gündüz/gece MapLibre stillerini üretir (Türkçe etiketler).
// Kaynak adresi çalışma anında uygulama tarafından doldurulur: pmtiles://__PMTILES_URL__
import fs from 'node:fs';
import { layers, namedFlavor } from '@protomaps/basemaps';

const outDir = process.argv[2] ?? '../../ios/TirMola/Resources';
fs.mkdirSync(outDir, { recursive: true });
for (const [file, flavor] of [['style-day.json', 'light'], ['style-night.json', 'dark']] as const) {
  const style = {
    version: 8,
    name: `TirMola ${flavor}`,
    // Prototipte Protomaps'in genel varlıkları; üretimde kendi CDN'imiz (Latin Extended-A dahil glyph seti).
    glyphs: 'https://protomaps.github.io/basemaps-assets/fonts/{fontstack}/{range}.pbf',
    sprite: `https://protomaps.github.io/basemaps-assets/sprites/v4/${flavor}`,
    sources: {
      protomaps: {
        type: 'vector',
        url: 'pmtiles://__PMTILES_URL__',
        attribution: '© OpenStreetMap katkıda bulunanlar',
      },
    },
    layers: layers('protomaps', namedFlavor(flavor), { lang: 'tr' }),
  };
  fs.writeFileSync(`${outDir}/${file}`, JSON.stringify(style));
  console.log(`${file}: ${style.layers.length} katman`);
}
