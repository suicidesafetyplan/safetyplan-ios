# How the iOS app is built

SwiftUI, iOS 17 and later, Swift 6. Every type is on the main actor unless it says `nonisolated`. Warnings are errors. The old app (1.6) is in the history, at commit `dcc67ef`.

## Folders

| Folder | What's in it |
|---|---|
| `SafetyPlan/App` | Launch, `AppModel`, `AppRouter`, the three tabs, the shortcuts on the app icon |
| `SafetyPlan/Core` | Everything without a screen: `Plan`, `Share` (shared text and PDF), `LegacyImport`, `Crisis`, `Dialing`, `Guide`, `Settings` |
| `SafetyPlan/Design` | Colors, type, cards, buttons, chips, the contact row, `LinkButton` and `WritingField` |
| `SafetyPlan/Features` | One folder per screen group: `Plan` (with the editors and instructions), `Share`, `Crisis` (with the country list), `Guide`, `Setup` |
| `SafetyPlan/Resources` | Assets, privacy manifest, `lines.json` (hotlines), `time-zones.json`, generated text |
| `SafetyPlanTests` | Unit tests |
| `shared` | Text, Guide pages and test data used by both apps |
| `Packages/LegacyRealm` | Realm 10.48.1, only for reading old plans |

Xcode follows the folders: a new file needs no change to the project.

## Build and test

```
tools/build
tools/test
tools/test -only-testing:SafetyPlanTests/PlanStoreTests
```

Both use the iPhone 17 simulator and wait for its lock. They print errors and the path of the full log.

To run with a clean plan that touches nothing else (debug builds only):

```
xcrun simctl launch --terminate-running-process <simulator> com.moodtools.safetyplan -spStore <name>
```

Add `-spPhone` to show Call and Text buttons, which the simulator otherwise hides because it has no phone. Everything is then under `Application Support/TestStores/<name>/`. Put an old database from `shared/fixtures/realm/` in `Documents/default.realm` there, and old settings in the defaults suite `sp-test-<name>`, to try an update.

Also only with `-spStore`: `-spOpen plan`, `guide`, `crisis` or `setup` starts there, `-sp2.setup 4` sets the setup step, `-spPage coping` opens a Guide page, `-spEdit contacts` opens an editor. `-spEnd` shows the end of a page.

## What screens use

Get the model with `@Environment(AppModel.self) private var model`.

| Need | Use |
|---|---|
| Read the plan | `model.plan.items(in: .coping)`, `.plan.other`, `.contactsWithNumber` |
| Change it (saved at once) | `add`, `update`, `delete`, `move`, `setItems(_:in:)` for an editor with Save, `setOther` |
| Saving failed | `model.plan.hasUnsavedChanges`, `retrySave()`. The words stay on screen |
| Tell the person something once | `model.plan.notice` (`.backupUsed`, `.lost`), then set it to nil |
| Old plan partly unreadable | `model.oldPlanIsIncomplete`, `retryOldPlan()` |
| Half-written text | `model.drafts[.section(.coping)]`, `.other`, `.setup(…)`, `.setupOther`. Set to nil on Save and on Cancel |
| Export | `PlanTransfer.export(_:)` gives a file to share, `cleanUp()` afterwards |
| Import | `PlanTransfer.read(_:)` checks a file and changes nothing. Then `model.plan.add(_:)` or `replace(with:)` |
| Bring back a replaced plan | `model.plan.replacedPlans` (all of them), `restore(_:)` |
| Setup | `model.showsSetup`, `model.offersSetup` (the row on Plan), `closeSetup(_:)`, `SetupFlow` (steps, saving as you go), `model.settings.setup`, `.setupRowRemoved` |
| Crisis numbers | `model.crisis.help`: `emergency`, `main`, `text`, `others`, `showsFindAHelpline`. `cards` groups them for the screen: "Call 988" and "Text 988" share one |
| Choose a country | `model.crisis.countryChoices()`, `choose(_:)`, `CrisisModel.name(of:)` |
| "Are you in Spain?" | `model.crisis.suggestedCountry`, `answerSuggestion(_:switchTo:)` |
| Opening hours | `CrisisHours.display(line.hours)` |
| Call or text a contact | `PhoneNumber.callURL(item.phone)`, `textURL(item.phone)`. Nil: show the number with Copy |
| Tabs, links, opened files | `model.router.tab`, `.openedFile`, `model.open(url)`. Links and icon shortcuts all go through `open`, which closes what is in front |
| Section names, questions, examples, icons | `PlanPart.allCases` |
| Open something over Plan | `model.router.planSheet = .edit(.section(.coping))`, `.share`, `.instructions` |
| Open setup | `model.router.opensSetup = true` |
| A call, text, chat, Maps or web button | `LinkButton`. It opens the link at once and says so if the system can't |
| A field for the person's own words | `WritingField`. It handles Return itself: with `TextField`, letters typed right after Return are lost. Contacts use it too, through `ContactField` |
| A contact with Call and Text | `ContactRow(contact:)`. It opens the link at once: the system asks before a call |
| Text by a key made in code | `localized("section.\(name).title")`, with values after it |
| A phone number inside a sentence | `number.asNumber`, or right-to-left languages mix up its groups |

Crisis rules the screens must keep:
- `emergency` can be empty. The first entry is the main button.
- `others` always show who a line is for (`audience`). If `isDialedByHand`, show the number with Copy and no Call button.
- Never build a number or a country fallback in a view. `CrisisResolver` decides.

## Storage

`Application Support/SafetyPlan/`: `plan.json`, `plan.backup.json` (the save before), `replaced-….json`, `damaged-….json`, `drafts.json`, `import.json` (what was imported), `opening-old-plan` (only while the old database is being opened). `PlanFile` reads and writes the plan; the export is the same format. Files are written beside the old one, checked, then swapped in. A file that can't be read is never written over.

Settings are in UserDefaults under keys starting with `sp2.`. Never write any other key: the old app's are still there.

## Old plans

`LegacyImporter` runs at each launch until it succeeds. It reads old UserDefaults keys and a copy of `Documents/default.realm`, and never changes either. It marks itself done only after reading the new plan back from the disk and comparing the words. A database that stopped the app twice is skipped for five launches. Before the first unlock after a restart, files can't be read and UserDefaults looks empty: `AppModel.start` waits, and nobody is taken for a new person.

`LegacyRealmReader` is Objective-C without model classes on purpose: with Swift model classes Realm counted the rows and returned empty text.

## Text

All text is in `shared/strings/en.json` and the Guide in `shared/guide/en.json`. Add a key with a note, then:

```
python3 shared/tools/check_strings.py en
python3 shared/tools/build_strings.py --ios SafetyPlan/Resources --allow-missing
```

Use it as `Text("plan.title")` or `String(localized: "plan.title")`. Placeholders are positional and in English order: `String(format: String(localized: "crisis.call"), number)`. Never edit `Localizable.xcstrings`, `InfoPlist.xcstrings` or `guide.json` by hand.

## Hotlines

`lines.json` is a byte-for-byte copy of `WebSafetyPlan/crisis/v1/lines.json`. The app checks the website for a higher `revision` at most once a day, and uses a download only if every check in `CrisisLibrary.accept` passes.
