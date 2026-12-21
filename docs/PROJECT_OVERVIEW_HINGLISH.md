# Nimmy: project ka poora practical guide

**Purple AI update:** aapka uploaded 3D character ab web HUD/Studio aur Android
companion flow mein integrated hai. Master Control → **Purple AI companion**
se 3D screen khulti hai. Chhote bubbles isi model ka portrait use karte hain.
[Model details aur file dictionary](PURPLE_AI_COMPANION.md) aur
[is revision ke checks](evidence/2026-12-11-purple-companion/README.md) available
hain. Naye APK ka hosted build/signature aur downloaded files verify ho gaye
hain; purane APK mein yeh model aur direct-Home changes nahi hain.

**Status: 11 December 2026 — source
`91bceb2d82be7b7bf6b1dc3e0a49ea2d83746dac`.** General workflow ke saare saat jobs,
gateway checks, clean Android analyzer, native checks aur **436 Flutter tests**
pass hain. Android debug APK pehli attempt mein **314 seconds** mein bana;
hosted v2 signature verification aur downloaded artifact/model checks pass
hain. Live cloud, actual phone behavior aur poora roadmap alag acceptance
steps hain.

Exact proof [current evidence](evidence/2026-12-11-purple-companion/README.md)
aur [dated audit](PROJECT_AUDIT_2026-12-11.md) mein hai.

## 1. Project kya hai aur kyun banaya ja raha hai?

Nimmy ek personal Android assistant hai jahan aap text, voice aur normal forms
se apna kaam manage kar sakte ho: tasks, projects, goals, habits, reminders,
calendar, notes aur memory. AI conversation is workspace ke saath available
capability hai; uske liye configured provider ya authenticated gateway chahiye.

Maqsad daily information aur actions ko ek jagah lana hai. Action ka review aur
actual result visible rehna chahiye. Saved reminder ka matlab
record save hua; phone ne notification dikhaya, yeh alag result hai.

## 2. Repository mein kaunsa part kya karta hai?

| Folder | Seedha matlab |
| --- | --- |
| `apps/mobile` | Flutter screens, owner workspace, Dart services, Android native bridges aur mobile tests. |
| `apps/web` | Next.js browser workspace, chat client, API proxy aur Paper notes flow. Browser sign-in/refresh abhi incomplete hai. |
| `services/ai-brain` | Full FastAPI backend: reasoning, proposals, approved tools, audit, memory aur SQLite records. |
| `services/nimmy-cloud-gateway` | Stateless authenticated general-chat gateway; remote tool actions ka authority nahi deta. |
| `services/voice-agent` | Full backend ke liye LiveKit voice transport; actual server configuration chahiye. |
| `services/gateway`, `services/performance` | Optional Go proxy/prototype aur Rust computation helpers; successful compilation integration ka proof nahi hai. |
| `database`, `tools/wakeword` | Cloud schema/ownership tests aur experimental wake-model training/evaluation. |
| `packages/companion-viewer`, `tools/companion` | Purple AI ka offline renderer bundle, model optimization, portraits aur asset verification. |
| `scripts`, workflows, `docs`, `releases` | Builds, checks, delivery rules, explanations aur revision-specific evidence. |

## 3. App kaam kaise karta hai?

**App kholne par:** configuration aur identity load hoti hai, current owner ka
encrypted local vault khulta hai, phir controller aur services bante hain.
Account change par purane callbacks invalidate hote hain.
App seedha Home par khulta hai; repeat intro ya alag Nimmy password nahi hai.
Optional app lock default off hai. Settings se enable karne par existing phone
PIN/biometric use hota hai. Foreground mein wapas aane par current native
session verify hota hai; microphone apne aap start nahi hota.
Supabase cloud login ek alag account step hai. Sign-up ke baad session na mile
to app Sign In par rehta hai, email rakhta hai aur password clear karta hai.
Confirmation email aaye to link kholo, phir Nimmy mein wapas sign in karo.

**Form se save:** app input capture karke save result ka wait karta hai.
Duplicate tap blocked hota hai. Failure par draft aur error rehte hain;
successful result ke baad hi saved bataya jata hai.

**AI se action:** supported command ka exact proposal review hota hai.
Full backend approval ko usi proposal
aur one-use token se bind karke execute karta hai. Retry committed action ka
result recover kar sakta hai; naye arguments ko purani approval nahi milti.

