const DAY_NAMES = Object.freeze([
  "sunday",
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
]);

const ISO_DAY_NAMES = Object.freeze([
  "monday",
  "tuesday",
  "wednesday",
  "thursday",
  "friday",
  "saturday",
  "sunday",
]);

function parseClock(value) {
  const match = /^(?:[01]\d|2[0-3]):[0-5]\d$/.exec(String(value || ""));
  if (!match) return null;
  const [hour, minute] = value.split(":").map(Number);
  return hour * 60 + minute;
}

function normalizeWorkingDays(value) {
  if (!Array.isArray(value) || value.length === 0) return [...ISO_DAY_NAMES];
  const allowed = new Set(ISO_DAY_NAMES);
  const days = [...new Set(value.map((day) => String(day || "").trim().toLowerCase()))]
    .filter((day) => allowed.has(day));
  return ISO_DAY_NAMES.filter((day) => days.includes(day));
}

function weekdayInZone(date, timeZone) {
  const label = new Intl.DateTimeFormat("en-US", {
    timeZone,
    weekday: "long",
  }).format(date).toLowerCase();
  return ISO_DAY_NAMES.includes(label) ? label : null;
}

function isWithinWorkingHours(settings, now = new Date()) {
  if (settings && settings.availableForOrders === false) return false;
  const open = parseClock(settings && (settings.openAt || "09:00"));
  const close = parseClock(settings && (settings.closeAt || "20:00"));
  if (open === null || close === null || close <= open) return false;
  const timeZone = String(settings && settings.timezone || "Asia/Kolkata");
  try {
    const parts = Object.fromEntries(new Intl.DateTimeFormat("en-GB", {
      timeZone,
      hour: "2-digit",
      minute: "2-digit",
      hourCycle: "h23",
    }).formatToParts(now).map((part) => [part.type, part.value]));
    const current = Number(parts.hour) * 60 + Number(parts.minute);
    const day = weekdayInZone(now, timeZone);
    return day !== null && normalizeWorkingDays(settings && settings.workingDays).includes(day) &&
      current >= open && current < close;
  } catch (_) {
    return false;
  }
}

function coversPickupWindow(settings, slot, preferredPickupAt) {
  const date = preferredPickupAt && typeof preferredPickupAt.toDate === "function"
    ? preferredPickupAt.toDate()
    : preferredPickupAt instanceof Date ? preferredPickupAt : null;
  if (date) {
    const day = weekdayInZone(date, String(settings && settings.timezone || "Asia/Kolkata"));
    if (day === null || !normalizeWorkingDays(settings && settings.workingDays).includes(day)) {
      return false;
    }
  }
  const open = parseClock(settings && settings.openAt);
  const close = parseClock(settings && settings.closeAt);
  if (open === null || close === null) return true;
  const range = slot === "9:00 AM–1:00 PM" ? [540, 780]
    : slot === "4:00 PM–8:00 PM" ? [960, 1200] : null;
  return !!range && open <= range[0] && close >= range[1];
}

module.exports = {
  DAY_NAMES,
  ISO_DAY_NAMES,
  normalizeWorkingDays,
  isWithinWorkingHours,
  coversPickupWindow,
};
