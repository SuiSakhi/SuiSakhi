# UAT catalogue restoration audit

## Restoration completed

The 15 approved designs were restored to UAT for browsing. All 38 preview links
were verified, and 23 original files have no download tokens. The two paid
designs are blocked from checkout by the deployed UAT Firestore rules.
Designer ownership remains pending verified mapping. Production was unchanged.

## Original audit

The customer screen queries approved, published records in the UAT `designs`
collection. That collection had zero published records. Private staging
contains 15 approved source designs and two separately classified legacy templates.

| Source designer label | Designs | Commercial type | Approved charge |
| --- | --- | --- | --- |
| new Catalog Test | Coat | Paid | INR 52 |
| Naft Design | Designer Top | Paid | INR 29 |
| Samiksha | 13 designs | Free | INR 0 |

The source designer profiles exist in the development project. No matching UAT
designer profiles were found. The two paid source records have no royalty rule
ID. The staged source files and their ownership metadata remain private.

The attempted UAT publication was rejected by automatic approval review because
it would create persistent published records and customer preview assets with
unresolved ownership and possible financial implications. No publication or
asset copy was performed by that attempt. A later explicitly approved UAT-only
preview restoration completed with paid checkout blocked.

Before publishing, identify verified UAT designer profiles or explicitly approve
a UAT-only test ownership arrangement and how paid orders and royalties should
be handled. Preserve original ownership and consent records in private staging.
Customer previews can use the existing app's tokenized preview format, whose
links grant access to anyone holding them. Original source files should remain
private. Production is outside this restoration.

The read-only audit is available from the repository root using
`node tools/migrations/audit-uat-catalogue.cjs` with an authorized gcloud session.