**General chat:** chat-only mode bounded user/assistant history aur current
owner token bhejta hai. Private tasks, calendar, memory aur action transcripts
is request mein nahi jaate. Gateway owner verify karke configured model se
text reply leta hai. Yeh full AI Brain ke automation endpoints ka replacement
nahi hai.

**Voice:** wake classifier experimental hai. Verified contract foreground,
unlocked owner aur explicit activation tak hai. Wake phrase sunna identity
verification ya action approval nahi hai.

## 4. Data kahan save hota hai? Teen alag stores

| Main store | Kya rakhta hai | Current boundary |
| --- | --- | --- |
| Android encrypted Hive vault | Owner-local productivity records, notes/memory aur related app data. | Phone workspace; Android notes memory records hain. |
| Full AI Brain SQLite | Server-side records, proposals, action results aur audit. | Web Paper notes ka backend path yahan se juda hai. |
| Supabase/PostgreSQL | Cloud product schema, profiles aur row-ownership policies. | Migration tests pass; live deployment aur complete sync alag gates hain. |

Complete universal sync abhi nahi hai. Mobile
record sync paused hai; Supabase login se local records automatically upload
nahi hote. Chat-only gateway stateless hai. Isliye “AI configured” aur “records
cloud mein synced” ko ek status mat samjho.

## 5. Master Control: sab controls kahan milenge?

**Home → Master Control** ya **More → Master Control** kholo. Directory mein
**23 entries aur six groups** hain:

| Group | Entries |
| --- | --- |
| AI & voice — 4 | Talk/chat, AI connections, LiveKit voice, Recordings. |
| Planning — 7 | Tasks, Projects, Goals, Habits, Missions, Calendar, Reminders. |
| Knowledge — 2 | Memory, Notes. |
| Device & tools — 5 | Purple AI companion, Bubble Studio, Permissions, Messages, App launcher. |
| Automation & activity — 3 | Automations, Analytics, Activity log. |
| Account & settings — 2 | Account, Settings. |

Search aliases jaise `kaam`, `yaad`, `aadat`, `awaaz`, `wake` aur `API key`
samajhta hai. Module search private records read/upload nahi karta.
Projects/Goals/Habits apne actual tab par khulte hain.
Back se search text bacha rehta hai. Direct entry par previous page na ho to
Home button milta hai.

Panel se spoken replies, in-app bubble aur wake preference actually persist
hote hain; pending/failure dikhte hain. **Stop current AI request** us interaction
ko cancel karta hai. Mic, TTS, recording ya already committed action ko global
stop/undo karne ka claim nahi hai.

LiveKit aur Automations full-backend setup maangte hain; chat-only/unconfigured
mode mein unavailable hain. Messages SMS draft kholta hai; final send SMS app
mein hota hai. Launcher Calendar, Clock aur Settings tak supported hai.
Recordings screen chhodne/pause hone par current recorder rukta hai.
Exact rules: [MASTER_CONTROL.md](MASTER_CONTROL.md).

## 6. Important function dictionary

| Function/component | Simple meaning |
| --- | --- |
| `AppBootstrap` | Current owner ka repository, controller aur service context banata hai. |
| `ProductivityTab.fromQuery` | Route query se Tasks/Projects/Goals/Habits select karta hai; unknown value Tasks kholta hai. |
| `NimmyController.submitCommand` | User text ko local intent ya allowed AI path tak coordinate karta hai. |
| `confirmPending` | Wahi reviewed proposal confirm karta hai; unrelated pending action nahi. |
| `saveNote` | Typed note ka dedicated save, shared chat confirmation se independent. |
| `createTask/createProject/createGoal/createHabit` | Form input se records banate aur result return karte hain. |
| `toggleTaskCompletion/toggleHabitToday` | Completion update karte hain; uncheck par timestamp clear hota hai. |
| `cancelActiveInteraction` | Active request invalidate karta hai; late AI result ignore hota hai. |
| `invalidateOwnerSession` | Closing owner ke stale operations rokta hai. |
| `AuthService` | Sign-in, restored/refreshed credentials aur sign-out lifecycle sambhalta hai. |
| `signUp` / `SignUpOutcome` | Saved login session aur pending email confirmation ko alag result deta hai. |
| `OwnerLockService.suspend/resume` | App background hote hi private access rokta; return par native session dobara check karta hai. |
| `setAppLockEnabled` | Settings ka optional lock existing phone verification se change karta hai. |
| `bindOwnerTransitionCleanup` | Identity transition complete hone se pehle old reminder authority cleanup await karta hai. |
| `CompanionSettingsController` | Effective companion/voice preferences persist karta aur errors deta hai. |
| `CompanionViewController` | Android 3D view ko real app state aur rotate/zoom/reset commands deta; exit par dispose karta hai. |
| `createPurpleCompanion` | Web aur offline viewer ka shared model loader, camera, motion aur cleanup banata hai. |
| `NativeReminderScheduler` | Owner-bound schedule/cancel aur eligible future reminders ki startup reconciliation karta hai. |
| `ReminderAuthority` / `ReminderAlarms` | Owner, session epoch, reminder aur revision validate karke delivery allow/reject karte hain. |
| `NimmyStore` | Full backend ke owner-scoped SQLite records aur transactions sambhalta hai. |
| Web `api.ts` / `paperNotes.ts` | Response/cancellation validate karte aur reviewed note-save lifecycle chalate hain. |
| `public_configuration` | Cloud APK ke allowed public inputs validate karta; server secrets client mein nahi daalta. |

