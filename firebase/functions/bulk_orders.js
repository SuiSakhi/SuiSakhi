const functions = require("firebase-functions");
const admin = require("firebase-admin");
const {createHash, randomUUID} = require("node:crypto");
const {requireHelpdesk} = require("./helpdesk");
const {getDefaultStorageBucket} = require("./storage_bucket");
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

// Quotations may be shared as a photo, partial details, or both. Final
// invoices still use normalizeQuote for the complete billing calculation.
function normalizeQuotationDraft(raw) {
  if (!raw || typeof raw !== "object" || Array.isArray(raw)) fail("invalid-argument", "Enter quotation details.");
  const draft = {};
  for (const key of ["dressType", "eventName", "address", "placeOfSupply", "buyerGstin", "sac", "notes", "gstMode", "photoPath"]) {
    draft[key] = str(raw[key], key === "notes" ? 1200 : key === "address" ? 500 : 200);
  }
  draft.buyerGstin = draft.buyerGstin.toUpperCase();
  for (const key of ["quantity", "unitPrice", "platformFee", "gstPercent"]) {
    const value = raw[key];
    draft[key] = value == null || value === "" ? null : Number(value);
  }
  const {quantity, unitPrice, platformFee, gstPercent} = draft;
  if ((quantity != null && (!Number.isInteger(quantity) || quantity < 1 || quantity > 100000)) ||
      [unitPrice, platformFee].some(n => n != null && (!Number.isFinite(n) || n < 0 || n > 10000000)) ||
      (gstPercent != null && (!Number.isFinite(gstPercent) || gstPercent < 0 || gstPercent > 100)) ||
      (draft.sac && !/^\d{4,8}$/.test(draft.sac)) ||
      (draft.buyerGstin && !/^[0-9A-Z]{15}$/.test(draft.buyerGstin)) ||
      (draft.gstMode && !["intra_state", "inter_state"].includes(draft.gstMode))) {
    fail("invalid-argument", "Check the values you entered for the quotation.");
  }
  if (!Object.entries(draft).some(([key, value]) => value !== "" && value != null &&
      !["gstMode"].includes(key))) {
    fail("invalid-argument", "Add quotation details, a note, or a photo.");
  }
  draft.subtotal = quantity != null && unitPrice != null ? money(quantity * unitPrice) : null;
  draft.taxableAmount = draft.subtotal != null ? money(draft.subtotal + (platformFee || 0)) : null;
  draft.gstAmount = draft.taxableAmount != null && gstPercent != null ? money(draft.taxableAmount * gstPercent / 100) : null;
  draft.cgst = draft.gstAmount != null && draft.gstMode === "intra_state" ? money(draft.gstAmount / 2) : null;
  draft.sgst = draft.cgst != null ? money(draft.gstAmount - draft.cgst) : null;
  draft.igst = draft.gstAmount != null && draft.gstMode === "inter_state" ? draft.gstAmount : null;
  draft.total = draft.gstAmount != null && draft.gstMode ? money(draft.taxableAmount + draft.gstAmount) : null;
  return draft;
}

function quotationPhotoType(bytes) {
  if (bytes.length >= 3 && bytes[0] === 0xff && bytes[1] === 0xd8 && bytes[2] === 0xff) return ["jpg", "image/jpeg"];
  if (bytes.length >= 8 && bytes.subarray(0, 8).equals(Buffer.from([137,80,78,71,13,10,26,10]))) return ["png", "image/png"];
  if (bytes.length >= 12 && bytes.toString("ascii", 0, 4) === "RIFF" &&
      bytes.toString("ascii", 8, 12) === "WEBP") return ["webp", "image/webp"];
  fail("invalid-argument", "Choose a JPEG, PNG or WebP quotation photo.");
}

