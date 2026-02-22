import test from 'node:test';
import assert from 'node:assert/strict';

import { aggregateMonthlySnapshotV1 } from './snapshotV1.js';

function parse(jsonText) {
  return JSON.parse(jsonText);
}

test('deterministic output regardless of input category order', () => {
  const inputA = {
    month: '2026-01',
    currency: 'USD',
    generated_at: '2026-02-01T00:00:00Z',
    categories: [
      { id: 2, name: 'Groceries', kind: 'expense' },
      { id: 1, name: 'Salary', kind: 'income' }
    ],
    transactions: [
      { occurred_on: '2026-01-05', amount_cents: 10000, category_id: 1 },
      { occurred_on: '2026-01-06', amount_cents: 2500, category_id: 2 }
    ]
  };
  const inputB = {
    ...inputA,
    categories: [...inputA.categories].reverse()
  };

  const out1 = aggregateMonthlySnapshotV1(inputA);
  const out2 = aggregateMonthlySnapshotV1(inputB);

  assert.equal(out1, out2);

  const s = parse(out1);
  assert.equal(s.version, 1);
  assert.equal(s.month, '2026-01');
  assert.equal(s.totals.income_cents, 10000);
  assert.equal(s.totals.expense_cents, 2500);
  assert.equal(s.totals.net_cents, 7500);
  assert.equal(s.insights.savings_rate.value, 0.75);
});

test('month boundaries are respected (transactions outside month ignored)', () => {
  const out = aggregateMonthlySnapshotV1({
    month: '2026-01',
    currency: 'USD',
    generated_at: '2026-02-01T00:00:00Z',
    categories: [
      { id: 1, name: 'Salary', kind: 'income' },
      { id: 2, name: 'Groceries', kind: 'expense' }
    ],
    transactions: [
      { occurred_on: '2025-12-31', amount_cents: 9999, category_id: 1 },
      { occurred_on: '2026-01-01', amount_cents: 10000, category_id: 1 },
      { occurred_on: '2026-02-01', amount_cents: 8888, category_id: 2 }
    ]
  });
  const s = parse(out);
  assert.equal(s.meta.transaction_count, 1);
  assert.equal(s.totals.income_cents, 10000);
  assert.equal(s.totals.expense_cents, 0);
});

test('fails loudly when percentage is not finitely representable (1/3)', () => {
  assert.throws(() => {
    aggregateMonthlySnapshotV1({
      month: '2026-01',
      currency: 'USD',
      generated_at: '2026-02-01T00:00:00Z',
      categories: [
        { id: 1, name: 'IncomeA', kind: 'income' },
        { id: 2, name: 'IncomeB', kind: 'income' },
        { id: 3, name: 'Expense', kind: 'expense' }
      ],
      transactions: [
        { occurred_on: '2026-01-10', amount_cents: 1, category_id: 1 },
        { occurred_on: '2026-01-10', amount_cents: 2, category_id: 2 }
      ]
    });
  }, /not finitely representable/);
});

test('fails loudly when net would be negative (expense > income)', () => {
  assert.throws(() => {
    aggregateMonthlySnapshotV1({
      month: '2026-01',
      currency: 'USD',
      generated_at: '2026-02-01T00:00:00Z',
      categories: [
        { id: 1, name: 'Salary', kind: 'income' },
        { id: 2, name: 'Groceries', kind: 'expense' }
      ],
      transactions: [
        { occurred_on: '2026-01-05', amount_cents: 100, category_id: 1 },
        { occurred_on: '2026-01-06', amount_cents: 200, category_id: 2 }
      ]
    });
  }, /net_cents would be negative/);
});

