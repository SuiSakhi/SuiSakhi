# SuiSakhi Garment Care Architecture v1.5

**Version:** 1.5 Review Draft  
**Status:** Draft prepared from the approved v1.4 baseline; requires the approvals listed in Section 35 before it replaces v1.4  
**Date:** 19-Oct-2026  
**Supersedes:** v1.4 FINAL only after approval  
**Scope:** Customer UI, Garment Care Partner UI, six service groups, service catalogue, pricing, inspection, consent, physical garment identity and Digital Garment DNA, mandatory multi-Partner fulfilment, package and custody tracking, payment, Partner payable ledger, weekly settlement, claims, and testing  

> **Revision note:** This is a review draft. The v1.4 source file is unchanged. Decisions in Section 35 require business/Finance/Legal approval before live payment integration.

---

## 1. Purpose

This document defines the SuiSakhi Garment Care architecture for implementation and Pilot acceptance. It preserves the approved v1.4 business requirements and resolves the identity, lifecycle, multi-Partner, payment, settlement, Digital Garment DNA, and service-group gaps listed in Section 35.

It defines:

- Exactly six Customer-facing primary service groups, with Group 3 named Special Treatments & Fabric Restoration
- Centrally governed service definitions, pricing, Partner rates, platform fees, logistics charges, and tax-policy versions
- Parent Orders containing individually identifiable physical garments
- A persistent Digital Garment DNA identity for each physical garment, separate from any temporary package or bag
- Partner-specific Service Jobs, including different Partners for different garments and sequential Partners for the same garment
- Inspection, condition evidence, immutable quote versions, and Customer consent
- Separate Service Job, payment, shipment, custody, and settlement state machines
- Manual-first physical custody with optional QR, barcode, or RFID assistance
- Final payment request only after all service work is complete; the Customer may pay before dispatch or pay the delivery Partner at handover
- A Partner payable ledger, weekly settlement processing, and gateway/bank/internal-ledger reconciliation
- Cancellations, failed pickup/delivery, rejection, damage/loss claims, adjustments, and refunds
- Customer, Partner, Admin, and Helpdesk screens
- Launch-time garment-care knowledge guidance and optional, advisory AI assistance
- Firestore/data-model guidance, security, audit, notifications, and acceptance criteria

The Customer experience must remain simple while the platform preserves item-level identity, service history, financial allocation, and Partner-level operational control.

## 2. Core Architecture Principles

1. **Customer simplicity:** The Customer sees one consolidated Garment Care Order with clear garment-level progress and one understandable total per delivery group.
2. **One physical garment, one persistent identity:** Each individual garment has one permanent Garment Identity and Digital Garment DNA record across services and Partner transfers.
3. **Packaging is not identity:** A bag, box, bundle, or package has its own temporary Package ID and membership history. It never receives or replaces a garment's permanent identity.
4. **Multi-Partner is a Pilot requirement:** The Pilot must support different Partners for different garments and sequential services from multiple Partners on the same garment. It is not deferred behind a later release gate.
5. **Independent state machines:** Service Job, payment, shipment, custody, and settlement states are separate. A state in one domain must not be copied into another domain as its source of truth.
6. **Immutable history:** Quotes, consent decisions, inspections, assignments, custody events, payments, ledger entries, reconciliations, corrections, and claims must not be silently overwritten.
7. **Manual-first custody:** Manual identification and confirmation are mandatory for Pilot. QR, barcode, and RFID are optional event-capture methods and do not create identities.
8. **Central commercial governance:** Admin centrally manages service definitions, base rates, Partner rates/shares, platform fees, logistics charges, taxes, SLAs, and policy versions.
9. **Approved payment route:** Customer funds flow only through the selected payment provider's approved marketplace/merchant arrangement. The platform must not create an informal pooled-funds or escrow arrangement.
10. **Separate payable ledger:** Partner payables are recorded per completed Service Job; settlement transfers occur only after eligibility, reconciliation, and hold checks.
11. **Digital Garment DNA is core:** DNA identity and a garment-care service history are available at launch, including for garments that were not originally stitched through SuiSakhi.
12. **Knowledge guidance is available at launch:** Versioned, curated garment-care Knowledge Cards inform Customer guidance and Partner handling instructions. Optional AI may assist but never replaces inspection, consent, or governance.
13. **Least-privilege access:** A Partner sees only assigned jobs and Customer information needed to perform authorised work.

## 3. Garment Care Service Catalogue

SuiSakhi Admin shall maintain the service catalogue as centrally managed metadata, so services can be added or changed without rebuilding the mobile application.

### 3.1 Washing and Cleaning

- Wash and Fold
- Wash and Iron
- Premium/Wet Cleaning
- Dry Cleaning
- Antiseptic/Antibacterial Wash

### 3.2 Pressing and Finishing

- Steam Ironing
- Roll Pressing
- Form/Dummy Pressing

### 3.3 Special Treatments & Fabric Restoration

- Advanced Stain Removal/Spotting
- Fabric Starching
- Saree Polishing
- Fabric Conditioning and Softening

### 3.4 Designer and Luxury Wear Care

- Couture and Designer Wear Care
- Bridal and Wedding Wear Care
- Embroidery/Zari/Zardozi Protection
- Leather, Suede, and Fur Care

### 3.5 Home Textile Care

- Curtains and Draperies
- Blankets and Duvets
- Sofa Covers
- Rugs and Carpets

### 3.6 Shoes and Accessories Care

- Sneakers and Athletic Shoes
- Leather Shoes and Boots
- Handbags and Designer Purses
- Backpacks

### 3.7 Service metadata

Every service definition should support:

- Service ID and service code
- Service group
- Service name and Customer description
- Eligible item types
- Pricing model
- Inspection requirement
- Default SLA
- Required Partner capabilities
- Permitted treatment methods
- Risk/disclaimer template
- Evidence requirement
- Customer cancellation policy
- Partner payout rule
- Platform-fee rule
- Tax rule
- Active/inactive status
- Effective date and version

---

## 4. End-to-End Customer Flow

```text
Garment Care Home
        ↓
Select one of six Service Groups
        ↓
Select service and add individually tracked garments
        ↓
Add known condition, stain, care notes, and photos
        ↓
Show estimated quote or "Price after inspection"
        ↓
Select saved pickup address and slot
        ↓
Create Parent Order and garment identities
        ↓
Allocate Partners and create Service Jobs
        ↓
Pickup, inspection, and verified custody
        ↓
Confirm or revise quote; obtain required Customer consent
        ↓
Complete each service and quality check
        ↓
Complete any sequential Partner services for each garment
        ↓
Create one final invoice per delivery group
        ↓
Collect full Customer payment
        ↓
Confirm payment and custody readiness
        ↓
Dispatch, verify delivery, update Digital Garment DNA
        ↓
Completion, rating, claim window, and settlement eligibility
```

A delivery group is a set of garments that can be safely released together. All sequential Service Jobs required for one physical garment belong to the same delivery group. A package may group garments for handling, but does not merge their identities or service histories.

### 4.1 Customer order creation

The Customer may add several garments to one Parent Order. Each physical garment is represented separately and may have different services, pricing, instructions, Partner assignments, SLAs, and progress. A package-priced offer may cover several garment identities, but the quote and service records must retain the covered garment IDs.

### 4.2 Customer-facing estimated quote

Before inspection, show:

- Selected service and garment/item basis
- Quantity, weight, area, or included package contents
- Estimated service amount
- Estimated pickup/drop charges
- Applicable estimated taxes where configured
- Inspection-based items clearly labelled
- Delivery-group total estimate
- A statement that inspection may change the service recommendation or price

Internal Partner economics and platform-fee allocation must not be shown to the Customer unless required by law or approved business policy.

## 5. Parent Order

One Customer may place one combined Garment Care Parent Order containing multiple individually tracked garments and services.

Example:

```text
Parent Order: GC-2026-001
├── Delivery Group DG-01
│   ├── GI-001: Silk Saree
│   │   ├── Service Job SJ-01: Stain Treatment — Partner A
│   │   └── Service Job SJ-02: Saree Pressing — Partner B
│   └── Package PK-01: temporary bag containing GI-001
└── Delivery Group DG-02
    └── GI-002: Blazer — Dry Cleaning — Partner C
```

Use a globally unique internal Parent Order ID. A short reference may be shown to the Customer. Package IDs are temporary handling/container references and are never garment identities.

