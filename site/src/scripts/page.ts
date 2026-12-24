// Native anchors handle focus, deep links and history. Only the highlight follows scroll.
const header = document.querySelector<HTMLElement>('.tour-header')!;
const links = [...header.querySelectorAll('a')];
const screens = [...document.querySelectorAll<HTMLElement>('.screen')];
let current = -1;
let scheduled = false;
function highlight() {
  scheduled = false;
  const top = header.offsetHeight;
  const line = top + Math.min(innerHeight - top, screens[0].offsetHeight) / 2;
  const index = screens.findLastIndex(screen => screen.getBoundingClientRect().top <= line);
  const next = Math.max(0, index);
  if (next === current) return;
  links[current]?.removeAttribute('aria-current');
  links[next].setAttribute('aria-current', 'location');
  header.style.setProperty('--progress', String((next + 1) / screens.length));
  current = next;
}
function scheduleHighlight() {
  if (scheduled) return;
  scheduled = true;
  requestAnimationFrame(highlight);
}
addEventListener('scroll', scheduleHighlight, { passive: true });
addEventListener('resize', scheduleHighlight);
highlight();

// The sample contains the Markdown inputs only. Margin supplies the results.
const sample = document.querySelector<HTMLElement>('.sample')!;
const note = sample.querySelector('textarea')!;
const copyStatus = sample.querySelector('[role=status]')!;
const copyNote = sample.querySelector('button')!;
copyNote.hidden = false;
copyNote.addEventListener('click', async () => {
  try {
    await navigator.clipboard.writeText(note.value);
    copyStatus.textContent = 'Copied. Paste into a new note.';
    note.hidden = true;
  } catch {
    copyStatus.textContent = 'Select and copy the Markdown below.';
    note.hidden = false;
    note.focus();
    note.select();
  }
});
