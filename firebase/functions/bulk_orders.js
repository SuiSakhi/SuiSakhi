const functions = require("firebase-functions");
const admin = require("firebase-admin");
const {createHash} = require("node:crypto");
if (!admin.apps.length) admin.initializeApp();
const db = admin.firestore();
const stamp = admin.firestore.FieldValue.serverTimestamp;
const fail = (code, message) => { throw new functions.https.HttpsError(code, message); };
const money = (n) => Math.round((n + Number.EPSILON) * 100) / 100;
const str = (v, max = 200) => String(v == null ? "" : v).trim().slice(0, max);

function normalizeQuote(raw) {
  if (!raw || typeof raw !== "object") fail("invalid-argument", "Enter quotation details.");
  const dressType = str(raw.dressType);
  const eventName = str(raw.eventName);
  const address = str(raw.address, 500);
  const placeOfSupply = str(raw.placeOfSupply);
  const buyerGstin = str(raw.buyerGstin, 15).toUpperCase();
  const sac = str(raw.sac, 8);
  const quantity = Number(raw.quantity);
  const unitPrice = Number(raw.unitPrice);
  const platformFee = Number(raw.platformFee);
  const gstPercent = Number(raw.gstPercent);
  const gstMode = str(raw.gstMode);
  if (!dressType || !eventName || !address || !placeOfSupply || !/^\d{4,8}$/.test(sac) ||
      !Number.isInteger(quantity) || quantity < 1 || quantity > 100000 ||
      [raw.unitPrice, raw.platformFee, raw.gstPercent].some(v => v == null || v === "") ||
      !Number.isFinite(unitPrice) || unitPrice < 0 || unitPrice > 10000000 ||
      !Number.isFinite(platformFee) || platformFee < 0 || platformFee > 10000000 ||
      !Number.isFinite(gstPercent) || gstPercent < 0 || gstPercent > 100 ||
      !["intra_state", "inter_state"].includes(gstMode) ||
      (buyerGstin && !/^[0-9A-Z]{15}$/.test(buyerGstin))) {
    fail("invalid-argument", "Check the dress, event, address, quantity, prices and GST details.");
  }
  const subtotal = money(quantity * money(unitPrice));
  const taxableAmount = money(subtotal + money(platformFee));
  const gstAmount = money(taxableAmount * gstPercent / 100);
  const cgst = gstMode === "intra_state" ? money(gstAmount / 2) : 0;
  const sgst = gstMode === "intra_state" ? money(gstAmount - cgst) : 0;
  const igst = gstMode === "inter_state" ? gstAmount : 0;
  return {dressType, eventName, address, placeOfSupply, buyerGstin, sac, quantity,
    unitPrice: money(unitPrice), platformFee: money(platformFee), gstPercent, gstMode,
    subtotal, taxableAmount, cgst, sgst, igst, gstAmount, total: money(taxableAmount + gstAmount),
    notes: str(raw.notes, 1200)};
}

async function requireAdmin(context) {
  if (!context.auth) fail("unauthenticated", "Sign in as an Admin.");
  const config = await db.doc("config/admin").get();
  const uids = config.get("adminUids");
  if (!Array.isArray(uids) || !uids.includes(context.auth.uid)) {
    fail("permission-denied", "Configured Admin access is required.");
  }
}

function ticketReference(data) {
  const id = str(data && data.ticketId, 128);
  if (!/^[A-Za-z0-9_-]{10,128}$/.test(id)) fail("invalid-argument", "Invalid bulk request reference.");
  return db.collection("support_tickets").doc(id);
}

function secureLink(value) {
  const link = str(value, 1500);
  if (!link) return "";
  let parsed;
  try { parsed = new URL(link); } catch (_) { fail("invalid-argument", "Enter a valid HTTPS link."); }
  if (parsed.protocol !== "https:" || !parsed.hostname || parsed.username || parsed.password) {
    fail("invalid-argument", "Enter a valid HTTPS link.");
  }
  return parsed.toString();
}