“Configured” capability batata hai; live provider health nahi. Detailed paths
[technical dictionary](PROJECT_GUIDE.md#5-function-and-responsibility-dictionary)
mein hain.

## 7. Is upgrade ne kya fix kiya?

Master Control, real tab links, Back/search restoration aur narrow Home layout
add/fix hue. Note saves ab unrelated chat action confirm nahi karte. Productivity
forms storage result await karte, double submit rokte aur failure par draft
rakhte hain. Reopened tasks aur unchecked habits stale completion date clear
karte hain.

Auth refreshed credentials persist karta, stale events rokta aur cleanup retry
deta hai. Web cancellation/auth errors sahi classify hote hain. Paper notes
actual backend review/execution use karte hain; malformed response success nahi banta.

Backend auth/error handling, bounded rate-limit storage, model thought filtering,
voice message validation, SQL ownership policies aur real migration CI improve
hue. Cloud-build inputs aur missing container wiring add hue. Rust audio ke
negative full-scale numeric overflow ko fix kiya gaya.

Reminders ab owner/session/revision se bound hain. Account transition purani
authority revoke karta hai. Startup restore ke liye saved flag ke saath matching
native accepted time bhi chahiye; cancelled alarm stale record se recreate
nahi hota. Old unconfirmed reminders ko reschedule karna pad sakta hai. Native
metadata mein title/body nahi, lekin Android PendingIntent/notification mein
text ho sakta hai. [Reminder contract](REMINDER_OWNERSHIP.md) OS boundaries batata hai.

## 8. Kitna kaam hua, aur kya actually test hua?

`91bceb2` ke [source snapshot](evidence/2026-12-11-purple-companion/final-source-inventory.json)
mein **748 tracked files** aur `d813114` ke comparison mein **110 changed paths**
hain. Ismein code, tests, assets, tools aur documentation sab shamil hain. Yeh
size/change counts hain; completion percentage nahi.

| Hosted check | Verified result |
| --- | --- |
| Android analyzer / Flutter | Clean analyzer; **436 tests passed**. |
| Native wake/audio | **47 host checks** passed; actual phone behavior ka proof nahi. |
| Java native policies | Reminder **16 cases / 150 assertions**, companion **112 assertions**, owner access **8 cases / 62 assertions** passed. |
| AI Brain / stateless gateway | **231 / 97 tests passed**. |
| Web | **55 tests**, lint aur Next.js/TypeScript production build passed. |
| Real browser / offline viewer | **12 browser checks**, **10 bridge tests**, aur complete offline viewer check **VERIFIED**; actual GLB software-WebGL mein render hua. |
| Voice / Rust / Go | **26 / 13 tests**; Go compiled, test files nahi. |
| Database / Compose | Migrations, four static checks, two-owner/anonymous RLS passed; Compose configuration valid, images started nahi. |
| Gateway build/probe helpers | **10 cloud-config aur 9 probe cases passed**. |
| Android build helpers | **12 cases passed**. |
| Android artifact | Pehli build attempt **314 seconds** mein pass; hosted `apksigner` v2, downloaded integrity aur packaged companion assets verified. |

Counts overall completion score nahi hain. Host tests phone ke microphone ya notification delivery ka
proof nahi hain. Live owner login/model reply, reboot/Doze, permission denial,
account switching aur recording behavior ko device/integration evidence chahiye.

**Naya APK:** Android run
[`48750371435`](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435) ka
[APK archive download](https://github.com/Mannish2323/Nimmy/actions/runs/48750371435/artifacts/16503831115)
available hai. Yeh **local-mode PR debug artifact** hai: cloud AI configured
nahi, live provider tested nahi, promoted release nahi. Recorded expiry
**18 December 2026, 14:41:04 IST (09:11:04 UTC)** hai.

APK **272,723,659 bytes** ka hai; SHA-256
`9429875ffc51b3629964dd356ff48725645e8f499de1fb2ec86eb0048d06206e`
CI ke record se match karta hai. Downloaded APK ke saare **9 packaged
companion/viewer/Flutter portrait files** source se byte-match hue. Signature
hosted `apksigner` ne v2 se verify ki; local inspection ne bytes aur public
certificate metadata check kiya, local signature tool nahi chalaya.

**Purane app ka data sambhal kar rakho.** Naya signer recorded 1.2.0/1.1 previews
aur `cf63379` APK se extracted certificate se alag hai, isliye unke upar normal
in-place update supported nahi. Valuable local data wale purane app ko sirf
yeh build try karne ke liye uninstall mat karo; supported data migration abhi
verify nahi hui. Physical installation, phone STT/TTS, wake aur live cloud
conversation ke acceptance checks abhi baaki hain.

**Historical checkpoint — 11 December 2026, `cf63379`:** 395 Flutter tests aur
uska debug build pass tha; us snapshot mein 678 tracked files aur `c40b4d5` se
120 changed paths the. Uske
[purane APK archive](https://github.com/Mannish2323/Nimmy/actions/runs/48711187077/artifacts/16486488012)
mein `app-debug.apk` hai, lekin Purple AI aur direct Home nahi. Yeh local-mode PR
debug artifact hai, promoted release nahi, aur recorded expiry 18 December 2026
hai. Uski signature validity, in-place update compatibility aur physical
installation independently verified nahi hain. Purane hash/source records
[historical evidence](evidence/2026-12-11-project-upgrade/README.md) mein hain;
archive hash aur APK hash alag hain.

## 9. Ab kitna baaki hai, aur kis order mein karna hai?

1. **Live chat aur phone baseline:** actual gateway URL, owner authentication,
   chosen model response, wrong-owner rejection, retry/cancel aur phone usage verify karo.
2. **Reminder lifecycle:** owner switch, channel denial aur actual delivery test
   karo; autonomous reboot/timezone recovery aur recurring next-alarm scheduling abhi absent hain.
3. **Durable data:** export/restore aur deletion complete karo, phir outbox,
   revisions, tombstones aur conflict review wala sync. Purana adapter simply on karna sufficient nahi.
4. **Web identity aur audio jobs:** real sign-in/refresh/logout, background
   recording/transcription aur restart-safe retention finish karo. Container startup bhi verify karo.
5. **Remaining intelligence:** durable automation worker, authorized integrations,
   source-grounded research/files, retrieval evaluation aur calendar-aware planning complete karo.
6. **Daily-use release:** signing/update plan, physical-device matrix aur seven-day
   owner-use report ke baad release acceptance decide karo.

Is source ke software checks, APK build, hosted signature aur downloaded
artifact checks pass hain; physical/live acceptance aur poora roadmap abhi
**IN_PROGRESS** hain.
Exact finish date ya percentage dene ke liye agreed release scope, working
deployment aur target phone evidence chahiye.

## 10. Kaunsa document kab kholna hai?

Architecture/functions ke liye [PROJECT_GUIDE](PROJECT_GUIDE.md), fixes/gaps ke
liye [AUDIT](PROJECT_AUDIT_2026-12-11.md), daily navigation ke liye
[MASTER_CONTROL](MASTER_CONTROL.md), aur reminder ownership/recovery ke liye
[REMINDER_OWNERSHIP](REMINDER_OWNERSHIP.md) kholo. Test/build proof ka source
[current evidence](evidence/2026-12-11-purple-companion/README.md) hai. Purane
downloaded APK mein naye source changes apne aap nahi aa jaate.
