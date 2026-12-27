// Protomaps basemaps şemasından gündüz/gece MapLibre stillerini üretir (Türkçe etiketler).
// Kaynak adresi çalışma anında uygulama tarafından doldurulur: pmtiles://__PMTILES_URL__
import fs from 'node:fs';
import { layers, namedFlavor } from '@protomaps/basemaps';

// Sakin zemin, belirgin otoyol: rota ve duraklar öne çıksın. Protomaps'in varsayılan camgöbeği denizi değiştirildi.
const day = {
  background: '#EEF0F2', earth: '#F4F3F0', water: '#B9D3E6', ocean_label: '#5F86A6',
  park_a: '#E1ECDD', park_b: '#D5E6CF', wood_a: '#E0EBDC', wood_b: '#D3E4CD', scrub_a: '#E6EDDF', scrub_b: '#DCE8D4',
  industrial: '#EAE8EC', school: '#EFEBE4', hospital: '#F2E6E6', pedestrian: '#EFEDE7', aerodrome: '#E6E8EE', runway: '#D8DBE3',
  sand: '#F1ECDD', beach: '#F3ECD8', military: '#EAE8E3', zoo: '#E1ECDD', buildings: '#E4E2DE',
  highway: '#F6CE7E', highway_casing_early: '#DDAA4C', highway_casing_late: '#DDAA4C', bridges_highway: '#F6CE7E', bridges_highway_casing: '#DDAA4C',
  tunnel_highway: '#FAE6BC', tunnel_highway_casing: '#E6CC94',
  major: '#FFFFFF', major_casing_early: '#CFCFD2', major_casing_late: '#CFCFD2', bridges_major: '#FFFFFF', bridges_major_casing: '#CFCFD2',
  city_label: '#2E3440', city_label_halo: '#FFFFFF', subplace_label: '#6B7280', subplace_label_halo: '#FFFFFF',
  roads_label_major: '#5B6270', roads_label_minor: '#7A808C', state_label: '#9AA0AB', country_label: '#7A808C',
  landcover: { grassland: '#E9F0E2', barren: '#F3EEE2', urban_area: '#ECEBE9', farmland: '#EFF1E6', glacier: '#FFFFFF', scrub: '#E8EEDF', forest: '#DCE9D7' },
};
const night = {
  background: '#11161F', earth: '#171D28', water: '#0C1A2C', ocean_label: '#4F6E8F',
  park_a: '#18241F', park_b: '#1A2A22', wood_a: '#18231F', wood_b: '#1A2822', scrub_a: '#19221F', scrub_b: '#1B2622',
  industrial: '#1B212D', school: '#1C212B', hospital: '#221F29', pedestrian: '#1B212C', aerodrome: '#1B2230', runway: '#2A3344',
  sand: '#1E2129', beach: '#22252C', military: '#1C212A', zoo: '#18241F', buildings: '#1F2735',
  highway: '#6C7A93', highway_casing_early: '#141A24', highway_casing_late: '#141A24', bridges_highway: '#6C7A93', bridges_highway_casing: '#141A24',
  major: '#3B475B', bridges_major: '#3B475B', link: '#3B475B', bridges_link: '#3B475B', minor_a: '#2A3444', minor_b: '#263040', other: '#263040', minor_service: '#232C3A',
  city_label: '#C3CCDA', city_label_halo: '#11161F', subplace_label: '#8290A5', subplace_label_halo: '#11161F',
  roads_label_major: '#94A1B5', roads_label_major_halo: '#171D28', roads_label_minor: '#6F7C91', roads_label_minor_halo: '#171D28',
  state_label: '#5A6679', country_label: '#8290A5', railway: '#2A3344', boundaries: '#4A576B',
  landcover: { grassland: '#19231F', barren: '#1E2128', urban_area: '#1A202C', farmland: '#1A2220', glacier: '#2A3344', scrub: '#1B2421', forest: '#182620' },
};

const outDir = process.argv[2] ?? '../../ios/TirMola/Resources';
fs.mkdirSync(outDir, { recursive: true });
for (const [file, flavor, colors] of [['style-day.json', 'light', day], ['style-night.json', 'dark', night]] as const) {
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
    layers: layers('protomaps', { ...namedFlavor(flavor), ...colors }, { lang: 'tr' })
      .filter((l) => l.id !== 'pois') // kendi duraklarımız gösterilir,
  };
  fs.writeFileSync(`${outDir}/${file}`, JSON.stringify(style));
  console.log(`${file}: ${style.layers.length} katman`);
}
