V1.1 | Approved business baseline and Codex gap-analysis pack

Purpose: preserve the working customer, partner, admin and helpdesk flows. User reports 31/31 baseline tests passed; this is not independent code verification. New V1.1 controls require separate validation.

# Scope and non-negotiable controls

One master order, independent tasks and partner profiles, one authoritative backend, complete custody and audit history. Preserve current order QR, Order DNA, identifiers, UI, pricing, GST logic and unrelated modules. Do not regenerate existing identifiers or create duplicate tasks.

One authenticated identity may have independent Tailor, Measurement and Delivery profiles. Each has separate approval, availability and earnings. Only eligible ON profiles receive new requests; accepted work survives OFF. Admin priority determines sequential tailor assignment. Tailor assigns measurement and delivery; authorized admin/helpdesk may intervene with audit.

Customer sees SuiSakhi role labels and secure masked communication, subject to required identity and visitor verification. Authorized admin/helpdesk sees actual names, contacts, profile IDs and operational addresses. Never expose raw numbers through client payloads or QR.

Approved cancellation: before pickup, full refund; after pickup before cutting/stitching, actual approved charges and remaining refund plus material return; after start, normal cancellation and alterations disabled, support remedies preserved.

Codex must first map existing implementation and report gaps, not rebuild it. No deploy, push, merge, destructive migration or production data changes without explicit approval.

# 1. Order placement and quotation

```mermaid
flowchart TD
    A["Customer submits order"]
    B["Next eligible ON tailor by admin priority"]
    C["Tailor accepts?"]
    D["Confirm date and quotation"]
    E["Customer approves and pays 50% advance"]
    F["Backend verifies payment"]
    G["Order confirmed"]
    H["Admin exception if list exhausted"]
    A --> B
    B --> C
    C -->|Decline / timeout| B
    B -->|None eligible| H
    C -->|Yes| D
    D --> E
    E --> F
    F -->|Verified| G
    F -->|Failure / retry| E
```

One active tailor offer at a time; invalidate expired offers. Customer can request quotation revision or cancel free before pickup. Notify customer of submission, acceptance, quotation/revision and payment outcome. Preserve existing QR and DNA generation timing.

# 2. Measurement and material pickup assignment

```mermaid
flowchart TD
    A["Confirmed order"]
    B["Tailor assigns ON measurement partner"]
    C["Partner accepts?"]
    D["Both profiles approved and ON?"]
    E["Partner accepts optional pickup?"]
    F["Combined visit: two canonical tasks"]
    G["Measurement only"]
    H["Separate ON delivery partner accepts pickup"]
    I["Schedule visit(s) and notify customer"]
    A --> B
    B --> C
    C -->|Decline / timeout| B
    C -->|Yes| D
    D -->|Yes| E
    D -->|No| G
    E -->|Yes| F
    E -->|No| G
    G --> H
    F --> I
    H --> I
```

Combined pickup belongs to Delivery profile but is visible and actionable in Measurement dashboard without switching. Both views reference the same task ID; no duplicate earnings. If separate pickup is declined or expires, reassign or escalate.

# 3. Measurement, collection and custody

```mermaid
flowchart TD
    A["Appointment and visitor verification"]
    B["Consent and measurement submission"]
    C["Fabric photos, count and condition"]
    D["Tailor verifies measurements"]
    E["Customer handover and transport"]
    F["Tailor confirms receipt and condition"]
    G["Both prerequisites verified?"]
    H["Resolve discrepancies"]
    I["Ready for stitching"]
    A --> B
    A --> C
    B --> D
    C --> E
    E --> F
    D --> G
    F --> G
    G -->|No| H
    H --> G
    G -->|Yes| I
```

Historical measurements/reference garments remain reference inputs. Preserve home-visit consent and safety checks. Record custodian, evidence, time and handover acknowledgement. Notify customer of appointments, collection, receipt and exceptions.

# 4. Text and voice instructions / design freeze

