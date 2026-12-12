const test = require("node:test");
const assert = require("node:assert/strict");

const {mergeSnapshotDocs, snapshotDocs} = require("../helpdesk_order_events");

test("helpdesk event merge safely accepts missing query snapshots", () => {
  assert.deepEqual(mergeSnapshotDocs(undefined, {docs: null}, {docs: []}), []);
});

test("helpdesk event merge returns a document list and deduplicates events", () => {
  const original = {id: "event-1", data: () => ({type: "created"})};
  const newer = {id: "event-1", data: () => ({type: "updated"})};
  const second = {id: "event-2", data: () => ({type: "paid"})};

  const events = mergeSnapshotDocs(
    {docs: [original, second]},
    {docs: [newer]},
  );

  assert.deepEqual(snapshotDocs({docs: events}), [newer, second]);
  assert.deepEqual(events.map((event) => event.data().type), ["updated", "paid"]);
});