The Parent Order provides a consolidated, derived view of:

- All garments and their Digital Garment DNA references
- All services and Partner assignments
- Quotes and final invoices by delivery group
- Inspection and consent requests
- Payment state
- Shipment and custody milestones
- Support tickets, claims, refunds, and adjustments

### 5.1 Parent Order status

Parent Order and Customer-facing statuses are summary projections derived from child records and the relevant independent state machines. They are not authoritative replacements for Service Job, payment, shipment, custody, consent, claim, or settlement state.

Recommended Customer-facing statuses:

```text
Order Created
Pickup Scheduled
Items Received
Approval Required
In Care
Partially Ready
Ready for Payment
Out for Delivery
Partially Delivered
Delivered
Completed
Issue Under Review
Cancelled
```

The UI may aggregate events into these labels, but persisted source states remain in their own domain records.

## 6. Physical Garment Identity and Digital Garment DNA

Every individual physical garment has one persistent Garment Identity and one Digital Garment DNA record. A garment may be new to SuiSakhi or already linked to an existing SuiSakhi garment record.

Example:

```text
Parent Order GC-2026-001
├── GI-001: Silk Saree
├── GI-002: Blazer
├── GI-003: Shirt 1
└── GI-004: Shirt 2

Package PK-001 (temporary bag)
└── Contains GI-001 and GI-003
```

A package containing several garments is not itself a garment and must never be represented as one permanent Garment Identity. Each garment retains its own photos, condition, services, history, custody references, and Digital Garment DNA.

Each Garment Identity/Digital Garment DNA record should include:

- Globally unique Garment ID
- Customer account/profile reference
- Garment type and category
- Brand/label, when known
- Fabric/material, when known, with source and confidence where applicable
- Colour/pattern description
- Customer care instructions
- Garment knowledge-card reference/version used
- Garment photographs and identifying details
- Original/Customer-declared condition and Partner-inspected condition references
- Service Job references and append-only service history
- Quote allocations by garment/service
- Current custodian projection, derived from verified custody events
- Current garment-care presentation status, derived from the Service Job and shipment records
- Before/after evidence
- Claim references
- Created/updated timestamps and audit references

### 6.1 Identity rule

Do not create a new Garment ID when the garment is transferred to another Partner or receives another service. Create a new Service Job while preserving the same Garment Identity and Digital Garment DNA.

If a package is created, assign it a separate Package ID. Package membership is an explicit, time-stamped relationship between that package and one or more Garment IDs. Changing package membership must not alter garment identity or DNA.

### 6.2 First-time garment versus existing SuiSakhi garment

Support both:

- An existing SuiSakhi garment already linked to Digital Garment DNA
- A physical Customer garment entering SuiSakhi Garment Care for the first time

For a first-time garment, create an individually identifiable Garment ID at intake. If the identity is provisional pending partner verification, preserve that status and history; do not create a package-level substitute. Any duplicate-record resolution must preserve the audit trail.

### 6.3 Package and bag identity

A Package record has a unique Package ID, package type, seal/label references, contents, current location/custodian projection, and package-specific custody events. Its membership list references individual Garment IDs and may change only through recorded events. A Package ID may be used for a handling scan, but a scan must not imply that every garment was received unless the receiving party confirms the contents under the configured verification policy.

### 6.4 Digital Garment DNA service history

Append a service-history event for each completed Garment Care Service Job, including service type, Partner, completion time, approved treatment, quality result, relevant evidence, and any Customer-authorised exception. The history belongs to the individual garment and remains available across future orders and Partners.

## 7. Partner-Specific Sub-Orders and Service Jobs

Each Partner assignment has its own Service Job record containing:

- Unique Service Job ID
- Parent Order ID and delivery-group reference
- One or more Garment IDs, each individually tracked
- Assigned Partner profile ID and capability
- Service group and selected service
- Accepted quote version and garment/service allocations
- Service Job status and immutable transition events
- Dependencies on earlier or later Service Jobs
- Inspection, evidence, and Customer-consent record references
- Expected service completion time
- Related shipment, package, and custody-event references
- Related payment allocation and Partner payable ledger-entry references
- Exceptions, claims, and Helpdesk references

The Service Job stores only service-processing state. It may reference other domain records, but it must not store copied payment, shipment, custody, or settlement statuses as part of its status field.

Partners must see only assigned jobs and Customer information necessary for authorised work.

## 8. Multi-Partner Allocation

Multi-Partner fulfilment is mandatory for Pilot acceptance. Both different-Partner allocation across garments and sequential services by multiple Partners on the same garment must work end to end. A limitation may be deferred only through an explicit written business waiver identifying affected services, customer disclosure, manual controls, operational owner, and a removal date; without that waiver, the Pilot is not accepted.

### 8.1 Different garments, different Partners

Allow different garments from one Parent Order to be assigned to different specialist Partners.

- A delay in one assignment must not automatically block independent assignments.
- The Customer tracks each assignment under the same Parent Order.
- Separate delivery groups may be created when permitted and when they do not split a required sequential service chain.

### 8.2 Same garment, sequential Partners

Allow one garment to receive sequential services from several Partners.

```text
GI-001: Silk Saree
    ↓
Partner A: Stain Treatment — Service Job SJ-01
    ↓
Shipment and verified custody handover
    ↓
Partner B: Saree Pressing — Service Job SJ-02
    ↓
Final Quality Check
    ↓
One delivery-group invoice and Customer payment
    ↓
Final shipment and verified Customer receipt
```

Create separate Service Jobs for each Partner while retaining one Garment ID and Digital Garment DNA. The garment cannot be delivered or settled as a completed chain until all required sequential Service Jobs are complete and the delivery-group gates in Sections 17–20 pass.

### 8.3 Service dependencies

A dependent Service Job cannot begin until:

- The preceding Service Job has reached service completion
- Required evidence and approvals are available
- A shipment has been dispatched for the transfer, when movement is required
- The receiving custodian confirms receipt and condition in a separate custody event
- The receiving Partner is authorised and capable for the next service

Shipment dispatch alone is not proof of custody transfer.

### 8.4 Reassignment

Reassignment creates a new assignment record and preserves:

- Prior assignment history
- Acceptance/rejection history
- Inspection evidence
- Customer consent
- Quote versions
- Custody events
- Exception reasons

Do not overwrite the original assignment.

### 8.5 Sequential-service payment and release gate

All required sequential services for one Garment ID belong to one delivery group. The Customer receives one consolidated invoice for the accepted services and applicable logistics/tax lines in that group, not a separate duplicate charge from each Partner. The group becomes payable and delivery-ready only after every required Service Job has completed, required quality checks have passed, final quotes have been accepted, and the payment and verified-custody gates pass. Independent garments may use separate delivery groups when policy permits.

## 9. Independent Service Job Lifecycle

Service Job status describes only Partner service work. Pickup, custody, shipment, payment, and settlement progress are read from their separate records and may be used as transition guards, but are never copied into Service Job status.

Recommended Service Job state machine:

```text
created
    ↓
partner_offered
    ├── declined
    └── accepted
            ↓
inspection_pending
            ↓
inspection_recorded
            ↓
ready_for_service
            ↓
processing
            ↓
quality_check
    ├── rework_required → processing
    └── service_completed
            ↓
closed
```

Other Service Job outcomes:

```text
expired
cancelled
unable_to_service
suspended
```

`ready_for_service` is permitted only when the receiving Partner has verified custody, required inspection is recorded, the accepted quote is current, and all required Customer consent is satisfied. `service_completed` means this Partner's service work and required job-level quality check are complete; it does not mean the garment was delivered, the Customer paid, the payment reconciled, or the Partner was settled.

### 9.1 Transition governance

Each Service Job transition must validate:

- Current Service Job state and permitted next state
- Authorised role
- Required service evidence
- Required inspection and Customer consent references
- Verified custody by the assigned Partner before processing
- Service dependency completion
- Exception/claim restrictions that apply to the service operation

Payment, shipment, custody, consent, claim, and settlement transitions are validated by their own domain state machines. Out-of-sequence actions must be blocked or routed to Admin/Helpdesk review.

## 10. Garment Condition Assessment

Inspection occurs at pickup and/or Partner receipt according to policy.

### 10.1 Condition categories

```text
Excellent
Good
Used
Damaged
Heavily Damaged
```

### 10.2 Condition record

Store:

