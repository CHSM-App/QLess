const { orderPages } = require('../../src/ai');

const t = { type: 'text' };
const first = [{ type: 'heading' }, t];
const middle = [t];
const last = [t, { type: 'signature' }];

test('scanned pages are put back in reading order whatever order they were picked in', () => {
  expect(orderPages([last, middle, first])).toEqual([first, middle, last]);
});

test('a single page with heading and signature stays first', () => {
  const only = [{ type: 'heading' }, t, { type: 'signature' }];
  expect(orderPages([middle, only])).toEqual([only, middle]);
});
