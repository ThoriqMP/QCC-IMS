import { describe, expect, it } from 'vitest';
import { canonicalJsonStringify, computeRequestHash } from '../src/lib/crypto.js';

describe('canonicalJsonStringify & computeRequestHash', () => {
  it('menghasilkan hash SHA-256 identik walau urutan key JSON berbeda', () => {
    const a = { qty_jadi: 180, qty_ng: 6, qty_sisa: 5, nested: { b: 2, a: 1 } };
    const b = { nested: { a: 1, b: 2 }, qty_sisa: 5, qty_ng: 6, qty_jadi: 180 };
    expect(canonicalJsonStringify(a)).toBe(canonicalJsonStringify(b));
    expect(computeRequestHash(a)).toBe(computeRequestHash(b));
  });

  it('menghasilkan hash berbeda bila nilai payload berbeda', () => {
    const h1 = computeRequestHash({ qty_kirim: 100 });
    const h2 = computeRequestHash({ qty_kirim: 101 });
    expect(h1).not.toBe(h2);
  });
});