- Garment Item ID
- Condition category
- Existing defects
- Stain locations/types, when known
- Missing buttons/zips/embellishments
- Colour fading/bleeding risk
- Fabric weakness
- Quantity verification
- Photos and optional video evidence
- Inspector profile ID
- Customer or handing-over-party acknowledgement
- Timestamp and location reference
- Discrepancy notes

### 10.3 Condition confirmation

A Partner must not silently change Customer-declared condition. Preserve both declarations and any discrepancy decision.

---

## 11. Before and After Service Evidence

Evidence policy is centrally configured by service risk.

### 11.1 Before-service evidence

May include:

- Customer-uploaded photos
- Pickup photos
- Partner-receipt photos
- Detailed inspection photos
- Condition and quantity acknowledgement

### 11.2 After-service evidence

May include:

- Quality Check photos
- Ready-for-delivery photos
- Treatment-result photos
- Packaging/seal photos

### 11.3 Mandatory evidence examples

Before/after evidence should be mandatory or strongly governed for:

- Stain removal
- Bridal/designer/luxury wear
- Leather/suede/fur
- Shoes and handbags
- Restoration/polishing
- Items with existing damage
- Claim-sensitive services

### 11.4 Evidence purpose

Evidence supports:

- Customer confidence
- Quality audits
- Claims and disputes
- Condition comparison
- Partner performance review
- Helpdesk decisions

Evidence retention follows the approved privacy and records-retention policy.

---

## 12. Quote Versioning

Every quote is immutable and versioned.

### 12.1 Quote lifecycle

```text
Estimate / Quote V1
        ↓
Pickup and Inspection
        ↓
No Change → Quote Confirmed
        OR
Revised Quote V2
        ↓
Customer Decision
        ↓
Accepted / Rejected / Clarification / Expired
```

Additional revisions create V3, V4, and so on. Older versions remain available for audit.

### 12.2 Quote version fields

- Quote Version ID
- Parent Order ID
- Sub-order/Service Job ID
- Garment Item ID
- Currency
- Pricing basis
- Quantity, weight, area, or item count
- Base service price
- Partner rate/payout basis
- Pickup charge
- Delivery charge
- Inspection charge
- Rush/priority charge
- Add-on treatment charges
- Discount/promotion
- Taxable value
- Tax components
- Platform fee/allocation
- Customer payable total
- Revision reason codes
- Partner notes
- Evidence references
- Created by/at
- Customer consent status and timestamp
- Effective/expiry timestamp

### 12.3 Quote rules

- Never overwrite an accepted or superseded quote.
- A revised quote must show the old amount, new amount, difference, and reasons.
- A Partner may propose a revision only within authorised services/rules.
- Admin may review exceptional revisions.
- Customer payment uses the latest accepted/final quote.
- A quote change after payment requires an adjustment, additional payment, partial refund, or full refund workflow.

---

## 13. Inspection and Customer Consent

### 13.1 Consent triggers

Customer consent is required when:

- Price increases
- Additional service/treatment is proposed
- Treatment method changes materially
- Damage or treatment risk is identified
- The expected outcome is uncertain
- Completion date changes materially due to treatment
- A garment must be transferred to another specialist Partner

### 13.2 Consent states

```text
pending
accepted
rejected
clarification_requested
expired
revised_again
withdrawn
admin_resolved
```

`admin_resolved` does not authorise treatment against Customer refusal; it records an Admin resolution such as return, waiver, corrected quote, or policy-approved handling.

### 13.3 Customer consent screen

Display:

- Garment/item
- Original service and quote
- Revised service and quote
- Price difference
- Treatment/risk explanation
- Inspection photos
- Partner notes translated into Customer-friendly language
- Revised SLA
- Accept
- Reject and Return
- Request Clarification

### 13.4 Rejection outcomes

When rejected, allow governed options:

- Return item without treatment
- Continue only approved services
- Accept an alternative lower-risk treatment
- Cancel an unstarted Service Job

Any applicable inspection, pickup, return, or cancellation fee must come from the accepted policy/rate version.

### 13.5 Consent audit

Store the exact quote version, screen content/version, decision, actor, timestamp, channel, and associated evidence.

---

## 14. Centralised Pricing Architecture

SuiSakhi Admin centrally manages pricing policies, commercial versions, and effective dates. The server snapshots the exact rules used for each accepted quote so future rate changes do not change existing Orders.

### 14.1 Price components

- Customer service charge by service/job/garment allocation
- Partner rate or Partner share for the service performed
- Platform commission and its explicit calculation basis
- Pickup charge and delivery charge, each charged at most once per actual logistics leg
- Inspection charge
- Rush/priority charge
- Add-on treatment charge
- Discount/promotion and its allocation across service lines
- Customer tax components and tax basis
- Rounding rule
- Payment-gateway fee as a separately recorded transaction cost, not an implicit second Customer charge

### 14.2 Platform fee

The v1.4 initial business rule may configure a 20% platform commission. Keep it versioned and Admin-controlled, never hard-coded in the application. Each version must define the commission basis. The worked example in Section 19 assumes commission is 20% of the pre-tax service subtotal after any service discount, excluding logistics and taxes; that basis is illustrative until approved.

### 14.3 Partner rate

Partner payable may be stored as:

- Fixed Partner rate
- Percentage share
- Contracted rate-card version
- Accepted quotation allocation

Partner payable is separate from the Customer service charge and platform commission. Partner-rate changes must not retroactively change confirmed Orders. Snapshot the applicable commercial version.

### 14.4 Tax

Taxes must be calculated according to the approved tax configuration and invoice structure. Store tax type, rate, taxable basis, amount, seller/Merchant-of-Record reference, and invoice references. Do not hard-code tax percentages. The legal seller and invoice issuer determine the approved tax treatment; obtain finance/tax approval before live collection.

### 14.5 Logistics charges

Pickup and delivery may be included, flat-fee, distance/zone based, Partner-fulfilled, Delivery-Partner-fulfilled, or waived by promotion. Record one Customer charge per actual logistics leg and allocate the corresponding payable/cost exactly once. Failed-attempt charges follow the accepted policy version. A shipment split or package scan must not duplicate a logistics charge.

## 15. Pricing Models and Customer Quote Display

### 15.1 Per-item pricing

Example:

```text
Steam Press — Saree
₹50 per garment × 2 garments = ₹100
```

Each priced garment remains separately identified even when billed together.

### 15.2 Per-kilogram pricing

Example:

```text
Wash & Fold
Estimated 5 kg × ₹80/kg = ₹400
```

If actual inspected weight differs, create or confirm the final quote before treatment when the configured tolerance is exceeded. Preserve the measured weight, method, and accepted quote version.

### 15.3 Area-based pricing

Example:

```text
Curtain Cleaning
120 sq ft × ₹20/sq ft = ₹2,400
```

Store measurement source, unit, Customer estimate, Partner-confirmed area, and accepted quote.

### 15.4 Inspection-based pricing

Example:

```text
Wedding Lehenga Care
Estimated range: ₹1,500–₹2,500
Final price after inspection and Customer consent
```

### 15.5 Package pricing

A service package is a pricing/service bundle, not a physical garment identity or a permanent package/bag identity. The quote must list the individually tracked Garment IDs covered by the package, included services, limits, and explicit extra-item/treatment charges. Extra items or treatments create explicit additions and, where required, Customer consent.

### 15.6 Customer quote presentation

The Customer should see a transparent operational breakdown:

- Service and garment/item basis
- Quantity, weight, or area
- Service amount by quote line
- Pickup/drop amount by actual logistics leg
- Discounts
- Taxes
- Final amount due for the delivery group
- Inspection/revision notice when applicable

Do not expose Partner payout or internal commission allocation in the Customer quote unless required by law or approved business policy.

### 15.7 Partner earnings presentation

The Partner sees:

- Assigned service value
- Accepted Partner payable for each Service Job
- Eligible add-ons
- Ledger accrual, hold, and settlement status from the payable/settlement records
- Hold or adjustment reason where governed

A Partner must not see a payable as settled merely because the Service Job is complete.

## 16. Service Package Templates

SuiSakhi Admin shall maintain reusable templates.

Examples:

- Basic Laundry
- Premium Laundry
- Designer Saree Care
- Wedding Wear Care
- Leather Care
- Sneaker Care
- Home Textile Care

Template fields:

