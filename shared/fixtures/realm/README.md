# Old iOS plans

Databases written by Realm 3.17.3, the version in Safety Plan 1.5 and 1.6 for iOS. Made-up data. They were made in the simulator by building the old Realm from `Pods` in version 1.6 (commit `dcc67ef`).

| File | What it is |
|---|---|
| `full-1.6.realm` | Written with the old app's own `RLMSafetyPlanItem`, `RLMPersonalContact` and schema version 1. 10 items and 4 contacts, with emoji, Arabic, a 30,000-character text, a repeated item, and contacts missing a name or a number |
| `edited-1.6.realm` | The same, after the old app's way of saving a section: delete every row and add them again |
| `empty-1.6.realm` | The old app was opened and never filled in |
| `nullable-columns.realm` | 12 items and 1 contact, with text columns that allow null |
| `first-schema.realm` | `RLMPersonalContact` without `safetyPlanItemTypeId`, as in the first commit that used Realm. Never released |
| `missing-column.realm`, `wrong-type.realm` | Must be refused: no `contactNumber`, and `safetyPlanItemTypeId` as text |

`RLMSafetyPlanItem.safetyPlanItemTypeId`: 1 warning sign, 2 coping, 3 reason to live, 4 place.
