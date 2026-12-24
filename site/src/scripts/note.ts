// The note in the first screen. The words are a textarea; the lines under it are what it says,
// styled and answered by the app's engine after every key, as the app does.
import type { Engine, Line } from './engine';
import { Spill } from './engine';
import type { Pane } from './pane';

const root = document.querySelector<HTMLElement>('.note')!;
const hero = document.querySelector<HTMLElement>('.hero')!;
const input = root.querySelector('textarea')!;
const ink = root.querySelector<HTMLElement>('.ink')!;
const title = root.querySelector<HTMLElement>('.note-title')!;
const words = root.querySelector<HTMLElement>('.words')!;
const feedback = root.querySelector<HTMLElement>('.feedback')!;
const encoder = new TextEncoder();
const decoder = new TextDecoder();

let engine: Engine;
let pane: Pane | undefined;
let lines: Line[] = [];
let bleeding = 0;
let timer = 0;

const place = (el: Element) => {
  const [at, box] = [el.getBoundingClientRect(), hero.getBoundingClientRect()];
  return { x0: at.left - box.left, x1: at.right - box.left, y: at.top - box.top + at.height * 0.55, bottom: at.bottom - box.top };
};

function span(className: string, text: string) {
  const el = document.createElement('span');
  el.className = className;
  el.textContent = text;
  return el;
}

function lay(text: string, line: Line) {
  const row = document.createElement('div');
  row.className = `line ${line.kind}${line.checked ? ' checked' : ''}`;
  const raw = encoder.encode(text);
  const marker = decoder.decode(raw.subarray(0, line.content));
  const box = line.kind === 't' ? marker.indexOf('[') : -1;
  if (box >= 0) row.append(span('gone', marker.slice(0, box)), span('box', marker.slice(box, box + 3)), span('gone', marker.slice(box + 3)));
  else if (marker) row.append(span('marker', marker));
  // `Distance: 12 km in miles`: the label steps back.
  const rest = text.slice(marker.length);
  const label = line.answer && rest.match(/^[^:]+: /)?.[0];
  if (label) row.append(span('label', label));
  row.append(span('words-of', rest.slice(label?.length ?? 0)));
  if (!rest && !marker) row.append(document.createElement('br'));
  if (line.answer) {
    const { text: shown, copy, negative } = line.answer;
    const button = document.createElement('button');
    button.type = 'button';
    button.className = negative ? 'answer owed' : 'answer';
    button.textContent = shown;
    button.setAttribute('aria-label', `Copy ${shown}`);
    button.addEventListener('click', () => copyAnswer(button, copy));
    row.append(button);
  }
  return row;
}

async function copyAnswer(button: HTMLElement, answer: string) {
  const { x0, x1, y } = place(button);
  pane?.spill(Spill.blow, (x0 + x1) / 2, 0, y, 0.33);
  try {
    await navigator.clipboard.writeText(answer);
    feedback.textContent = `Copied ${answer}`;
  } catch {
    getSelection()?.selectAllChildren(button);
    feedback.textContent = 'Copying is blocked here. The answer is selected.';
  }
  clearTimeout(timer);
  timer = window.setTimeout(() => { feedback.textContent = ''; }, 3000);
}

