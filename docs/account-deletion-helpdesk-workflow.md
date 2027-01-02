# Account deletion requests through Helpdesk

## Current workflow

The production app's Customer and Partner Privacy & Security screens provide an
account deletion request and the external contact address
`connect@suisakhi.com`. Submitting the in-app request creates a regular
`support_tickets` record with category `Account Deletion Request`, the signed-in
Firebase UID, status `Open`, and team `customer_support`. The existing Helpdesk
inbox can assign, reply to, resolve, or close that ticket. The customer can see
the reference and status in the Privacy & Security screen.

This is request intake and tracking only. It does not delete the Firebase Auth
user, Firestore documents, Storage objects, order history, or third-party data.
Do not mark a request complete until the authorized Helpdesk/Admin operator has
verified identity, performed the approved erasure steps, addressed processors,
and recorded any justified retention in the ticket.

## Scope to review for each request

Review the account's sign-in identity, profile and contact details, saved
addresses and preferences, and user-provided uploads. Erase data that is no
longer needed for the service and is not subject to a lawful retention or
preservation requirement. Check linked customer and partner roles, related
orders, measurements, photos/audio, support requests, and copies held by service
providers before closing the request.

Potentially retained records include order and payment evidence, tax/accounting
records, complaints and safety cases, fraud/security records, audit evidence,
and records needed for an open dispute or legal hold. Keep retained data
restricted to its retention purpose and erase it when that purpose and any
applicable statutory period end. A retention exception should state the record
class, reason/legal basis, and its applicable end date or review date in the
Helpdesk response.

The local CA-approved materials reviewed for this change do not provide numeric
retention periods for these account-deletion record classes. Do not infer a
single retention period for all records or use a placeholder as an approved
period. The CA-approved schedule must supply those periods before Helpdesk can
give a numeric answer for a retained record.

The final Digital Personal Data Protection Rules, 2025 were published on
13 November 2025. Rules 3 and 5–16, including Rule 8, are scheduled to commence
18 months after publication (13 May 2027). Rule 8(3) then specifies at least
one year for the personal data and processing logs covered by its Seventh
Schedule purposes, subject to longer legal retention. This is not a blanket
one-year rule for every record class and is not described in the app as a
currently effective universal period. The CA should confirm its scope and map
all record classes before the effective date.

## Response target

The app sets an operational target to acknowledge a request within 2 business
days and complete data eligible for deletion within 30 calendar days after
identity verification. The target is subject to active service/payment matters
and lawful retention. Helpdesk should state any exception and expected next
update in the ticket. This target is an operational service target, not a
statutory deadline or a claim that every associated record is deleted within
30 days.

## Safety and verification

- Use the signed-in UID on an in-app request to locate the account. For email
  requests, use an approved identity-verification method before erasing data.
- Never request or store a password, OTP, payment card number, or other
  unnecessary credential in the ticket.
- Check for active orders, unpaid balances, refunds, complaints, disputes, and
  preservation requirements. Explain any delay or retained record in the
  Helpdesk response.
- Preserve the existing order and payment history unless an approved record
  schedule says it can be erased or anonymized.
- Record completion only after the approved deletion checklist and any
  processor deletion requests have been verified.

## Rollback

Revert the account-deletion category, Privacy & Security card, and ticket
reference display in source, then redeploy the affected app and callable/rules
changes. Tickets already created remain in `support_tickets` and must be
handled or migrated deliberately; rollback must not delete them.

## Release checks still required

The source change is not a deployment. Deploy the callable/rules change only
after Firebase CLI authentication is restored and `suisakhi-prod` is
re-verified. Build and release the Android app using the production Play upload
signing configuration. The public account-deletion page is now available at
https://www.mummasnest.com/suisakhi/delete-account/ and can be used as the
Google Play account-deletion URL. This page and the Helpdesk intake do not
perform the actual erasure; fulfillment still requires the approved executor
or a completed, auditable manual process.