exports.updateSpecialOrderLinks = functions.https.onCall(async (data, context) => {
  await requireAdmin(context);
  const ref = ticketReference(data);
  const paymentUrl = secureLink(data.paymentUrl);
  const invoiceUrl = secureLink(data.invoiceUrl);
  await db.runTransaction(async tx => {
    const snap = await tx.get(ref);
    if (!snap.exists || !["bulk_order", "special_order", "dress_rental"].includes(snap.get("requestType"))) {
      fail("not-found", "Special order request not found.");
    }
    tx.update(ref, {specialPaymentUrl: paymentUrl, specialInvoiceUrl: invoiceUrl,
      specialLinksUpdatedAt: stamp(), specialLinksUpdatedByUid: context.auth.uid, updatedAt: stamp()});
  });
  return {ticketId: ref.id};
});

exports.createBulkOrderRequest = functions.https.onCall(async (data, context) => {
  if (!context.auth) fail("unauthenticated", "Sign in to request a quotation.");
  const requestId = str(data && data.requestId, 80);
  if (!/^[A-Za-z0-9_-]{16,80}$/.test(requestId)) fail("invalid-argument", "Invalid request ID.");
  const raw = data.details || {};
  const details = {};
  for (const key of ["packageType", "eventType", "eventDetails", "audience", "eventDate",
    "eventLocation", "consultationPreference", "addressId", "address", "notes"]) {
    details[key] = str(raw[key], key === "address" ? 500 : 400);
  }
  details.outfitCount = Number(raw.outfitCount);
  if (!details.eventType || !details.eventDetails || !details.address ||
      !details.eventLocation || !Number.isInteger(details.outfitCount) ||
      details.outfitCount < 1 || details.outfitCount > 100000) {
    fail("invalid-argument", "Complete the event, address and outfit quantity.");
  }
  const id = "BULK-" + createHash("sha256").update(context.auth.uid + ":" + requestId)
      .digest("hex").slice(0, 24).toUpperCase();
  const ref = db.collection("support_tickets").doc(id);
  await db.runTransaction(async tx => {
    const snap = await tx.get(ref);
    if (snap.exists) {
      if (snap.get("customerUid") !== context.auth.uid) fail("permission-denied", "Request reference unavailable.");
      return;
    }
    tx.create(ref, {
      customerUid: context.auth.uid, customerName: str(data.customerName, 100) || "Customer",
      category: "Other", subject: `Bulk order request · ${details.eventType}`.slice(0, 100),
      message: `Bulk quotation request · ${details.eventType}\n${details.eventDetails}\n${details.address}`,
      requestType: "bulk_order", requestDetails: details, bulkStage: "requested",
      linkedOrderId: null, linkedOrderType: null, assignedTeam: "customer_support",
      status: "Open", source: "customer_helpdesk", languageCode: "en",
      createdAt: stamp(), updatedAt: stamp(),
    });
  });
  return {ticketId: id};
});