- Template ID/version
- Name and Customer description
- Service group
- Included services
- Eligible items and limits
- Pricing model/default prices
- Required Partner capabilities
- Inspection/evidence requirement
- Default SLA
- Special handling rules
- Cancellation/refund policy reference
- Tax/platform-fee policy references
- Effective dates and active status

Templates reduce repeated setup but do not prevent item-level inspection and quote revision.

---

## 17. Physical Tracking and Chain of Custody

### 17.1 Manual-first decision

From Pilot Day 1, physical tracking must work without QR dependency. Each physical garment has its Garment ID; each bag, box, bundle, or package has a separate Package ID; each movement has a Shipment ID; and each verified transfer has one or more Custody Event records. Parent Order references are not garment or package identities.

A package may contain multiple individually tracked garments. Its membership must list each Garment ID and must be confirmed according to the handover policy. A package scan can assist bulk handling but cannot replace required item-level content verification.

### 17.2 Optional progressive automation

QR/barcode may be added when useful. RFID may be added when volume justifies it. These are capture methods only and must not create or merge garment identities, package identities, shipment records, or custody histories.

### 17.3 Every transfer records

- Custody Event ID
- Garment ID(s) and optional Package ID
- Service Job and Shipment references
- From custodian and to custodian
- Transfer-event state and event type
- Tracking method: manual, QR, barcode, RFID, fallback, or Admin correction
- Handover and receiving timestamps
- Quantity and per-garment condition acknowledgement
- Evidence references
- Delivery/field agent where applicable
- Exception/discrepancy notes
- Client operation ID for duplicate protection
- Server validation status

### 17.4 Custody-transfer state machine

Each custody transfer is an append-only event with its own state, separate from the Shipment state:

```text
handover_created
        ↓
released_by_current_custodian
        ↓
acknowledged_by_receiving_custodian
        ├── condition_confirmed → transfer_completed
        └── discrepancy_open → discrepancy_resolved → transfer_completed
```

The current custodian changes only when the receiving custodian authenticates receipt of the listed Garment IDs and any applicable Package ID. A sender's dispatch/release action alone does not change custody. If the receiving custodian has not acknowledged receipt, custody remains with the last confirmed custodian and the transfer remains open for exception handling. A condition discrepancy may be recorded after receipt without erasing the custody transfer; the discrepancy remains a separate exception/claim reference.

### 17.5 Dispatch is not receipt

Shipment dispatch is a logistics state only; it does not transfer custody by itself. The receiving custodian must separately confirm receipt of the listed Garment IDs, package contents where applicable, and condition. The current custodian is derived only from verified custody events.

### 17.6 Handover exceptions

Support:

- Quantity or package-content mismatch
- Condition mismatch
- Label/tracking-code problem
- Damaged in transit
- Wrong item
- Receiving Partner refusal
- Lost item
- Failed handover
- Manual review

A custody exception affects the custody record and may trigger an operational hold or claim; it must not overwrite Service Job or shipment history.

## 18. Shipment Lifecycle, Pickup, and Delivery

Shipment records represent logistics tasks and have their own status. A shipment may be a Customer pickup, Partner-to-Partner transfer, return, or final delivery. Its status never becomes Service Job status or proof of custody.

Recommended shipment state machine for each movement leg:

```text
requested
    ↓
assigned
    ↓
scheduled
    ↓
in_transit
    ├── failed_attempt → rescheduled
    ├── cancelled
    └── arrival_reported → completed
```

Shipment completion records the logistics task outcome. It does not itself confirm custody; the corresponding Custody Event must separately reach receiver acknowledgement. Shipment failure reasons and custody discrepancy reasons remain separate fields/events.

Pickup and delivery may be fulfilled by:

- Applicable Garment Care Partner self-fulfilment capability
- Approved connected field Partner
- SuiSakhi Delivery Partner

Pickup and delivery assignments are separate logistics tasks with separate shipment states, evidence, and commercial allocations.

### 18.1 Pickup states

For a pickup Shipment, use the Section 18 shipment state machine with purpose `customer_pickup`. Record pickup-specific address, slot, attempt evidence, and reasons as shipment fields/events. Garment receipt is confirmed only by the separate custody-transfer state machine in Section 17.

### 18.2 Delivery states

For Partner transfer, return, and final-delivery Shipments, use the same Section 18 state machine with a shipment-purpose field. Do not define a second status vocabulary for each purpose. Shipment completion and Partner/Customer/authorised-recipient custody confirmation are distinct records and transitions. The final delivery group is complete only after both the applicable Shipment and its custody transfer are complete. A failed delivery may be rescheduled or returned under policy.

### 18.3 Failed attempt reasons

- Customer unavailable
- Address inaccessible/incorrect
- Item not ready
- Partner unavailable
- Vehicle/operational problem
- Safety issue
- Package/garment mismatch
- Other governed reason

Charges for failed/repeated attempts must follow the accepted policy version and be recorded once against the applicable shipment leg.

## 19. Payment Collection and Gateway Funds Flow

### 19.1 Final payment timing and delivery-group readiness

Garment Care Service Jobs are not held for payment. The final payment request is created only after every required Service Job for the delivery group is complete and quality checks pass:

1. All required Service Jobs for the delivery group reach service completion and required quality checks pass.
2. All latest quote versions are accepted and one final invoice is created for the delivery group and shown to the Customer.
3. The Customer may pay through an approved provider before dispatch, or the assigned delivery Partner may record full payment received at handover.
4. Provider capture is verified and allocated through the gateway flow. Partner-collected payment is recorded as a separate, auditable collection and remains pending manual reconciliation; it is not treated as provider capture or automatic Partner settlement.
5. The delivery group may be dispatched after services are complete, the final invoice exists, no blocking claim/hold exists, and custody can be handed to the delivery Partner. Payment is not a treatment or dispatch hold when collection is due at handover.
6. Customer delivery confirmation requires either verified provider capture or a Partner-recorded payment at handover.
7. Final delivery completes only after verified recipient receipt is recorded.

A garment with sequential services cannot be separately charged once per Partner. It has one consolidated delivery-group invoice for all accepted services and applicable logistics/tax lines. Independent delivery groups for different garments may be invoiced separately when policy permits. Partner-collected payment at handover is the selected Pilot collection path when the Customer has not paid earlier; the assigned Partner, amount, time, and method must be recorded for Admin reconciliation.

### 19.2 Gateway and merchant-of-record flow

Customer funds must flow through the selected payment provider's approved marketplace or merchant arrangement:

```text
Accepted delivery-group invoice
        ↓
Payment initiated with gateway reference
        ↓
Gateway confirms capture through verified server event/API
        ↓
Provider-managed merchant/marketplace settlement balance(s)
        ↓
Immutable internal payment-allocation and Partner-payable ledger entries
        ↓
Weekly eligible transfer instruction to each Partner/provider account
        ↓
Provider settlement report + bank credit/debit + internal ledger reconciliation
```

If SuiSakhi is the approved MoR, the provider must contractually support collection to the SuiSakhi merchant/marketplace arrangement and delayed Partner transfers. If a Partner is the seller/MoR, the provider must support a marketplace/connected-account collection and commission split while preserving the agreed weekly/deferred Partner payout policy. The provider's actual settlement accounts and permitted transfer model—not a Firestore balance—hold and move funds. Do not route Customer funds through an ordinary operating account as an informal escrow or create a stored-value balance.

The operational Partner payable ledger records what SuiSakhi owes; it is not a bank account, wallet, or authority to hold Customer funds. The payment provider/contracted banking arrangement must explicitly support the required merchant onboarding, collection, transfer, refund, hold/defer, settlement, and reconciliation behavior. Gateway webhooks must be authenticated, idempotent, and reconciled against provider reports and bank/settlement records. If the approved provider cannot implement the required weekly/deferred flow for the selected MoR, stop before live payment launch and return the flow for business approval.

Before live payments, the business must approve the Merchant of Record (MoR) for each service model. The MoR/seller arrangement determines whose name appears on the invoice/receipt and who is responsible under the approved contracts and tax/payment policies for Customer billing, refunds, chargebacks, tax documents, and dispute responses. The party collecting through the gateway is not automatically the MoR. The preferred central collection/weekly settlement design may proceed only through a provider-approved marketplace arrangement and after Finance/Legal confirm the MoR and contracts.

Current payment-provider product documentation describes marketplace vendor transfers/splits, settlement schedules or holds, and reconciliation capabilities, but exact eligibility and terms must be confirmed with the selected provider before implementation.

