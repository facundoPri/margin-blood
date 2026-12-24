/** The note in the first screen, and what the engine answers. */
export const lines: { kind: string; marker?: string; text: string; checked?: boolean; answer?: string }[] = [
  { kind: 'h', marker: '# ', text: 'Blood moon hike' },
  { kind: 't', marker: '- [x] ', text: 'Charge headlamps', checked: true },
  { kind: 't', marker: '- [ ] ', text: 'Pack coffee for two' },
  { kind: 'p', text: '12 km in miles', answer: '7.46 mi' },
  { kind: 'p', text: 'budget = $180', answer: '$180.00' },
  { kind: 'p', text: 'cabin = 2 * $105', answer: '$210.00' },
  { kind: 'p', text: 'budget - cabin', answer: '-$30.00' },
];
export const note = lines.map(({ marker = '', text }) => marker + text).join('\n');

/** The guide. */
export const examples = [
  {
    title: 'Plan the route',
    hint: 'Use “in” to convert units. Divide distance by time to get your average speed.',
    lines: [
      ['8 km in miles', '4.97 mi'],
      ['8 km / 2 h', '4 km/h'],
      ['1 h 30 min in minutes', '90 min'],
    ],
  },
  {
    title: 'Split a cabin four ways',
    hint: 'Name the price, add a 10% fee, then use “prev” for the last result.',
    lines: [
      ['cabin = $120', '$120.00'],
      ['cabin + 10%', '$132.00'],
      ['prev / 4', '$33.00'],
    ],
  },
  {
    title: 'Total the receipts',
    hint: 'Use “sum” to add the results since the last blank line or heading.',
    lines: [
      ['Fuel: $32', '$32.00'],
      ['Food: $48', '$48.00'],
      ['Total: sum', '$80.00'],
    ],
  },
];