exports.manageBulkQuotation = functions.https.onCall(async (data, context) => {
  await requireAdmin(context);
  const ref = ticketReference(data);
  const action = str(data.action);
  if (!["share", "prepare", "deliver", "invoice", "request_payment"].includes(action)) fail("invalid-argument", "Invalid action.");
  const quote = action === "share" ? normalizeQuote(data.quote) : null;
  const paymentUrl = action === "request_payment" ? secureLink(data.paymentUrl) : "";
  const paymentMessage = action === "request_payment" ? str(data.paymentMessage, 1000) : "";
  const estimatedDate = str(data.estimatedDate, 10);
  if (action === "prepare" && (!/^\d{4}-\d{2}-\d{2}$/.test(estimatedDate) ||
      !Number.isFinite(Date.parse(estimatedDate)) ||
      new Date(estimatedDate).toISOString().slice(0, 10) !== estimatedDate)) {
    fail("invalid-argument", "Enter a valid estimated delivery date.");
  }
  await db.runTransaction(async tx => {
    const snap = await tx.get(ref);
    if (!snap.exists || !["bulk_order", "special_order", "dress_rental"].includes(snap.get("requestType"))) fail("not-found", "Special order request not found.");
    const ticket = snap.data();
    const stage = ticket.bulkStage || "requested";
    const update = {updatedAt: stamp(), bulkUpdatedByUid: context.auth.uid};
    if (action === "share") {
      if (!["requested", "quote_sent"].includes(stage)) fail("failed-precondition", "An accepted quotation cannot be edited.");
      update.bulkQuote = quote;
      update.bulkQuoteRevision = (Number(ticket.bulkQuoteRevision) || 0) + 1;
      update.bulkStage = "quote_sent";
      update.bulkQuoteSharedAt = stamp();
      update.status = "Waiting Customer";
    } else if (action === "prepare") {
      if (stage !== "accepted") fail("failed-precondition", "The customer must accept the quotation first.");
      update.bulkStage = "preparing";
      update.bulkEstimatedDate = estimatedDate;
      update.status = "In Progress";
    } else if (action === "deliver") {
      if (stage !== "preparing") fail("failed-precondition", "Start preparation first.");
      update.bulkStage = "delivered";
      update.bulkDeliveredAt = stamp();
    } else if (action === "request_payment") {
      if (stage !== "invoiced") fail("failed-precondition", "Issue the final invoice before requesting payment.");
      update.specialPaymentUrl = paymentUrl;
      update.specialPaymentMessage = paymentMessage || (paymentUrl
        ? "Please use the payment link to pay your invoice."
        : "Please contact SuiSakhi support to arrange payment.");
      update.specialPaymentRequestedAt = stamp();
      update.specialPaymentRequestedByUid = context.auth.uid;
    } else {
      if (stage === "invoiced") return;
      if (stage !== "delivered" || !ticket.bulkQuote) fail("failed-precondition", "Deliver the order before issuing the invoice.");
      const counterRef = db.doc("config/bulkInvoiceSequence");
      const counter = await tx.get(counterRef);
      const sequence = (Number(counter.get("nextNumber")) || 0) + 1;
      tx.set(counterRef, {nextNumber: sequence}, {merge: true});
      update.bulkInvoice = {
        invoiceNumber: `SS-${ticket.requestType === "dress_rental" ? "RENTAL" : ticket.requestType === "special_order" ? "SPECIAL" : "BULK"}-${String(sequence).padStart(6, "0")}`,
        issuedAt: admin.firestore.Timestamp.now(),
        supplierName: "Mumma's Nest Pvt Ltd.",
        supplierAddress: "BLUE RIDGE, UNIT A, TOWER 7, HINJEWADI PHASE-1, PUNE - 411057",
        supplierGstin: "27AASCM3413E1ZH",
        quote: ticket.bulkQuote,
      };
      update.bulkStage = "invoiced";
      update.status = "Resolved";
    }
    tx.update(ref, update);
  });
  return {ticketId: ref.id};
});

exports.respondToBulkQuotation = functions.https.onCall(async (data, context) => {
  if (!context.auth) fail("unauthenticated", "Sign in to accept the quotation.");
  const ref = ticketReference(data);
  await db.runTransaction(async tx => {
    const snap = await tx.get(ref);
    if (!snap.exists || !["bulk_order", "special_order", "dress_rental"].includes(snap.get("requestType"))) fail("not-found", "Special order request not found.");
    const ticket = snap.data();
    if (ticket.customerUid !== context.auth.uid) fail("permission-denied", "This is not your request.");
    if (ticket.bulkStage === "accepted" && ticket.bulkQuoteRevision === data.revision) return;
    if (ticket.bulkStage !== "quote_sent" || ticket.bulkQuoteRevision !== data.revision) {
      fail("failed-precondition", "The quotation changed. Refresh and review it again.");
    }
    tx.update(ref, {bulkStage: "accepted", bulkAcceptedAt: stamp(), status: "In Progress", updatedAt: stamp()});
  });
  return {ticketId: ref.id};
});

module.exports.normalizeQuote = normalizeQuote;
