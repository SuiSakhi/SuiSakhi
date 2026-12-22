const test = require("node:test");
const assert = require("node:assert/strict");
const {normalizeQuote, manageBulkQuotation, respondToBulkQuotation} = require("../bulk_orders");

const quote = {
  dressType: "Blouse", eventName: "Wedding", address: "Pune", placeOfSupply: "Maharashtra",
  sac: "9988", quantity: 10, unitPrice: 500, platformFee: 100, gstPercent: 5, gstMode: "intra_state",
};

test("bulk quote calculates tax and totals on the server", () => {
  const result = normalizeQuote(quote);
  assert.equal(result.subtotal, 5000);
  assert.equal(result.cgst, 127.5);
  assert.equal(result.sgst, 127.5);
  assert.equal(result.total, 5355);
  const interstate = normalizeQuote({...quote, gstMode: "inter_state"});
  assert.equal(interstate.igst, 255);
  assert.equal(interstate.cgst, 0);
});

test("incomplete, negative and invalid quotes are rejected", () => {
  for (const change of [{unitPrice: null}, {platformFee: -1}, {gstPercent: 101},
    {quantity: 0}, {quantity: 1.5}, {sac: ""}, {gstMode: "unknown"}, {buyerGstin: "bad"}]) {
    assert.throws(() => normalizeQuote({...quote, ...change}), {code: "invalid-argument"});
  }
});

test("quotation actions require authentication", async () => {
  await assert.rejects(manageBulkQuotation.run({}, {}), {code: "unauthenticated"});
  await assert.rejects(respondToBulkQuotation.run({}, {}), {code: "unauthenticated"});
});