```mermaid
flowchart TD
    A["Customer sends order-linked text or voice note"]
    B["Backend checks pre-stitching eligibility"]
    C["Save version and notify tailor"]
    D["Tailor reviews and acknowledges"]
    E["Price or date affected?"]
    F["Customer approves revised quotation/date"]
    G["Latest accepted instructions ready"]
    H["Start cutting/stitching: freeze instructions"]
    J["Reject modification; route support requests"]
    A --> B
    B -->|Eligible| C
    B -->|Started| J
    C --> D
    D --> E
    E -->|Yes| F
    E -->|No| G
    F -->|Approved| G
    G -->|All gates met| H
```

Permit notes from order placement until irreversible cutting/stitching. Retain versions, author, timestamp, acknowledgement and secure voice reference. Do not silently overwrite accepted design. Pending material changes block start until resolved; rejected changes require customer notification. Atomically freeze instruction revision and start state; late/offline uploads cannot bypass. After start, support complaints remain available.

# 5. Stitching, quality and balance

```mermaid
flowchart TD
    A["Ready for stitching"]
    B["Check advance, custody, measurements, instructions and holds"]
    C["Atomic start and cancellation lock"]
    D["Cutting / stitching"]
    E["Quality check passed?"]
    F["Rework"]
    G["Request balance"]
    H["Backend verifies balance"]
    I["Ready for dispatch"]
    A --> B
    B -->|All gates met| C
    C --> D
    D --> E
    E -->|No| F
    F --> E
    E -->|Yes| G
    G --> H
    H -->|Failure / retry| G
    H -->|Verified| I
```

Block start if cancellation, unresolved modification or other blocking exception exists. Notify customer of start, QC completion, balance due and payment result. Do not dispatch before verified balance.

# 6. Final delivery and completion

```mermaid
flowchart TD
    A["Balance verified"]
    B["Tailor assigns separate ON delivery profile"]
    C["Delivery partner accepts?"]
    D["Tailor handover PIN and custody transfer"]
    E["Out for delivery"]
    F["Customer available?"]
    G["Reschedule / authorized return"]
    H["Customer handover PIN"]
    I["Delivered / completed"]
    J["Settlement eligibility and support"]
    A --> B
    B --> C
    C -->|Decline / timeout| B
    C -->|Yes| D
    D --> E
    E --> F
    F -->|No| G
    G --> E
    F -->|Yes| H
    H -->|Verified| I
    I --> J
```

Final delivery is always a separate Delivery task, even if the same person performs it. Independent secure handover verification. No duplicate delivery or settlement. Notify customer of assignment, dispatch, delivery attempt, reschedule and completion. Hold affected payouts during disputes as authorized.

# 7. Cancellation, refund and return

```mermaid
flowchart TD
    A["Customer requests cancellation"]
    B["Cutting / stitching started?"]
    C["Normal cancellation blocked; support available"]
    D["Atomically block start"]
    E["Material collected?"]
    F["Zero charges / full refund"]
    G["Admin approves actual charges with reason"]
    H["Refund remaining amount"]
    I["Arrange and verify material return"]
    J["Close after refund and return obligations resolved"]
    A --> B
    B -->|Yes| C
    B -->|No| D
    D --> E
    E -->|No| F
    E -->|Yes| G
    G --> H
    G --> I
    F --> J
    H --> J
    I --> J
```

Track refund provider confirmation independently. No automatic 50% forfeiture. Charges cannot exceed paid amount in this baseline; any additional recovery policy needs approval. Notify customer of cancellation, approved charges, return and refund status.

# 8. Admin & Helpdesk — Order Control Tower

Display actual partner names, real phone numbers, role/profile IDs, availability, assignment history, relevant addresses, customer contact, quotation versions, instructions, measurement status, custody, payment, refund, delivery, QR and DNA references. Restrict access by role and log sensitive access.

Authorized interventions: reassign eligible partners, resolve discrepancies, approve charges within delegated limits, initiate refunds, hold settlements and manage support. Never silently transfer physical custody or overwrite status. Record actor, reason, before/after state, timestamp and evidence.

Customer notification matrix: order submission; tailor acceptance/reassignment; quote and revision; advance outcome; measurement/pickup assignment, appointment and reschedule; instruction receipt/acknowledgement/rejection; measurement completion; fabric collection/receipt; discrepancy; stitching start; QC; balance due/payment; final delivery assignment, dispatch, failed attempt and delivery; cancellation, return, refund and support resolution.

