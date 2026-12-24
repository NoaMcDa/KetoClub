# The web launch: what only you can do

This page is for the owner. It lists every setup step that needs your card,
your accounts or your yes. Do them in this order. Everything else is code and
is done already.

**Nothing here has been done yet.** Nothing is online.

## The money, first

| Where | What it costs | The most it can reach |
|---|---|---|
| The server's Google project (has your card) | We expect about $0 a month with few users | **$10 a month.** Then an off switch closes the server. Google counts up to a day late, so a bad month can reach about **$12.50**. An attack on that day could cost more: about $5 from one computer, and tens of dollars from many |
| The same project, in the first 90 days | Google's free trial | **$0.** Google charges nothing until you press "Activate" or "Upgrade". **Do not press it** before day 80: see "After the launch" |
| The web app's Google project (no card) | $0 | **$0, always.** After 10 GB of visits in a month the site rests until the next month |
| Claude Haiku, which reads the dishes, paid to Anthropic | $0 from a Claude Max plan's monthly credit. With no credit, about one cent for each new menu | **$5 a month**, or what you bought in advance if that is less |
| Google sign-in, App Check, GitHub | $0 | $0 |
| Apple and the stores | Not needed for the web | $0 |

The $10 is one limit for everything in the server's project together. Haiku is
not in it, because Anthropic bills it: step 8 says how to keep both under $10. The
numbers are explained in [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md),
sections 1 and 3. Nobody has seen a real bill yet.

## The steps

### 1. Protect your accounts

- **Where:** the security page of your Google, GitHub and Anthropic
  accounts.
- **Do:** turn on two-step sign-in with an app or a passkey, not SMS.
- **Cost:** free. **At most:** $0.
- **More:** [`SECURITY.md`](SECURITY.md), "The owner's tasks", 1 and 2.

### 2. Add your card at Google

- **Where:** <https://console.cloud.google.com/billing>
- **Do:** make a billing account and add the card.
- If Google offers the 90-day free trial, take it, and write down its last day.
  Do not press "Activate" or "Upgrade" before day 80 ("After the launch", below).
- **Cost:** nothing by itself. **At most:** $0 now. Step 3 makes the $10 limit
  before anything that can cost money.

### 3. Run the setup script