function read() {
  const next = engine.read(input.value);
  if (!next) return;
  const owed = lines.filter((line) => line.answer?.negative).length;
  lines = next;
  const texts = input.value.split('\n');
  ink.replaceChildren(...lines.map((line, i) => lay(texts[i], line)));
  title.textContent = texts[0]?.replace(/^#+ /, '').trim() || 'New note';
  const count = [...ink.querySelectorAll('.label, .words-of')].reduce((n, el) => n + (el.textContent!.match(/\S+/g)?.length ?? 0), 0);
  words.textContent = `${count} ${count === 1 ? 'word' : 'words'}`;
  pane?.rewrite();
  const wounds = ink.querySelectorAll('.owed');
  if (wounds.length > owed) wound(wounds[wounds.length - 1]);
}

/** A loss: it opens, then drips for nine seconds. */
function wound(el: Element) {
  const { x0, y } = place(el);
  pane?.spill(Spill.blow, x0 + 8, -0.6, y, 0.5);
  const first = !bleeding;
  bleeding = performance.now() + 9000;
  if (first) window.setTimeout(drip, 900);
}
function drip() {
  const wounds = ink.querySelectorAll('.owed');
  if (performance.now() > bleeding || !wounds.length) { bleeding = 0; return; }
  const { x0, x1, bottom } = place(wounds[Math.floor(Math.random() * wounds.length)]);
  pane?.spill(Spill.drip, x0 + (x1 - x0) * Math.random(), 0, bottom - 5, 1.7);
  window.setTimeout(drip, 500 + Math.random() * 1100);
}

/** Where the selected text stands, a rectangle for each line of it. */
function selected() {
  const [from, to] = [input.selectionStart, input.selectionEnd];
  if (to - from < 2) return [];
  const range = document.createRange();
  let at = 0;
  const found: DOMRect[] = [];
  for (const [i, text] of input.value.split('\n').entries()) {
    const [a, b] = [Math.max(from - at, 0), Math.min(to - at, text.length)];
    at += text.length + 1;
    const row = ink.children[i];
    if (b <= a || !row) continue;
    const start = letter(row, a);
    const end = letter(row, b);
    if (!start || !end) continue;
    range.setStart(...start);
    range.setEnd(...end);
    found.push(...range.getClientRects());
  }
  return found;
}
function letter(row: Element, offset: number): [Text, number] | null {
  for (const part of row.querySelectorAll(':scope > span')) {
    const text = part.firstChild as Text | null;
    if (!text) continue;
    if (offset <= text.length) return [text, offset];
    offset -= text.length;
  }
  return null;
}

function toggle(row: number) {
  const texts = input.value.split('\n');
  const checked = lines[row].checked;
  const at = texts.slice(0, row).join('\n').length + (row ? 1 : 0) + texts[row].indexOf('[') + 1;
  const caret = input.selectionEnd;
  input.setRangeText(checked ? ' ' : 'x', at, at + 1);
  input.setSelectionRange(caret, caret);
  read();
  if (checked) return;
  const { x0, x1, y } = place(ink.children[row].querySelector('.words-of')!);
  pane?.spill(Spill.slash, x0, x1, y, 1);
}

export function startNote(e: Engine) {
  engine = e;
  read();
  input.hidden = false;
  root.classList.add('live');
  let cut: DOMRect[] = [];
  input.addEventListener('beforeinput', (event) => {
    cut = event.inputType.startsWith('delete') || event.inputType.startsWith('insert') ? selected() : [];
  });
  input.addEventListener('input', () => {
    const box = hero.getBoundingClientRect();
    for (const at of cut) pane?.spill(Spill.cut, at.left - box.left, at.right - box.left, at.top - box.top + at.height * 0.55, 1);
    cut = [];
    pane?.stroke(1);
    read();
  });
  root.querySelector('.paper')!.addEventListener('scroll', () => pane?.rewrite(), { passive: true });
  input.addEventListener('click', (event) => {
    if (input.selectionStart !== input.selectionEnd) return;
    const row = [...ink.children].findIndex((line) => {
      const at = line.querySelector('.box') && line.getBoundingClientRect();
      return at && event.clientX < at.left + 24 && event.clientY > at.top && event.clientY < at.bottom;
    });
    if (row >= 0) toggle(row);
  });
  input.addEventListener('keydown', (event) => {
    if (event.key === 'Enter' && (event.metaKey || event.ctrlKey)) {
      const row = input.value.slice(0, input.selectionStart).split('\n').length - 1;
      if (lines[row]?.kind === 't') toggle(row);
      event.preventDefault();
    }
  });
}

export function bleedInto(p: Pane | undefined) {
  pane = p;
  const owed = ink.querySelector('.owed');
  if (pane && owed) wound(owed);
}
