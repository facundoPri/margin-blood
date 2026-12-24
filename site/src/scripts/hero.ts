import wasm from '../margin.wasm?url';
import { Spill, startEngine, type Engine } from './engine';
import { openGore } from './gore';
import { bleedInto, startNote } from './note';
import { hangPane, type Pane } from './pane';

const hero = document.querySelector<HTMLElement>('.hero')!;
const canvas = hero.querySelector<HTMLCanvasElement>('.glass')!;
const bar = hero.querySelector<HTMLElement>('.bar')!;
const bpm = bar.querySelector<HTMLElement>('.bpm')!;
const trace = bar.querySelector<HTMLCanvasElement>('.ecg')!;
const mode = bar.querySelector<HTMLButtonElement>('.mode')!;
const wipe = bar.querySelector<HTMLButtonElement>('.wipe')!;
const splatter = bar.querySelector<HTMLButtonElement>('.splatter')!;
const calm = matchMedia('(prefers-reduced-motion: reduce)');

const past: number[] = [];
function beat(engine: Engine) {
  const rate = engine.bpm();
  bar.classList.toggle('beating', rate > 0);
  bpm.textContent = rate ? `${Math.round(rate)} bpm` : '';
  past.push(rate ? engine.ecg(engine.phase()) : 0);
  if (past.length > trace.width / 2) past.shift();
  const pen = trace.getContext('2d')!;
  pen.clearRect(0, 0, trace.width, trace.height);
  pen.strokeStyle = getComputedStyle(trace).color;
  pen.lineWidth = 2.4;
  pen.lineJoin = 'round';
  pen.beginPath();
  past.forEach((v, i) => pen.lineTo(i * 2, trace.height * (0.68 - v * 0.6)));
  pen.stroke();
}

function throwAt(pane: Pane, x: number, y: number, power: number) {
  pane.spill(Spill.blow, x, 0, y, power);
}

/** One blow on the last word of the headline, once the page has settled. */
function open(pane: Pane) {
  const word = hero.querySelector('h1 .accent')!.getBoundingClientRect();
  const box = hero.getBoundingClientRect();
  const y = word.top - box.top + word.height * 0.55;
  throwAt(pane, word.left - box.left + word.width * 0.62, y, 1.5);
  pane.spill(Spill.cut, word.left - box.left + 10, word.right - box.left - 10, y + word.height * 0.12, 1);
}

async function start() {
  const engine = startEngine((await WebAssembly.instantiate(await (await fetch(wasm)).arrayBuffer(), {})).instance);
  startNote(engine);
  const gore = await openGore(canvas).catch(() => null);
  if (!gore) {
    bar.classList.add('dry');
    bar.querySelector('.why')!.textContent = 'No blood: this browser has no WebGPU';
    return;
  }
  await document.fonts.ready;
  const pane = hangPane(hero, canvas, engine, gore, () => beat(engine));
  let on = !calm.matches;
  const turn = (now: boolean) => {
    on = now;
    pane.turn(on);
    mode.setAttribute('aria-pressed', String(on));
    splatter.disabled = wipe.disabled = !on;
    bleedInto(on ? pane : undefined);
  };
  for (const button of [mode, wipe, splatter]) button.hidden = false;
  mode.addEventListener('click', () => {
    turn(!on);
    if (on) open(pane);
  });
  wipe.addEventListener('click', () => pane.wipe());
  splatter.addEventListener('click', () => {
    const [w, h] = [hero.clientWidth, hero.clientHeight];
    throwAt(pane, w * (0.2 + 0.6 * Math.random()), h * (0.15 + 0.35 * Math.random()), 2.4);
  });
  hero.addEventListener('pointerdown', (event) => {
    if ((event.target as Element).closest('a, button, .note')) return;
    const box = hero.getBoundingClientRect();
    throwAt(pane, event.clientX - box.left, event.clientY - box.top, 1.3);
  });
  hero.addEventListener('pointermove', (event) => {
    const box = hero.getBoundingClientRect();
    pane.smear(event.clientX - box.left, event.clientY - box.top, event.movementX, event.movementY);
  }, { passive: true });
  window.setTimeout(() => {
    turn(on);
    if (on) open(pane);
  }, 700);
}

start().catch(() => { bar.classList.add('dry'); });
