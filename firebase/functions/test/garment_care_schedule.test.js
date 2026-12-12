const test = require("node:test");
const assert = require("node:assert/strict");

const {
  normalizeWorkingDays,
  isWithinWorkingHours,
  coversPickupWindow,
} = require("../garment_care_schedule");

test("legacy schedules without weekdays continue to mean every day", () => {
  assert.equal(normalizeWorkingDays(undefined).length, 7);
  assert.equal(normalizeWorkingDays([]).length, 7);
});

test("partner is online only on selected weekdays and inside the time window", () => {
  const settings = {
    availableForOrders: true,
    workingDays: ["monday", "wednesday"],
    openAt: "09:00",
    closeAt: "17:00",
    timezone: "Asia/Kolkata",
  };

  assert.equal(isWithinWorkingHours(settings, new Date("2026-12-07T05:00:00Z")), true); // Monday 10:30 IST
  assert.equal(isWithinWorkingHours(settings, new Date("2026-12-08T05:00:00Z")), false); // Tuesday
  assert.equal(isWithinWorkingHours(settings, new Date("2026-12-07T12:00:00Z")), false); // After close
  assert.equal(isWithinWorkingHours({...settings, availableForOrders: false}, new Date("2026-12-07T05:00:00Z")), false);
});

test("pickup assignment checks both selected working day and full pickup window", () => {
  const settings = {
    workingDays: ["monday", "friday"],
    openAt: "09:00",
    closeAt: "20:00",
    timezone: "Asia/Kolkata",
  };
  const monday = {toDate: () => new Date("2026-12-07T04:00:00Z")};
  const tuesday = {toDate: () => new Date("2026-12-08T04:00:00Z")};

  assert.equal(coversPickupWindow(settings, "9:00 AM–1:00 PM", monday), true);
  assert.equal(coversPickupWindow(settings, "9:00 AM–1:00 PM", tuesday), false);
  assert.equal(coversPickupWindow({...settings, closeAt: "12:00"}, "9:00 AM–1:00 PM", monday), false);
});

test("weekday restrictions still apply when a legacy partner has no hours saved", () => {
  const monday = {toDate: () => new Date("2026-12-07T04:00:00Z")};
  const tuesday = {toDate: () => new Date("2026-12-08T04:00:00Z")};

  assert.equal(coversPickupWindow({workingDays: ["monday"]}, "9:00 AM–1:00 PM", monday), true);
  assert.equal(coversPickupWindow({workingDays: ["monday"]}, "9:00 AM–1:00 PM", tuesday), false);
});