### 19.3 Payment state machine and payment record

Payment status is stored on a Payment record, never on Service Job:

```text
created
    ↓
requires_customer_action
    ↓
processing
    ├── failed
    └── captured
            ├── partially_refunded
            ├── refunded
            └── disputed / chargeback
```

Authorisation-only states may be added if the selected gateway requires them. Provider events and server-side verification are authoritative. Store:

- Payment ID and Parent Order/delivery-group IDs
- Invoice and latest accepted quote-version IDs
- Gateway/provider, merchant account, and MoR/seller references
- Gateway order/payment/capture/settlement IDs
- Amount/currency and captured/refunded amounts
- Payment status and immutable event history
- Payment method and authorisation/capture timestamps
- Actual gateway fee, fee tax where charged, and settlement amount
- Refund, dispute/chargeback, and adjustment references
- Allocation and reconciliation status
- Idempotency key and verified webhook/API source

### 19.4 Partial and grouped payments

A Parent Order may support independently payable delivery groups only when Customer-facing totals remain clear and each group contains complete garment service chains. A delivery group containing one garment with sequential Partner services receives one consolidated charge for those accepted services. Never charge the Customer once for each Partner's stage or duplicate pickup/drop charges for the same logistics leg.

### 19.5 Worked financial reconciliation example

The following is an arithmetic illustration, not an approved rate card, tax opinion, or gateway quote. It assumes a 20% platform commission on the pre-tax service subtotal, excluding logistics; a single illustrative Customer tax amount of ₹55; pickup/drop charges of ₹100 passed through in full to the logistics provider; and a gateway fee of 2% of captured Customer funds, borne by the platform. Actual tax basis/rates, commission basis, logistics allocation, gateway fee/fee tax, and MoR invoice structure require approval.

| Invoice component | Customer charge | Payable/allocation | Calculation |
|---|---:|---:|---|
| Partner A stain treatment | ₹600.00 | Partner A ₹480.00; platform commission ₹120.00 | Commission 20% of service line |
| Partner B saree pressing | ₹400.00 | Partner B ₹320.00; platform commission ₹80.00 | Commission 20% of service line |
| Service subtotal | ₹1,000.00 | Partner payables ₹800.00; gross platform commission ₹200.00 | No duplicate service charge across sequential jobs |
| Pickup and delivery | ₹100.00 | Logistics payable ₹100.00 | One charge for the actual billed movement(s) in this example |
| Illustrative Customer tax | ₹55.00 | Tax liability ₹55.00 | Example only; actual invoice treatment is approval-dependent |
| **Customer total captured** | **₹1,155.00** |  | ₹1,000 + ₹100 + ₹55 |
| Gateway fee | Not charged again | Platform expense ₹23.10 | Assumed 2% × ₹1,155; actual contract controls |

Reconciliation of the captured amount:

```text
Customer funds captured                         ₹1,155.00
Partner A payable                                  ₹480.00
Partner B payable                                  ₹320.00
Logistics payable                                  ₹100.00
Illustrative tax liability                         ₹55.00
Platform commission before gateway cost            ₹200.00
                                                  ---------
Total allocated before gateway cost              ₹1,155.00
Less gateway fee borne by platform                 ₹23.10
Net platform commission                            ₹176.90

Partner A 480 + Partner B 320 + logistics 100 + tax 55
+ net platform 176.90 + gateway cost 23.10        = ₹1,155.00
```

The gateway fee is not added a second time to the Customer invoice or silently deducted from Partner payables in this example. The ledger must retain both the gross platform commission and the separately recorded gateway expense. If the approved contract allocates gateway fees differently, version the allocation rule and show it in the reconciliation before release.

## 20. Partner Payable Ledger and Weekly Settlement

Maintain an append-only Partner payable ledger per Partner and Service Job. A completed Service Job may create an accrued payable, but ledger accrual is not a payout and must not set settlement status on the Service Job.

For each Service Job or logistics assignment:

- Calculate the accepted Partner payable from the quote/commercial version.
- Create an immutable accrual entry when the applicable work is accepted as complete and evidence/quality requirements pass.
- Record adjustments, refunds, gateway allocations, taxes/withholding where approved, claims, and holds as separate linked entries.
- Reconcile the Customer capture and gateway/provider settlement before payout.
- Include eligible balances in the configured weekly settlement cycle.
- Prevent duplicate payout using unique allocation and provider-transfer references.

### 20.1 Settlement eligibility

An accrued Partner payable becomes eligible for a weekly payout only when all applicable conditions pass:

- The Partner's Service Job is service-completed and required evidence is submitted.
- The final Customer payment for the delivery group is captured.
- The complete garment chain is delivered/authorised as complete; for a sequential chain, every required Service Job and the final verified Customer receipt have passed.
- Gateway funds are available under the approved provider arrangement and payment reconciliation has no unresolved variance.
- No active claim, refund, chargeback, or authorised hold affects the allocation.
- No duplicate or reversed transfer exists.
- Partner KYC/payout details are valid under the selected provider's requirements.

A job-level payable may remain accrued or held while another Partner finishes the same garment's sequential chain. This is not a loss of the first Partner's earned ledger entry.

### 20.2 Settlement record and weekly cycle

A weekly cycle groups eligible ledger entries for processing on the business-approved settlement day. The settlement run must not include funds that the gateway has not made available. Such amounts remain pending and roll to a later cycle with a reason; they are not marked paid.

Settlement transfer state machine, separate from payment and Service Job:

```text
created
    ↓
eligible_for_batch
    ↓
batched
    ↓
submitted
    ├── failed → retry_queued
    └── processing → paid
                         ├── partially_reversed
                         └── reversed
```

A claim/finance hold keeps the payable out of the eligible batch; it does not rewrite the Service Job. Provider transfer events are authoritative for external payout outcome, while the internal ledger records the corresponding immutable transitions.

Store:

- Settlement Cycle ID and period/cutoff
- Partner profile ID
- Parent Order, delivery-group, Service Job, and payable-ledger entry references
- Payable basis/commercial version
- Gross Partner payable
- Adjustments and approved tax withholding, where applicable
- Hold amount/reason
- Net payout amount
- Provider transfer/payout ID and provider settlement ID
- Requested, processed, failed, reversed, or paid event history
- Reconciliation status, timestamps, and operator/audit references

### 20.3 Multi-Partner settlement and funds reconciliation

If one garment is serviced by two Partners, maintain two distinct payable ledger allocations tied to their Service Jobs. The Customer is charged once for the accepted service chain. Neither payable is transferred until the delivery-group and reconciliation gates pass, subject to any approved exception.

Perform a three-way reconciliation across:

1. SuiSakhi invoices, captures, refunds, quote allocations, and payable-ledger entries
2. Payment provider transaction, fee, refund, split/transfer, and settlement reports/webhooks
3. Bank/provider settlement credits and Partner payout debits

Record matched/unmatched amount, reference, date, currency, reason, and resolution. Unmatched or duplicate amounts are held from settlement until resolved. Reconciliation must be repeatable and idempotent.

## 21. Cancellation, Rejection, Refund, and Adjustment Rules

Cancellation and refund decisions update their own records and linked payment/payable ledgers. They must not rewrite or impersonate Service Job, shipment, custody, or settlement history.

### 21.1 Customer cancellation

Support policy-driven cancellation at:

- Before pickup
- After pickup but before inspection
- After inspection but before treatment
- After treatment begins
- After completion

The UI must show applicable fees before confirmation. Completed or already-consumed services are not silently reversed.

### 21.2 Partner rejection/unavailability

A Partner may reject using a governed reason. The system may:

- Reassign to another eligible Partner
- Return the item
- Ask the Customer to approve a changed SLA/quote
- Cancel/refund the affected unstarted Service Job

### 21.3 Customer quote rejection

When a revised quote is rejected:

- Do not begin the unapproved treatment.
- Preserve inspection and quote evidence.
- Offer return or approved alternative service.
- Calculate only policy-authorised charges.

### 21.4 Refunds and adjustments

Support:

- Full refund
- Partial refund
- Additional payment
- Promotional credit
- Claim compensation
- Service Job, delivery-group, or Parent Order adjustment

Every adjustment must reference the original payment, quote/invoice, reason code, approver, and affected Partner payable ledger entries. Reverse or adjust previously paid Partner amounts only through an explicit, approved ledger entry and provider-supported transfer/refund process; never edit the original payout record.

