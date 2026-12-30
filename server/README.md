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
Only after the iPhone app that uses this server is on the App Store. Then: pause the app (admin → maintenance),
stop the server, `node server/import.js --replace`, start it, copy the photos again, and point
`app.aldewaniah.com` to the tunnel. Never use `--replace` after going live (it does save a backup first).

## Backups
A copy of the database is saved daily in `backups/` (last 14 kept). It is on the same PC, so also sync
`AldewaniahData` to an external drive. `media/` is not included in the daily copy.

## Settings (`AldewaniahData/config.json`, optional)
`{ "port": 8787, "aiModel": "gemma4:12b", "site": "https://app.aldewaniah.com", "keepBackups": 14 }`

## Tests
`node --test --test-force-exit server/test/*.test.js`

`rules.js` and `../firestore.rules` hold the same policy; until Firebase is retired, change both.
