# Aldewaniah home server

One program that replaces Firestore, the three Cloudflare Workers and GitHub Pages:
website, database, live updates, photos, notifications, AI assistant and daily backups.
It needs Node.js 24 or newer and nothing else.

| Stays online | Why |
|---|---|
| Firebase login | Sends the SMS codes. Accounts stay as they are. |
| Apple/Google push | Phones only accept notifications from them. |
| Cloudflare Tunnel | Gives the PC a safe public address without opening the router. |

Everything private lives in one folder **outside this public repo**: `AldewaniahData` in the
user's home folder (`aldewaniah.db`, `media/`, `backups/`, `service-account.json`, `config.json`).

## Set up the PC (Windows)
1. Install **Node.js** (24 or newer), **Git** and **Ollama**. In a terminal: `ollama pull gemma4:12b` (about 8 GB).
2. Get the project: `git clone https://github.com/Abosallom/Aldewaniah-App.git`
3. Firebase console → Project settings → Service accounts → **Generate new private key**. Save the file as
   `AldewaniahData\service-account.json`. This is a master key: never share it or put it in the project folder.
4. Copy the data: `node server/import.js` (Firebase is only read, never changed).
5. Start: double-click `server\start-windows.cmd`, then open http://localhost:8787
6. Sign in as admin and copy the photos: open the browser console and run
   `BACKEND && firebase.auth().currentUser.getIdToken().then(t => fetch('/api/import-media', {method:'POST', headers:{Authorization:'Bearer '+t}})).then(r => r.json()).then(console.log)`
7. Windows Settings → Power: never sleep. Task Scheduler: run `start-windows.cmd` at startup.
8. Cloudflare dashboard → Zero Trust → Networks → Tunnels: create one, point a **test** address such as
   `home.aldewaniah.com` to `http://localhost:8787`. Add that address in Firebase → Authentication →
   Settings → Authorized domains, and to the API key's allowed websites in Google Cloud.

## Going live
Only after iPhone version 1.3 (the first that knows this server) is on the App Store and members have updated;
older versions stop working at step 2. Best done in the morning, when the diwaniya is quiet.
1. Admin → pause the app. Members see the pause page.
2. Freeze the old database so nothing is written there by mistake: Firebase console → Firestore → Rules, publish
   `rules_version = '2'; service cloud.firestore { match /databases/{db}/documents { match /{any=**} { allow read, write: if false; } } }`
3. Stop the server, run `node server/import.js --replace`, start it, and copy the photos again (step 6 above).
4. In Cloudflare, point `app.aldewaniah.com` to the tunnel. The website and the iPhone app follow on their own.
5. Check it as admin, then un-pause. Members close and reopen the app once.

**To go back:** publish `../firestore.rules` again and point the domain back to GitHub Pages. Anything written
on the PC in between stays on the PC. Never use `--replace` after going live (it does save a backup first).

## Backups
A copy of the database is saved daily in `backups/` (last 14 kept). It is on the same PC, so also sync
`AldewaniahData` to an external drive. `media/` is not included in the daily copy.

## Settings (`AldewaniahData/config.json`, optional)
`{ "port": 8787, "aiModel": "gemma4:12b", "site": "https://app.aldewaniah.com", "keepBackups": 14 }`

## Tests
- Server and website connector: `node --test --test-force-exit server/test/*.test.js`
- iPhone app: run `node server/test/native-host.js`; it prints an address and login tokens for made-up members. Then
  `xcodebuild test` with `TEST_RUNNER_HOME_SERVER=<base>` and `TEST_RUNNER_HOME_TOKEN=<sara>`, plus `TEST_RUNNER_HOME_ADMIN=<admin>`
  and `TEST_RUNNER_HOME_NEW=<new>` for the walkthrough. Without them the same command tests the Google side.

`rules.js` and `../firestore.rules` hold the same policy; until Firebase is retired, change both.