## 22. Claims and Exception Management

Supported events include:

- Partner rejection
- Partner unavailable
- Failed pickup/delivery
- Transfer failure
- Receiving Partner rejects condition
- Delay
- Condition/quantity mismatch
- Damage discovered before or during service
- Damage in transit
- Lost garment
- Unsatisfactory service
- Customer cancellation
- Payment/refund dispute

### 22.1 Claim record

Store:

- Claim ID
- Parent Order/delivery-group/Garment/Package/Service Job references
- Claim type
- Claimant
- Description
- Before/after/transfer evidence
- Custody history
- Quote and consent history
- Payment and Partner-payable hold references
- Assigned Helpdesk/Admin owner
- Investigation status
- Resolution
- Refund/compensation/Partner adjustment
- Decision history and timestamps

### 22.2 Claim lifecycle

```text
open
    ↓
triaged
    ↓
investigating
    ↓
waiting_customer / waiting_partner
    ↓
resolved
    ↓
closed
```

### 22.3 Hold rule

A claim hold is recorded against affected payment allocations and Partner payable ledger entries, not by overwriting Service Job, shipment, custody, or settlement history. Unrelated completed delivery groups and Partner assignments may continue toward delivery or settlement where safe and permitted.

## 23. Customer Tracking and Consent UI

Provide one Parent Order screen with drill-down. Customer-facing labels are projections from the independent state machines; the app must not imply that a shipment, payment, custody transfer, or Partner payout is a Service Job state.

### 23.1 Parent summary

- Order reference
- Overall derived status
- Individually tracked garments and service groups
- Estimated/final total by delivery group
- Payment state and next Customer action
- Pickup, transfer, and delivery milestones
- Support/claim access

### 23.2 Item card

- Garment photo and Garment ID/Tracking Code
- Package association when relevant, without replacing the Garment ID
- Selected services and Partner-chain progress
- Item-level derived presentation status
- Expected completion/delivery
- Approval/payment required indicator
- View Digital Garment DNA and service history

### 23.3 Service-job detail

- Service name and Partner role
- Service-processing progress timeline
- Inspection findings
- Quote versions
- Consent history
- Before/after evidence according to policy
- Separate shipment and verified custody milestones
- Payment and delivery-group state where Customer action is required

Avoid exposing internal Partner personal data, internal commercial allocation, or operational notes not intended for the Customer.

## 24. Garment Care Partner UI

Recommended screens:

- **GC-P01:** Partner Dashboard
- **GC-P02:** New Requests
- **GC-P03:** Request Details
- **GC-P04:** Accept/Reject
- **GC-P05:** Pickup/Receipt Queue
- **GC-P06:** Inspection and Condition Capture
- **GC-P07:** Quote Confirmation/Revision
- **GC-P08:** Consent Pending Queue
- **GC-P09:** Active Service Jobs
- **GC-P10:** Service Processing Update
- **GC-P11:** Quality Check and After Photos
- **GC-P12:** Shipment and Verified Handover
- **GC-P13:** Completed Service Jobs
- **GC-P14:** Exceptions and Claims
- **GC-P15:** Partner Payable Ledger and Weekly Settlement
- **GC-P16:** Rates, Capabilities, SLA, and Availability
- **GC-P17:** Profile and Account Management, opened from the top-right account control

Partners must update only assigned garments/jobs, the shipment tasks assigned to them, and their own payable/settlement records. A Partner may see the bag/package membership needed for a handover but must be able to verify the individual Garment IDs.

## 25. Admin and Helpdesk UI

Recommended screens/features:

- Service groups and service master (exactly six primary Customer groups)
- Item types and versioned garment-care Knowledge Cards
- Service Package Templates
- Pricing/rate/tax/platform-fee versions
- Logistics charges and zones
- Partner capability and rate-card approval
- Multi-Partner allocation/reassignment and sequential-job dependencies
- Inspection and quote-revision monitoring
- Consent escalation
- Parent Order, garment, Service Job, shipment, and custody monitoring
- Package membership and custody discrepancy queue
- Claim investigation
- Refund/adjustment approval and payable-ledger controls
- Payment-provider gateway reconciliation
- Merchant-of-Record/seller and invoice configuration references
- Weekly settlement holds/releases and payout reconciliation
- Notification/reason-code templates
- Audit and operational analytics

## 26. Notifications

Centrally managed notifications should include:

- Order submitted
- Pickup scheduled/rescheduled/failed
- Garment picked up/received and package-content discrepancy
- Partner-to-Partner shipment and verified handover
- Inspection completed
- Revised quote/consent required
- Clarification response
- Consent accepted/rejected/expired
- Processing started/completed and quality check result
- Delay/exception
- Final payment required
- Payment successful/failed/refunded/disputed
- Out for delivery/delivered after receipt confirmation
- Claim opened/updated/resolved
- Partner payable held/eligible and weekly settlement processed/failed

Notifications must be generated from the authoritative domain event and must not mutate another state machine. Use common reason codes and templates for consistency and analytics.

## 27. Suggested Data Model

Extend current models minimally. Recommended logical entities/collections:

```text
garmentCareServiceGroups
garmentCareServices
garmentCareKnowledgeCards
garmentCarePackageTemplates
garmentCarePricePolicies
partnerRateCards
garmentIdentities/{garmentId}                    # permanent, one per physical garment
carePackages/{packageId}                          # temporary handling container
carePackages/{packageId}/membershipEvents         # garment membership history
orders                                             # Parent Order
orders/{orderId}/deliveryGroups                   # independently billable/releasable groups
orders/{orderId}/items/{careItemId}               # one physical garment per care item; references garmentId
serviceJobs/{serviceJobId}                        # Partner-specific service processing only
quoteVersions/{quoteVersionId}                    # immutable quote snapshots and allocations
consents/{consentId}
shipments/{shipmentId}                             # pickup, transfer, return, or final delivery task
custodyEvents/{custodyEventId}                    # immutable release/receipt/discrepancy events
payments/{paymentId}                              # gateway payment lifecycle
paymentAllocations/{allocationId}                  # captured/refunded funds allocation journal
partnerPayableLedger/{entryId}                     # immutable Partner accrual/adjustment/hold entries
settlementCycles/{cycleId}
settlementTransfers/{transferId}                   # provider payout/transfer references
reconciliationBatches/{batchId}
claims/{claimId}
```

Actual collection placement should follow existing SuiSakhi repository conventions after code/schema inspection. The names above are logical boundaries, not a requirement to create each as a top-level Firestore collection.

### 27.1 Required relationship rules

- Parent Order has many individually tracked care items and delivery groups.
- Each care item represents exactly one physical garment and references exactly one Garment Identity.
- A package has many Garment IDs; a garment may move between packages over time. Package membership is time-stamped and auditable.
- Garment Identity/Digital Garment DNA persists across Orders and Service Jobs.
- Garment Identity is never a package, bag, order, or service package.
- Garment Identity has many Service Jobs over time.
- Service Job belongs to one assigned Partner at a time; reassignment preserves prior assignments.
- Service Job may depend on another Service Job.
- Quote versions allocate prices across garments, jobs, and delivery groups without charging the same service twice.
- Shipment describes a logistics movement; custody events independently confirm release, receipt, and discrepancies.
- Payment represents gateway collection/refund; payment allocation ledger distributes it among Partner payables, logistics, taxes, and platform amounts.
- Partner payable ledger has separate entries for accruals, holds, adjustments, and reversals.
- Settlement transfer references exactly one or more approved payable entries and a provider transfer reference; duplicate settlement is rejected.

### 27.2 Status separation

Keep separate authoritative state records and event histories for:

- Parent Order (derived customer summary only)
- Service Job (Partner service-processing state only)
- Payment/refund/dispute
- Shipment/logistics task
- Custody/handover event and current custodian projection
- Consent
- Claim
- Partner payable ledger and settlement transfer

Never store payment, shipment, custody, or settlement states inside the Service Job status field. Derived UI statuses must be reproducible from their source records.

## 28. Security and Firestore Rules

Rules must enforce:

### Customer

- Read own Orders, items, quotes, consent, Customer-visible evidence, payments, deliveries, and claims.
- Create permitted orders, consent decisions, support requests, and claims.
- No access to internal Partner rates or unrelated Customer records.

### Garment Care Partner