Use existing notification infrastructure. Persist in-app alerts, deduplicate by event ID, retry failed push, and show customer-safe wording. Do not send internal audit events, raw contact details or private measurements in push payloads.

Proposed audit fields: order ID, task ID, event ID, actor UID/profile/role, server time, previous/new state, reason, evidence reference, correlation/idempotency key. Preserve existing QR and DNA semantics; map rather than replace. QR should resolve only authorized order data, never function as unrestricted access to personal information.

# 9. Sample GST invoice — illustrative, not issued

Supplier: MUMMA'S NEST PRIVATE LIMITED | Brand: SuiSakhi (subject to confirmation of invoicing entity)

GSTIN: 27AASCM3413E1ZH | Registered address: Tower-7 Flat No.702, Blue Ridge, Infotech Park (Hinjawadi), Mulshi Pune Hinjavadi, Pimpri Chinchwad, Pune, Maharashtra 411057. GST REG-06 effective 23 November 2026.

Invoice: SAMPLE-001 | Date: 06 December 2026 | Order: SS-10025 (illustrative) | Customer: Sample Customer | Billing/delivery: Pune, Maharashtra | Place of supply: Maharashtra (illustrative) | Customer GSTIN: if applicable.

| Description | SAC / tax treatment | Amount (INR) |
|---|---|---|
| Custom stitching | CA to confirm | 2,500.00 |
| Measurement service | CA to confirm | 200.00 |
| Pickup / final delivery | CA to confirm | 300.00 |
| Illustrative taxable subtotal | Assumed for example | 3,000.00 |
| CGST / SGST or IGST | Applicable rate pending CA | TBD |
| Invoice total | Subtotal + applicable tax | TBD |
| Advance / balance | 50% each of approved total | TBD |

Payment references and dates: advance / balance / refund as applicable. Existing Order QR: [render existing QR]. Existing Order DNA: [existing reference]. Authorized signature or applicable electronic issuance details.

Order summary attachment (not statutory invoice fields): profile alias, garment/design, fit preference, approved instruction revision, milestone timestamps, custody acknowledgements and support reference. No raw voice notes, measurements, private partner details or PINs on invoice.

CA must confirm supplier-of-record, SAC, tax rates, place of supply, invoice timing, advance receipt vouchers, credit notes, discounts, e-invoice applicability and whether partner services are separate or composite supplies. Do not change existing tax logic without approval. Certificate identifies Mumma’s Nest, not SuiSakhi as a registered trade name.

# 10. Codex execution and validation

Phase 1 — Read-only: map each stage to existing files, functions, collections, rules, status transitions, dashboards, notification events, QR/DNA and invoice logic. For each requirement report PASS / PARTIAL / GAP / NOT VERIFIED, evidence, risk and smallest proposed change. Reproduce issues before fixing.

Phase 2 — Only after approval: targeted fixes, backend authorization, transactional guards, idempotency, assignment versioning, payment webhook verification, notification deduplication and secure evidence access where missing. Keep backward compatibility. No external payment calls inside retryable transactions.

Baseline: user reports 31/31 passed across partner identity (4), assignment/payment (4), measurement/pickup (6), stitching/cancellation (6), delivery (5), admin/security (6). Retain test evidence and rerun all 31 after changes.

Additional V1.1 tests: text and voice before start; instruction version/acknowledgement; revised quotation approval; concurrent note and start; late/offline note rejected; support after start; admin/helpdesk real contact access and unauthorized denial; customer notifications for each listed milestone; notification retry/deduplication; GST invoice fields and totals; QR/DNA unchanged; existing orders and all role dashboards unaffected.

Deliverables: AS-IS map, gap register with file/line evidence, proposed minimal patch plan, test results, rollback/reconciliation plan and unresolved business decisions. Stop for approval before implementation or deployment.

Open decisions: CA invoice/tax treatment; partner compensation for free pre-pickup cancellation; voice retention and limits; masked-call provider and legally required identity disclosures. These are not authorization to change working behavior.