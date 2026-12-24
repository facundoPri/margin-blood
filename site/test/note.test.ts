// Every answer printed on the page is the engine's.
import assert from 'node:assert/strict';
import { readFileSync } from 'node:fs';
import { test } from 'node:test';
import { examples, lines, note } from '../src/note.ts';
import { startEngine } from '../src/scripts/engine.ts';

const wasm = readFileSync(new URL('../src/margin.wasm', import.meta.url));
const engine = startEngine((await WebAssembly.instantiate(wasm, {})).instance);

test('the note in the first screen', () => {
  const read = engine.read(note)!;
  assert.deepEqual(read.map((line) => line.answer?.text), lines.map((line) => line.answer));
  assert.deepEqual(read.map((line) => line.kind), lines.map((line) => line.kind));
  assert.deepEqual(read.map((line) => line.checked), lines.map((line) => line.checked ?? false));
});

for (const { title, lines } of examples) {
  test(title, () => {
    const read = engine.read(lines.map(([line]) => line).join('\n'))!;
    assert.deepEqual(read.map((line) => line.answer?.text), lines.map(([, answer]) => answer));
  });
}