exports.uploadSpecialQuotationPhoto = functions.https.onCall(async (data, context) => {
  const actor = await requireHelpdesk(context);
  const ref = ticketReference(data);
  const ticket = await ref.get();
  if (!ticket.exists || !["bulk_order", "special_order", "dress_rental"].includes(ticket.get("requestType"))) {
    fail("not-found", "Special order request not found.");
  }
  if (!["requested", "quote_sent"].includes(ticket.get("bulkStage") || "requested")) {
    fail("failed-precondition", "The quotation has already been accepted.");
  }
  const encoded = typeof data.photoBase64 === "string" ? data.photoBase64 : "";
  if (!encoded || encoded.length > 5592408 || !/^[A-Za-z0-9+/]+={0,2}$/.test(encoded)) {
    fail("invalid-argument", "Choose a quotation photo up to 4 MB.");
  }
  const bytes = Buffer.from(encoded, "base64");
  if (!bytes.length || bytes.length > 4 * 1024 * 1024) fail("invalid-argument", "Choose a quotation photo up to 4 MB.");
  const [extension, contentType] = quotationPhotoType(bytes);
  const path = `special_order_quotation_photos/${ref.id}/${randomUUID()}.${extension}`;
  await getDefaultStorageBucket().file(path).save(bytes, {
    resumable: false, metadata: {contentType, metadata: {ticketId: ref.id, uploadedByUid: actor.uid}},
  });
  return {photoPath: path};
});

exports.getSpecialQuotationPhoto = functions.https.onCall(async (data, context) => {
  if (!context.auth) fail("unauthenticated", "Sign in to view this quotation.");
  const ref = ticketReference(data);
  const ticket = await ref.get();
  if (!ticket.exists || !["bulk_order", "special_order", "dress_rental"].includes(ticket.get("requestType"))) {
    fail("not-found", "Special order request not found.");
  }
  if (ticket.get("customerUid") !== context.auth.uid) await requireHelpdesk(context);
  const path = str(ticket.get("bulkQuote.photoPath"), 200);
  if (!path || !path.startsWith(`special_order_quotation_photos/${ref.id}/`)) {
    fail("not-found", "No quotation photo is attached.");
  }
  const file = getDefaultStorageBucket().file(path);
  const [[bytes], [metadata]] = await Promise.all([file.download(), file.getMetadata()]);
  return {photoBase64: bytes.toString("base64"), contentType: metadata.contentType};
});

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
  await requireHelpdesk(context);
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
  await requireHelpdesk(context);
  const ref = ticketReference(data);
  const action = str(data.action);
  if (!["share", "prepare", "deliver", "invoice", "request_payment"].includes(action)) fail("invalid-argument", "Invalid action.");
  const quote = action === "share" ? normalizeQuotationDraft(data.quote) : null;
  if (quote && quote.photoPath) {
    if (!quote.photoPath.startsWith(`special_order_quotation_photos/${ref.id}/`) ||
        !/^[a-f0-9-]{36}\.(jpg|png|webp)$/.test(quote.photoPath.split("/").pop())) {
      fail("invalid-argument", "Invalid quotation photo.");
    }
    const [metadata] = await getDefaultStorageBucket().file(quote.photoPath).getMetadata();
    if (!metadata.metadata || metadata.metadata.ticketId !== ref.id) fail("invalid-argument", "Invalid quotation photo.");
  }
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
      const finalQuote = normalizeQuote(data.invoiceQuote || ticket.bulkQuote);
      update.bulkInvoice = {
        invoiceNumber: `SS-${ticket.requestType === "dress_rental" ? "RENTAL" : ticket.requestType === "special_order" ? "SPECIAL" : "BULK"}-${String(sequence).padStart(6, "0")}`,
        issuedAt: admin.firestore.Timestamp.now(),
        supplierName: "Mumma's Nest Pvt Ltd.",
        supplierAddress: "BLUE RIDGE, UNIT A, TOWER 7, HINJEWADI PHASE-1, PUNE - 411057",
        supplierGstin: "27AASCM3413E1ZH",
        quote: finalQuote,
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
module.exports.normalizeQuotationDraft = normalizeQuotationDraft;
module.exports.quotationPhotoType = quotationPhotoType;
