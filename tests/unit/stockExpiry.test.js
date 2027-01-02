const { expiryText, lowText } = require('../../src/routes/doctor/insert/stockExpiry');

describe('expiryText', () => {
  test('groups the newly reached tiers, names the first three', () => {
    const rows = [
      { medicine_name: 'Dolo', tier: -1 }, { medicine_name: 'Dolo', tier: -1 },
      { medicine_name: 'Azee', tier: 0 }, { medicine_name: 'Crocin', tier: 30 },
      { medicine_name: 'Zinc', tier: 30 },
    ];
    expect(expiryText(rows)).toEqual({
      title: 'Medicine expiry',
      body: '1 expired · 1 expiring today · 2 expiring within 30 days: Dolo, Azee, Crocin and 1 more',
    });
  });

  test('one tier only', () => {
    expect(expiryText([{ medicine_name: 'Dolo', tier: 7 }]).body).toBe('1 expiring within 7 days: Dolo');
  });
});

describe('lowText', () => {
  test('one medicine', () => {
    expect(lowText([{ medicine_name: 'Dolo' }]).body).toBe('1 medicine running low: Dolo');
  });
  test('many: first three then "and N more"', () => {
    const rows = ['A', 'B', 'C', 'D', 'E'].map((n) => ({ medicine_name: n }));
    expect(lowText(rows)).toEqual({ title: 'Low stock', body: '5 medicines running low: A, B, C and 2 more' });
  });
});