- Read only offered/assigned jobs according to workflow.
- Access minimum Customer contact/address only when operationally authorised.
- Update permitted assignment, inspection, evidence, processing, and handover fields.
- No access to another Partner's jobs, payout information, or internal notes.

### Delivery/Field Partner

- Access assigned pickup/delivery tasks and minimum required item/contact information.
- Update only permitted shipment/custody events.

### Admin/Helpdesk

- Role-based access for service configuration, review, claims, refunds, settlements, and audit.

### Server-side enforcement

Pricing, tax, platform fee, payout allocation, settlement eligibility, state transitions, and payment reconciliation must be validated server-side. Do not trust client-calculated amounts.

---

## 29. Digital Garment DNA, Knowledge Guidance, and Optional AI Assistance

Digital Garment DNA is a core Garment Care capability at launch, not a later enhancement. Each physical garment must be linked to a persistent Garment Identity. For new-to-SuiSakhi garments, create the identity at intake; for existing garments, reuse the verified identity. Append an auditable Garment Care service-history event after each completed service and retain garment-level care instructions, treatment, quality result, and evidence. Package/bag records never replace this identity.

Launch-time garment-care guidance uses centrally governed, versioned Knowledge Cards. Where material and service information are available, the card should provide Customer-friendly care guidance and Partner-facing handling instructions, including suitable/unsuitable methods, temperature/steam cautions, drying/storage guidance, embellishment protection, inspection requirements, and applicable service SOP. The card/version used for a job is snapshotted in its records and Digital Garment DNA history. If a reliable card or material identification is unavailable, show that guidance is unavailable and require normal Partner inspection; do not invent a treatment recommendation.

Optional AI assistance may suggest:

- Garment/item classification
- Fabric/material suggestion
- Visible stain-region detection and possible stain class
- Existing-damage indicators
- Care recommendations from approved Knowledge Card context
- Risk warnings and possible specialist capability
- An indicative price range where approved

AI output is advisory. Record model/version/confidence when available; allow Partner correction; require Partner inspection and Customer consent where the existing rules require them. AI must not independently approve treatment, override a care card, guarantee stain removal, change an accepted quote, move custody, or authorize payment/settlement. AI availability is optional and does not gate Digital Garment DNA, curated Knowledge Cards, or Pilot acceptance.

## 30. Developer Implementation Instructions

Before coding:

1. Inspect the existing Order, Partner, Delivery, Garment DNA, Payment, and Settlement architecture.
2. Identify every one-order-one-partner assumption.
3. Identify every one-garment-one-service assumption.
4. Identify any status field that currently mixes order, job, payment, or delivery state.
5. Propose additive, backward-compatible schema changes.
6. Define enums and legal transition matrices before UI wiring.
7. Reuse the Common Partner Workspace and common reason/notification system.
8. Implement manual-first identity/custody; do not require QR for Pilot.
9. Implement immutable Quote Versions and consent before treatment changes.
10. Implement server-authoritative pricing and settlement calculations.
11. Use a feature flag for optional AI assistance only; multi-Partner allocation and sequential services are required Pilot capabilities and cannot be disabled to claim Pilot acceptance.
12. Preserve existing Tailoring, Catalogue, Measurement, Partner, and Order flows.

### 30.1 Implementation workstreams

These are engineering workstreams for planning and dependency management, not feature-release phases. Every Pilot acceptance requirement in Section 31 applies before Pilot approval, including multi-Partner fulfilment, sequential services, Digital Garment DNA, launch-time Knowledge Cards, payment allocation, and weekly settlement controls.

- **Workstream A — Domain records and governance:** service catalogue, six groups, Knowledge Cards, pricing versions, identity/package separation, explicit state machines, and access rules.
- **Workstream B — Customer intake and quotes:** itemized garment intake, estimates, saved address/slot, Parent Order, delivery groups, and immutable quote versions.
- **Workstream C — Partner operations:** allocation, accept/reject, inspection, condition evidence, quote revision, consent, processing, and quality check.
- **Workstream D — Multi-Partner custody:** different Partners across garments, sequential Partner jobs for the same garment, shipment legs, package membership, verified custody, and reassignment.
- **Workstream E — Payment and settlement:** final delivery-group invoice, gateway capture, payable ledger, provider/bank reconciliation, refunds, weekly settlement, holds, and payout idempotency.
- **Workstream F — Claims, operations, and validation:** customer/Partner/Admin/Helpdesk exceptions, claim handling, security, operational monitoring, regression, and Pilot UAT.
- **Optional capability — AI assistance:** enabled only when configured and validated; it is not a prerequisite for Knowledge Card guidance or Digital Garment DNA.

## 31. Testing and Acceptance Criteria

### 31.1 Service, knowledge, and pricing

- Exactly six primary Customer service groups are active; Group 3 is displayed as Special Treatments & Fabric Restoration.
- Admin can create/version services, Knowledge Cards, and package templates.
- Launch-time curated Knowledge Cards provide approved guidance and preserve the version used for each service.
- Per-item, per-kg, area, package, and inspection pricing calculate correctly.
- Package-priced offers still enumerate each included Garment ID.
- Platform commission is versioned/configurable, not hard-coded.
- Partner rate and Customer price remain separate.
- Taxes and logistics use applicable approved versions and are not double-counted.
- Confirmed Order rates do not change after a master-rate update.

### 31.2 Garment identity, packages, and orders

- Every physical garment has exactly one persistent Garment ID/Digital Garment DNA record.
- A package containing several garments has a separate Package ID and member list; it never creates a package-level Garment Identity.
- Package membership changes preserve each item's identity, condition, service history, and custody trail.
- First-time garments receive their own identity; existing garments reuse the verified identity.
- One Parent Order can contain multiple garments, delivery groups, and services.
- Each garment has unique condition, services, evidence, and derived status.
- Customer sees simple consolidated tracking and correct partial readiness/delivery.

### 31.3 Inspection, quote, and consent

- Original quote remains immutable; revision creates a new version.
- Customer sees old/new totals and reasons.
- Treatment cannot start when required consent is pending/rejected.
- Clarification, expiry, alternate service, and return flows work.
- Photos and consent remain linked to the garment/job/order.

### 31.4 Mandatory multi-Partner Pilot acceptance

- Different garments in one Parent Order can be independently assigned to different Partners.
- One garment can complete sequential services with at least two Partners while retaining one Garment ID and DNA history.
- The next Partner cannot start until the prior service is complete, required shipment movement is recorded, and receipt/condition custody is verified.
- Reassignment preserves full assignment history and does not duplicate the garment identity or Customer charge.
- A delay in one independent garment does not incorrectly block another delivery group.
- A sequential garment is not released, finally invoiced twice, or settled as complete before its required chain finishes.
- Both scenarios pass end-to-end using Pilot configuration and real Partner roles; schema-only or simulated allocation does not pass.
- Any exception requires an explicit business waiver with scope, customer disclosure, controls, owner, and expiry; absent a waiver, the Pilot is not accepted.

### 31.5 State machines and custody

- Service Job state contains only service-processing states.
- Payment, shipment, custody, and settlement have distinct states/event histories and are not written into Service Job status.
- Parent Order/customer labels are derived and do not replace source state.
- Manual custody works without QR.
- Shipment dispatch does not equal receipt or custody transfer.
- Receiving confirmation/condition is required.
- Duplicate events are rejected/idempotent.
- Package content mismatch, damage, transfer failure, and lost-item flows work.
- Optional QR/barcode can reference existing garment/package identities without creating new ones.

### 31.6 Payment, ledger, reconciliation, and settlement

- Final payment requests appear only after all delivery-group services are complete; payment can be provider-verified before dispatch or recorded by the delivery Partner at handover.
- Partner-collected payment is auditable and remains pending manual reconciliation; it does not trigger provider-capture allocations or Partner settlement by itself.
- A sequential garment chain produces one consolidated accepted charge, not a charge per Partner stage.
- Payment uses the latest accepted/final quote and provider-verified capture.
- Payment failure blocks dispatch safely.
- Customer charges, Partner payables, platform commission, logistics, tax, gateway fee, refunds, and adjustments reconcile without double-counting.
- The worked example totals ₹1,155 captured and reconciles to Partner A ₹480, Partner B ₹320, logistics ₹100, illustrative tax ₹55, net platform commission ₹176.90, and gateway cost ₹23.10.
- Multi-Partner allocations sum correctly without duplicate Customer charges.
- Unavailable gateway funds, unmatched reconciliation, disputed amounts, and claim holds are excluded from payout and remain visibly pending/held.
- Eligible Partner amounts enter a weekly settlement cycle only once and require valid Partner payout onboarding.
- Payout failure/reversal and refund-after-payout create linked adjustment entries without rewriting history.
- The live MoR, provider, fee, tax, invoice, and settlement configuration has Finance/Legal approval.