- **Where:** <https://console.cloud.google.com>, then the **`>_`** button at
  the top. A black window opens. Type the three lines in
  [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 6, "The one command".
- **Do:** read each step on the screen and type `yes`, or `no` to stop. You can
  run it again at any time.
- **Write down the two project names you choose.** If the window closes, open
  it again, type `cd ~/KetoClub`, then `deploy/cloud_setup.sh`, and give the
  same names.
- If Google opens a small window, press **Authorize**.
- If your card is billed in shekels, it asks how much $10 is in shekels. Type the
  number by today's rate.
- **If Google refuses to build the off switch** (step 2 on the screen, a message
  about its region, `europe-west1`), type `export FUNCTION_REGION=us-central1` and
  run the script again. From then on type that line first in **every** new black
  window. Nobody has tried this at Google yet.
- **It makes:** the $10 limit and the off switch, the database, **the emails
  that warn you**, the link to GitHub, and the web app's project with the
  contact form's database in it.
- If it stops at the contact form's database, do what it says on the screen in
  Firebase's console, and run it again. Give no card there.
- **Cost:** about $0 while nobody uses it. The emails are free until at least
  September 2027, then about 70 cents a month. **At most:** the $10 limit.

### 4. Do the list the script prints

- **Where:** GitHub, the repository's **Settings**, and
  <https://console.firebase.google.com>. The script prints each address.
- **Do:** make GitHub ask you before every upload, copy the names it prints,
  give GitHub your full name for the legal pages (under **Secrets**, not
  Variables, so that nobody else sees it there), and switch on the web app's
  hosting. If Firebase offers the **Blaze** plan
  for the web app's project, say **no**.
- The value `KETOCLUB_MAP_TILE_ALT_URLS` changes nothing now. It lets the server move
  the map to a second supplier of street pictures (CARTO) without a new upload of the
  site, if OpenStreetMap ever blocks us.
- **Cost:** free. **At most:** $0.

### 5. Turn on Google sign-in

- **Where:** <https://console.firebase.google.com>, the **server's** project,
  not the web app's.
- **Do:** [`ACCOUNTS_SETUP.md`](ACCOUNTS_SETUP.md), sections 1 and 2. Skip
  every part marked "Apple, later". Then, for the web app's values: the gear →
  **Project settings** → **Your apps** → **`</>`**. Copy the five values into
  GitHub as [`DEPLOY_WEB.md`](DEPLOY_WEB.md), section 1, lists them.
- If it offers **Identity Platform**, say **no**. It is not needed.
- This project shows the **Blaze** plan. That is normal: it is the one with your
  card. Only the web app's project must never have it.
- Firebase moves its menus from time to time. If a name here is not where we say,
  type it in the search box at the top of the page.
- **Cost:** free. **At most:** $0.

### 6. Turn on App Check

It helps the server know that a menu came from our site and not from a robot.

- **Where:** <https://www.google.com/recaptcha/admin> for a key, then
  Firebase, the server's project → **App Check** → **Apps**.
- **Do:** the **Web** line of [`ACCOUNTS_SETUP.md`](ACCOUNTS_SETUP.md),
  section 7. If Google asks which project the key belongs to, choose the
  **web app's** project, because it has no card.
- **Cost:** free for 10,000 checks a month
  ([Google's page](https://docs.cloud.google.com/recaptcha/docs/billing-information)).
  Past that the checks fail until the next month. **At most:** $0, because
  that project has no card.
- **Two weeks after the launch** it is made stricter. Claude checks the numbers
  with you and changes one line of code. Then you press the Deploy button for the
  server, as in step 11. ([`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 15.)

### 7. Make the operator password

You need it to open the review page: reports, and menus that wait for you.

- **Where:** the same black window as step 3.
- **Do:** first type `gcloud config set project` and, after a space, the
  server's project name, so that the password lands in the right project.
  Then type `openssl rand -base64 48`. It prints a long password. Save it in
  your password manager. Then store it with the command in
  [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 6, step 5. **Then run
  the script of step 3 again**, so that the server may read it.
- Never send it to anyone, and never put it in GitHub.
- **To change it later:** store the new one as that section says, and press the
  Deploy button for the server.
- **Cost:** free (6 stored keys are free, then 6 cents each a month).
  **At most:** inside the $10 limit.

### 8. Make the dish reader's key

All thirteen preferences go up together (D95), and Claude Haiku reads the
dishes for them. Its key comes from Anthropic, not from Google.

- **First:** claim the credit that comes with your **Claude Max** plan: claude.ai →
  **Settings** → **Billing**, and link it to an organization at
  <https://platform.claude.com>. A new subscriber can do this after 7 days. What is
  not used in a month does not move to the next one.
- **Do:** at <https://platform.claude.com/spending/spend-limits> set the monthly
  limit to **$5** and leave **auto-reload off**. Past it the requests are refused
  until the next month. Make a key. Store it in the black window with the command
  in [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 18, step 2, under the
  name `ketoclub-anthropic-api-key`. **Then run the script of step 3 again**, so
  that the server may read it.
- **If you pay for this credit**, lower Google's limit to $3, so that both together
  stay under $10. In the black window, type `cd ~/KetoClub`, then the
  `gcloud config set project` line of step 7, and then:
  - a card billed in dollars: `BUDGET_AMOUNT=3 deploy/cloud-run/install_cost_cap.sh`
  - a card billed in shekels:
    `BUDGET_CURRENCY=ILS BUDGET_AMOUNT=10 deploy/cloud-run/install_cost_cap.sh`,
    where 10 is what $3 is in shekels. Work it out by today's rate. **Do not
    type 3 there**: that is 3 shekels, and the server would close far too early.
- **To stop Haiku's spending at once**, at any time: delete the key at
  <https://platform.claude.com>. The site keeps working and shows new menus without
  those verdicts.
- Never send the key to anyone, and never put it in GitHub.
- **Cost:** making a key is free. **At most:** what you bought, or the plan's
  credit. When it is used up the requests stop.

### 9. Check the dish reader once

It passed our check, but not yet in the way the server asks it (D93, D94).

- **First:** ask Claude for the file of test dishes. Bring it into the black window:
  the three dots at its top right → **Upload**. It lands in your home folder.
  Never put it in GitHub.
- **Do:** only after your yes to this run. The command is in
  [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 18, "Before it goes on".
- **Cost:** about 3 cents. **At most:** 27 cents.
- **If it does not pass, stop here.** Then you choose: wait, or go up with keto
  only.
- There are two commands. The first is free and prints the cost.
- **It does not say "passed" or "failed".** It saves the answers in a folder called
  `check`. Give that folder to Claude, which compares it with the right answers and
  tells you. To pass: at least 92% right, and no dangerous answer.

### 10. Turn the preferences on

- **Where:** GitHub, where you copied the names in step 4.
- **Do:** add all four in one sitting: `KETOCLUB_DIET_PREFERENCES` = `true`,
  `KETOCLUB_FACTS_PROVIDER` = `Anthropic`, `FACTS_ENGINE` = `model`,
  `FACTS_MODEL` = `claude-haiku-5-5`.
- **Cost:** nothing by itself. After the upload, about one cent for each new
  menu. **At most:** $5 a month. Then the dish reader stops until the next month.

### 11. Press the Deploy button for the server

- **Where:** GitHub → **Actions** → **Deploy** → **Run workflow**. Choose
  **server**. Then open the run and **approve** it.
- **Cost:** about $0 with few users: the first 50 hours of work each month are
  free. **At most:** the $10 limit.
- This is the first moment the server is online.

### 12. Finish the emails and test the off switch

- **Where:** the black window again.
- **Do:** type the `gcloud config set project` line of step 7 again. Then run
  the script of step 3 once more. It adds a daily email when a
  report waits too long. Then
  [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 6: step 7b sends you a
  test email, and step 8 tests the off switch.
- **The next day**, one more look, to see that Google's own count reaches the
  switch: type the `gcloud config set project` line of step 7, and then
  `gcloud functions logs read ketoclub-cost-cap --region europe-west1`. A line
  must say `under budget`. If none does, the limit will not work: close the
  server ([`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 7) and ask for
  help. (If you used `us-central1` in step 3, type it there in place of
  `europe-west1`.)
- **If the test of the off switch fails, close the server now**, with the one
  command at the top of [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 7.
  Until the switch works, nothing stops the spending by itself.
- **During the free trial, probably no real warning will come.** The $10 limit counts what is
  left to pay after Google's credit, so it should stay at 0 until the trial ends.
  The two tests here still work, because their numbers are made up. We have not seen
  this at Google.
- **Do not go on if the email does not arrive or the switch does not work.**
- **Cost:** free. **At most:** inside the $10 limit.

### 13. Press the Deploy button for the web app

- **First:** the date the privacy policy and the terms start from. It is the one
  thing still in square brackets in `assets/legal/`. Tell Claude the date and it
  is filled in for you. The upload stops until this is done.
- **Where:** as in step 11, and choose **web app**. The site's address is in
  [`DEPLOY_WEB.md`](DEPLOY_WEB.md), section 1.
- **Cost:** free. **At most:** $0.

### 14. Try it before you tell people

- **Where:** your phone.
- **Do:** the list in [`RELEASE.md`](RELEASE.md), section 1, "After it, on the
  real site". The review page is the site's address with `/admin` at the end.
- Choose a preference other than keto and open a menu that nobody has opened yet:
  every dish gets an answer. Open it again: the answers are the same, and the
  spending shown at <https://platform.claude.com> does not grow the second time (it can
  take a while to show).
- Send yourself a message from the site's address with `/contact` at the end, and
  find it in Firebase: the web app's project → **Build** → **Firestore
  Database** → `contact_messages`.
- **Cost:** free. **At most:** inside the $10 limit.

### 15. Read the launch restaurants

Until now the map is empty. This puts the restaurants you approved on it. Then each
is read once, so that every pin says how it suits each preference. Claude can help
with each part.

- **First, put them on the map.** Do it on the computer that has the folder with
  the restaurants, with the command in
  [`SEED_FROM_WEBSITES.md`](SEED_FROM_WEBSITES.md), "Keeping a run". It needs the
  password of step 7. It is free. The same page says how to add the four whose menus
  are pictures.
- **Then read them:** only after your yes to the amount, which the first command
  prints: [`DEPLOY_CLOUD_RUN.md`](DEPLOY_CLOUD_RUN.md), section 18, step 5.
- **Last, press the Deploy button for the web app again**, as in step 13. Each upload
  of the site carries a copy of the map as it is at that moment. The site shows the
  copy until the server answers, and the copy of step 13 has no restaurants.
- **Cost:** about half a dollar for 42 restaurants, a rough guess. **At most:**
  the amount you approve.

## After the launch, what stays with you

- **On day 80 of Google's free trial: decide.** Put it in your calendar today. If you
  do nothing, on day 90 Google stops the server, and the map with it. As far
  as we know, about 30 days later it deletes them for good; we could not check the
  30 days, so read what Google writes to you. To go on, press **Upgrade** at
  <https://console.cloud.google.com/billing>. From then on your card pays, and the
  $10 limit is what protects you. So first repeat the two tests of step 12.
- **Once a day:** look for new messages, in the place of step 14. Nothing tells
  you that one arrived. The policy promises an answer to a request about personal
  details within 30 days. An address in a message is there only to answer it.
- **When a message is handled, and after a year at most:** delete it there. The
  privacy policy promises this. It is done by hand (the three dots beside a
  message → **Delete document**).
- **Once a year:** delete old rejected suggestions and handled reports, with the
  command in [`backend/README.md`](../backend/README.md), "Deleting records".

## Not now

- **Sign in with Apple** and the App Store: $99 a year.
- **Google Play:** $25 once.
- **Premium:** off. It can be sold only in the stores, and it waits for sync
  (#658).
- **Tips:** if you want them on the web, open a tip page and write your story
  first ([`TIPS_SETUP.md`](TIPS_SETUP.md), "Web build"). Until then the app
  shows no tip page.
