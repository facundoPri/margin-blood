// The glass over the first screen: what happens on the page, as blood on it.
import type { Engine } from './engine';
import type { Gore } from './gore';

const MOST_CELLS = 1100;
const FEWEST_CELLS = 480;

export function hangPane(hero: HTMLElement, canvas: HTMLCanvasElement, engine: Engine, gore: Gore, beat: () => void) {
  let most = MOST_CELLS;
  let fit = 1;
  let [cols, rows] = [0, 0];
  let last = 0;
  let running = false;
  let visible = true;
  let on = true;
  let stale = false;

  function size() {
    const [w, h] = [hero.clientWidth, hero.clientHeight];
    fit = Math.min(1, most / Math.max(w, h));
    const sharp = Math.min(devicePixelRatio, 2);
    [cols, rows] = [Math.floor(w * fit), Math.floor(h * fit)];
    canvas.width = Math.floor(w * fit * sharp);
    canvas.height = Math.floor(h * fit * sharp);
    engine.open(w, h, fit, sharp);
    gore.size(cols, rows);
    stale = true;
  }

  // Draws the page's own words where they stand, for the film to cling to.
  const slate = new OffscreenCanvas(1, 1);
  function trace() {
    stale = false;
    slate.width = cols;
    slate.height = rows;
    const ink = slate.getContext('2d', { willReadFrequently: true })!;
    const box = hero.getBoundingClientRect();
    ink.setTransform(fit, 0, 0, fit, -box.left * fit, -box.top * fit);
    ink.textBaseline = 'alphabetic';
    const walker = document.createTreeWalker(hero, NodeFilter.SHOW_TEXT);
    const range = document.createRange();
    while (walker.nextNode()) {
      const node = walker.currentNode as Text;
      const parent = node.parentElement!;
      if (!node.data.trim() || parent.closest('[hidden], textarea, script, .btn')) continue;
      const style = getComputedStyle(parent);
      ink.font = `${style.fontWeight} ${style.fontSize} ${style.fontFamily}`;
      ink.letterSpacing = style.letterSpacing === 'normal' ? '0px' : style.letterSpacing;
      for (const word of node.data.matchAll(/\S+/g)) {
        range.setStart(node, word.index);
        range.setEnd(node, word.index + word[0].length);
        const at = range.getBoundingClientRect();
        if (!at.width) continue;
        const { fontBoundingBoxAscent: up, fontBoundingBoxDescent: down } = ink.measureText(word[0]);
        ink.fillText(word[0], at.left, at.top + (at.height - up - down) / 2 + up);
      }
    }
    // A bead gathers along the top edge of the note and the button.
    ink.lineWidth = 3;
    for (const ledge of hero.querySelectorAll('.note, .btn')) {
      const at = ledge.getBoundingClientRect();
      ink.beginPath();
      ink.roundRect(at.left, at.top, at.width, at.height, parseFloat(getComputedStyle(ledge).borderRadius));
      ink.stroke();
    }
    const { data } = ink.getImageData(0, 0, cols, rows);
    const cover = new Uint8Array(cols * rows);
    for (let i = 0; i < cover.length; i++) cover[i] = data[i * 4 + 3];
    gore.letters(cover);
  }

  function frame(now: number) {
    running = false;
    if (!on || !visible || document.hidden) return;
    if (gore.busy()) {
      running = true;
      requestAnimationFrame(frame);
      return;
    }
    if (stale) trace();
    const step = engine.step(Math.min((now - last) / 1000, 0.034));
    last = now;
    beat();
    if (!step || gore.lost()) {
      // Dry: the time to go down to a film this GPU can keep up with.
      if (gore.cost() > 40 && most > FEWEST_CELLS) {
        most = Math.max(most * 0.65, FEWEST_CELLS);
        size();
      }
      return;
    }
    gore.frame(step.params, step.substeps, step.clear);
    running = true;
    requestAnimationFrame(frame);
  }
  function wake() {
    if (running || !on || !visible) return;
    running = true;
    last = performance.now() - 16;
    requestAnimationFrame(frame);
  }

  size();
  new ResizeObserver(() => {
    if (Math.floor(hero.clientWidth * fit) !== cols || Math.floor(hero.clientHeight * fit) !== rows) size();
  }).observe(hero);
  new IntersectionObserver(([entry]) => { visible = entry.isIntersecting; wake(); }).observe(hero);
  document.addEventListener('visibilitychange', wake);

  return {
    /** `a`, `b` and `y` are in points of the first screen; see `web_spill`. */
    spill(what: number, a: number, b: number, y: number, power: number) {
      if (!on) return;
      gore.throw(engine.spill(what, a, b, y, power));
      wake();
    },
    smear(x: number, y: number, dx: number, dy: number) {
      if (running) engine.smear(x, y, dx, dy);
    },
    stroke(weight: number) {
      engine.stroke(weight);
      wake();
    },
    wipe() {
      engine.wipe();
      wake();
    },
    /** The words moved. */
    rewrite() { stale = true; },
    turn(now: boolean) {
      on = now;
      canvas.hidden = !on;
      if (on) size();
    },
  };
}

export type Pane = ReturnType<typeof hangPane>;
