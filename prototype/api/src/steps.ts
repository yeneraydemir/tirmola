// Yol tarifi: Valhalla'nın dönüş listesinden sürücüye gösterilecek ve okunacak adımlar.
// Valhalla'nın hazır Türkçe cümleleri kullanılmaz ("Vatan Caddesi yönüne sağa dönün", "Decam edin", "2.5kilometre");
// tür, yol adı ve levha bilgisinden kısa cümle kurulur. Yol adına ek getirilmez, ad cümleden sonra söylenir.

export interface Step {
  /** Ok simgesi: right, slightRight, sharpRight, left, slightLeft, sharpLeft, uTurn, straight, keepRight, keepLeft,
   *  exitRight, exitLeft, merge, roundabout, ferry, arrive */
  kind: string;
  /** "Sağa dönün" */
  text: string;
  /** Levhada yazan ya da girilecek yol: "K-12 · İzmit (Batı)", "Vatan Caddesi" */
  detail: string | null;
  /** Aynı bilginin sesli okunuşu: "K-12 çıkışı, İzmit Batı yönü" */
  spokenDetail: string | null;
  /** Dönel kavşakta kaçıncı çıkış. */
  exit?: number;
  /** Dönüşün yol çizgisindeki nokta sırası. */
  index: number;
  /** Yolun başından bu dönüşe kadar geçen tahmini süre (s). */
  atS: number;
}

export interface Maneuver {
  type: number; time: number; begin_shape_index: number;
  street_names?: string[]; begin_street_names?: string[]; roundabout_exit_count?: number;
  sign?: Record<string, { text: string }[]>;
}

const KINDS: Record<number, [string, string]> = {
  4: ['arrive', 'Varış yerinize geldiniz'], 5: ['arrive', 'Varış yeriniz sağda'], 6: ['arrive', 'Varış yeriniz solda'],
  9: ['slightRight', 'Hafif sağa dönün'], 10: ['right', 'Sağa dönün'], 11: ['sharpRight', 'Keskin sağa dönün'],
  12: ['uTurn', 'Geri dönün'], 13: ['uTurn', 'Geri dönün'],
  14: ['sharpLeft', 'Keskin sola dönün'], 15: ['left', 'Sola dönün'], 16: ['slightLeft', 'Hafif sola dönün'],
  17: ['straight', 'Düz devam edin'], 18: ['exitRight', 'Sağdaki bağlantı yoluna girin'], 19: ['exitLeft', 'Soldaki bağlantı yoluna girin'],
  20: ['exitRight', 'Sağdan çıkın'], 21: ['exitLeft', 'Soldan çıkın'],
  22: ['straight', 'Düz devam edin'], 23: ['keepRight', 'Sağda kalın'], 24: ['keepLeft', 'Solda kalın'],
  25: ['merge', 'Yola katılın'], 37: ['merge', 'Yola katılın'], 38: ['merge', 'Yola katılın'],
  26: ['roundabout', 'Dönel kavşağa girin'],
  28: ['ferry', 'Feribota binin'], 29: ['ferry', 'Feribottan inin'],
};
const ORDINAL = ['', 'birinci', 'ikinci', 'üçüncü', 'dördüncü', 'beşinci', 'altıncı', 'yedinci', 'sekizinci'];

const clean = (s: string) => s.replace(/\s*\(/g, ' (').trim();
const forSpeech = (s: string) => s.replace(/[()]/g, ' ').replace(/\s+/g, ' ').replace(/ ,/g, ',').trim();
/** "2914" gibi yalın yerel numaralar levhada işe yaramaz. */
const roadName = (m: Maneuver) =>
  [...(m.begin_street_names ?? []), ...(m.street_names ?? [])].map(clean).find((n) => n && !/^\d+$/.test(n)) ?? null;

function describe(m: Maneuver): { detail: string | null; spokenDetail: string | null } {
  const sign = (k: string, max: number) => (m.sign?.[k] ?? []).slice(0, max).map((e) => clean(e.text)).filter(Boolean);
  const number = sign('exit_number_elements', 1)[0];
  const toward = sign('exit_toward_elements', 2);
  const branch = sign('exit_branch_elements', 1);
  const place = toward.length ? toward : branch.length ? branch : [roadName(m)].filter((x): x is string => !!x);
  const shown = [number, place.join(', ')].filter(Boolean).join(' · ');
  const spoken = [number && `${number} çıkışı`, place.length && forSpeech(place.join(', ')) + (toward.length ? ' yönü' : '')].filter(Boolean).join(', ');
  return { detail: shown || null, spokenDetail: spoken || null };
}

/** Başlangıç, ad değişimi ve "devam edin" adımları atılır: sürücünün bir şey yapması gerekmez. */
export function steps(maneuvers: Maneuver[]): Step[] {
  const out: Step[] = [];
  let elapsed = 0;
  maneuvers.forEach((m, i) => {
    const known = KINDS[m.type];
    if (known) {
      let [kind, text] = known;
      let about = m, exit: number | undefined;
      if (m.type === 26) {
        // Dönel kavşağa giriş ve çıkış tek adımdır; yol adı çıkıştakidir.
        const n = m.roundabout_exit_count ?? 0;
        if (ORDINAL[n]) { text = `Dönel kavşakta ${ORDINAL[n]} çıkıştan çıkın`; exit = n; }
        if (maneuvers[i + 1]?.type === 27) about = maneuvers[i + 1];
      }
      const said = kind === 'arrive' || kind === 'ferry' ? { detail: null, spokenDetail: null } : describe(about);
      out.push({ kind, text, ...said, exit, index: m.begin_shape_index, atS: Math.round(elapsed) });
    }
    elapsed += m.time;
  });
  return out;
}