### 31.7 Exceptions and claims

- Cancellation at each lifecycle stage applies the correct policy.
- Partner rejection and reassignment work.
- Failed pickup/delivery can be rescheduled.
- Damage/loss claim links all evidence and custody history.
- Claims can hold affected ledger entries without blocking unrelated valid delivery groups.

### 31.8 Security and regression

- Partners cannot access each other's jobs or payable records.
- Customers cannot access unrelated orders or garment histories.
- Client cannot alter server-calculated price, payment allocation, or payout.
- Existing Partner Workspace remains functional.
- Existing Orders, Delivery, Helpdesk, Payments, and Notifications remain functional.
- `flutter analyze` produces no new issue.
- Focused tests and full regression pass.

## 32. Definition of Done

The Garment Care module is implementation-ready and Pilot-ready when:

- [ ] Exactly six Customer-facing service groups are configured, with Group 3 named Special Treatments & Fabric Restoration.
- [ ] Central service, Knowledge Card, package, pricing, tax, fee, and Partner rate versions work.
- [ ] One persistent Garment Identity/Digital Garment DNA record exists per physical garment.
- [ ] Package/bag identity is separate and package contents retain individual garment identities.
- [ ] Parent Order, delivery-group, and item-level records work.
- [ ] Multi-item and mandatory multi-Partner assignments work end to end.
- [ ] Same-garment sequential services across Partners work with verified custody handovers.
- [ ] Service Job, payment, shipment, custody, and settlement state machines are separate.
- [ ] Condition assessment, evidence, quote versioning, and Customer consent work.
- [ ] Launch-time curated garment-care Knowledge Cards are available; optional AI remains advisory.
- [ ] Manual-first custody works without QR.
- [ ] Final invoice appears after all services complete, and payment is recorded either before dispatch or by the Partner at handover.
- [ ] Payment allocation, Partner payable ledger, gateway/bank reconciliation, and weekly settlement work.
- [ ] Cancellation, rejection, failure, refund, and claim flows work.
- [ ] Customer tracking is simple and accurately derived from source states.
- [ ] Partner/Admin/Helpdesk access controls pass.
- [ ] MoR, gateway, invoice/tax, gateway-fee, and payout arrangements have required Finance/Legal approval.
- [ ] No Critical or High-severity defect remains open.
- [ ] Rollback/safe-disable path is documented.
- [ ] Focused and regression tests pass.

## 33. Final Architecture Decision

SuiSakhi Garment Care shall operate as:

```text
SIX GOVERNED SERVICE GROUPS + VERSIONED KNOWLEDGE CARDS
        ↓
CUSTOMER PARENT ORDER + DELIVERY GROUPS
        ↓
ONE PERMANENT DIGITAL GARMENT DNA ID PER PHYSICAL GARMENT
        ↔
SEPARATE TEMPORARY PACKAGE/BAG IDS
        ↓
PARTNER-SPECIFIC SERVICE JOBS, INCLUDING MANDATORY SEQUENTIAL MULTI-PARTNER CHAINS
        ↓
INSPECTION + IMMUTABLE QUOTE VERSIONS + CUSTOMER CONSENT
        ↓
INDEPENDENT SERVICE, SHIPMENT, AND VERIFIED CUSTODY STATE MACHINES
        ↓
FINAL DELIVERY-GROUP INVOICE + GATEWAY-CAPTURED CUSTOMER PAYMENT
        ↓
PAYMENT ALLOCATION + PARTNER PAYABLE LEDGER + RECONCILIATION
        ↓
VERIFIED DELIVERY + DIGITAL GARMENT DNA SERVICE HISTORY
        ↓
ELIGIBLE WEEKLY PARTNER SETTLEMENT
```

Manual physical tracking is mandatory for Pilot. Optional QR/barcode/RFID may enhance event capture without changing garment identity, package identity, custody, order, payment, or settlement architecture. Launch-time curated garment-care knowledge guidance and Digital Garment DNA are core capabilities. AI assistance is optional and advisory.

## 34. Document Status

```text
Architecture Version: 1.5 Review Draft
Baseline: SuiSakhi Garment Care Architecture v1.4 FINAL
Customer UI: Defined for design/development
Garment Care Partner UI: Defined for design/development
Admin/Helpdesk UI: Defined for design/development
Service catalogue: Exactly six groups; Group 3 renamed
Garment identity and Digital Garment DNA: Core at launch
Package/bag identity: Separate from physical garment identity
Pricing/Inspection/Consent: Defined; commission basis and actual tax terms require approval
Multi-Partner/Custody: Mandatory for Pilot acceptance
Service/Payment/Shipment/Custody/Settlement states: Separate
Payment/Settlement: Gateway funds flow, Partner payable ledger, weekly settlement, and reconciliation defined; MoR/provider terms require approval
Launch Knowledge Guidance: Curated Knowledge Cards required
AI Assistance: Optional and advisory
Code changes: Not authorized or included in this document revision
Git deployment/push: Not authorized
```

---

## 35. Business Decisions Requiring Approval

The v1.5 architecture resolves the domain model and Pilot acceptance requirements. These commercial/legal/configuration decisions remain open and must be approved before live payment integration:

1. **Merchant of Record and seller:** Name the contracting seller/MoR for each Garment Care service model and confirm whose name appears on the Customer invoice/receipt and who owns billing, refund, chargeback, and tax-document responsibilities.
2. **Payment provider and permitted funds flow:** Select the provider/account model and confirm partner onboarding/KYC, marketplace collection, delayed/held transfers, multi-recipient transfers, refunds/reversals, webhook events, reconciliation exports, and weekly settlement capability under the executed provider contract.
3. **Commission basis:** Confirm whether the initial 20% commission applies to pre-tax service subtotal after discounts and excludes logistics, as used in the worked example, or approve another versioned basis.
4. **Tax and invoicing:** Finance/tax adviser to confirm the actual service/logistics tax bases, tax rates, invoice issuer, Partner tax documents/withholding where applicable, and treatment of platform commission and gateway-fee taxes. The worked example's ₹55 tax is illustrative only.
5. **Gateway-fee allocation:** Confirm whether the platform absorbs gateway fees, Partners share them under contract, or another approved allocation applies. The example has the platform absorb the fee and never adds it again to the Customer charge.
6. **Weekly settlement schedule and holds:** Approve weekly cutoff/processing day, minimum payout threshold if any, treatment of gateway settlement delays, hold/release authority, and any post-delivery claim window/holdback rule.
7. **Logistics economics:** Confirm whether pickup/drop charges are pass-through amounts, include a platform margin, or are bundled; define rates for failed/repeated attempts and Partner-fulfilled versus Delivery-Partner-fulfilled legs.
8. **Sequential-service exceptions:** Multi-Partner fulfilment is mandatory for Pilot. Any exception requires a written business waiver with affected services, Customer disclosure, compensating operational controls, accountable owner, and expiry/review date.

Until decisions 1–6 are approved and reflected in the provider contract/configuration, payment and settlement sections are an implementation architecture, not authorization to collect, pool, retain, or distribute live funds.

---

## Change Summary from v1.4

- Clarified gateway funds flow, Partner payable accounting, weekly settlement, reconciliation, and MoR dependency.
- Separated permanent physical garment identity from temporary package/bag identity.
- Removed payment, shipment, custody, and settlement progression from Service Job status.
- Defined payment, settlement, custody, and final-delivery gates for a garment with sequential Partner services.
- Added a fully reconciled illustrative financial example with no gateway-fee or logistics double-counting.
- Made different-Partner and sequential multi-Partner scenarios mandatory Pilot acceptance criteria unless an explicit business waiver is approved.
- Made Digital Garment DNA and curated Knowledge Cards core launch capabilities; AI remains optional and advisory without artificial feature-phase labels.
- Renamed Customer Group 3 to Special Treatments & Fabric Restoration while retaining exactly six primary service groups.
- Preserved other v1.4 requirements, including central pricing governance, inspection/consent, manual-first custody, weekly Partner settlement, claims, access control, and regression acceptance.
