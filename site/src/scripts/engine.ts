// The app's own code, compiled from Blood to WebAssembly (web/web.blood): the markdown, the math
// and everything about the blood that does not run on the GPU.

export interface Line {
  /** Heading, task, list, quote, code or paragraph. */
  kind: 'h' | 't' | 'l' | 'q' | 'c' | 'p';
  /** Where the text starts, after `# ` or `- [ ] `, in UTF-8 bytes. */
  content: number;
  checked: boolean;
  answer?: { text: string; copy: string; negative: boolean };
}

export const Spill = { blow: 0, slash: 1, cut: 2, drip: 3, flood: 4 } as const;
export const DROP_BYTES = 32;
export const PARAM_BYTES = 128;
const MOST_DROPS = 1600;
const PAGE = 1 << 18;

type Pure = (...args: number[]) => number;

export function startEngine(instance: WebAssembly.Instance) {
  const wasm = instance.exports as Record<string, Pure> & { memory: WebAssembly.Memory };
  wasm.__wasm_call_ctors?.();
  const reserve = (bytes: number) => {
    const at = wasm.blood_alloc(bytes, 16) >>> 0;
    if (!at) throw new Error('out of memory');
    return at;
  };
  const [text, page] = [reserve(PAGE), reserve(PAGE)];
  const [glass, params, drops] = [reserve(wasm.web_glass_size()), reserve(PARAM_BYTES), reserve(MOST_DROPS * DROP_BYTES)];
  const bytes = (at: number, n: number) => new Uint8Array(wasm.memory.buffer, at, n);
  const encoder = new TextEncoder();
  const decoder = new TextDecoder();
  bytes(glass, wasm.web_glass_size()).fill(0);

  return {
    /** What the app does after every key. Null when the note is too long for the page. */
    read(note: string): Line[] | null {
      const { read, written } = encoder.encodeInto(note, bytes(text, PAGE));
      if (read < note.length) return null;
      const length = wasm.web_read(text, written, page, PAGE) >>> 0;
      if (!length) return null;
      return decoder.decode(bytes(page, length)).split('\n').map((line) => {
        const [kind, content, checked, negative, shown, copy] = line.split('\x1f');
        return {
          kind: kind as Line['kind'],
          content: Number(content),
          checked: checked === '1',
          answer: shown === undefined ? undefined : { text: shown, copy, negative: negative === '1' },
        };
      });
    },
    open: (w: number, h: number, fit: number, sharp: number) =>
      wasm.web_open(glass, (Math.random() * 0x7fffffff) | 0, w, h, fit, sharp, 1),
    /** The drops it threw, to be sent to the GPU before anything else is called. */
    spill(what: number, a: number, b: number, y: number, power: number) {
      const n = wasm.web_spill(glass, what, a, b, y, power, drops, MOST_DROPS);
      return bytes(drops, n * DROP_BYTES);
    },
    wipe: () => wasm.web_wipe(glass),
    stroke: (weight: number) => wasm.web_stroke(glass, weight),
    smear: (x: number, y: number, dx: number, dy: number) => wasm.web_smear(glass, x, y, dx, dy),
    /** Moves time on. Null once nothing moves any more. */
    step(dt: number) {
      const code = wasm.web_step(glass, dt, params);
      return code ? { params: bytes(params, PARAM_BYTES), substeps: code & 255, clear: code > 255 } : null;
    },
    /** 0 when nobody has typed for a while. */
    bpm: () => wasm.web_bpm(glass),
    phase: () => wasm.web_phase(glass),
    ecg: (phase: number) => wasm.web_ecg(phase),
  };
}

export type Engine = ReturnType<typeof startEngine>;
