# Aldewaniah server

One program that replaces Firestore, the three Cloudflare Workers and GitHub Pages:
website, database, live updates, photos, notifications, AI assistant and daily backups.
It needs Node.js 24 or newer and nothing else.

| Stays online | Why |
|---|---|
| Firebase login | Sends the SMS codes. Accounts stay as they are. |
| Apple/Google push | Phones only accept notifications from them. |
| Cloudflare Tunnel | Gives the server a safe public address without opening any door to it. |

Everything private lives in one folder **outside this public repo**: `AldewaniahData` in the
user's home folder (`aldewaniah.db`, `media/`, `backups/`, `service-account.json`, `config.json`).

## Set up on Oracle's free server in Saudi Arabia (the plan since 2026-12-31)
Free limits checked that day: 2 ARM cores, 12 GB memory, 200 GB disk, 10 TB traffic a month, only in the
**home region** picked at sign-up (Riyadh `me-riyadh-1` or Jeddah `me-jeddah-1`), which can't be changed later.
1. The owner opens the Oracle Cloud account (it asks for a phone and a card) and picks the home region.
2. Compute → Create instance: image **Ubuntu 24.04**, shape **VM.Standard.A1.Flex**, 2 OCPU, 12 GB, boot volume 100 GB,
   and save the SSH key. "Out of host capacity" means no free machine right now: try again later.
3. On the server: `curl -fsSLO https://raw.githubusercontent.com/Abosallom/Aldewaniah-App/main/server/setup-linux.sh && sudo bash setup-linux.sh`
   It installs everything, starts the server at every boot, and never touches existing data. Run it again to update.

### After the setup
The data folder is `/var/lib/aldewaniah`. Then follow the Windows steps below from step 3, with these differences:
- Put the key at `/var/lib/aldewaniah/service-account.json` and give it to the server: `sudo chown aldewaniah: <file> && sudo chmod 600 <file>`.
- Commands run as the server's user: `sudo -u aldewaniah ALDEWANIAH_DATA=/var/lib/aldewaniah node /opt/aldewaniah/server/import.js`.
- Start, stop, read the log: `sudo systemctl start|stop aldewaniah`, `journalctl -u aldewaniah`.
- The tunnel: `sudo cloudflared service install <token from the Cloudflare dashboard>`. No port needs opening in Oracle.
- **Keep a copy elsewhere.** Oracle can take back a free server it finds idle (under 20% processor, network and memory for
  7 days; the assistant's model staying in memory should keep it above that) or change the free limits, as it did in August 2026.
  Link the home PC (below): it brings home a full copy every hour.

The assistant has no graphics card there, so it uses a small model (`gemma4:e2b`) with short answers,
unless the home PC is linked.

### Link the home PC (strong AI + a second copy of the data)
The PC calls the server over SSH, so nothing at home is opened to the internet. When the PC is off, the app keeps
working and the assistant falls back to the small model.
1. On the PC: install Node.js, Git and Ollama, `ollama pull gemma4:12b`, clone the project, and make a key:
   `ssh-keygen -t ed25519 -N "" -C home-pc -f %USERPROFILE%\.ssh\aldewaniah`
2. On the server: `sudo PC_KEY="<contents of aldewaniah.pub>" bash /opt/aldewaniah/server/setup-linux.sh`, then read the copy key:
   `sudo cat /var/lib/aldewaniah/pc-key` (a secret: it opens all the data).
3. On the PC, in `AldewaniahCopy` in the user's home folder, create `link.json`:
   `{ "host": "<server address>", "sshKey": "C:/Users/<name>/.ssh/aldewaniah", "copyKey": "<the copy key>" }`
4. Run `server\start-pc-link.cmd` at startup (Task Scheduler), and set Windows never to sleep. `last-copy.json` shows the last good copy.

The copy is refreshed every hour, with one database per day kept for 30 days. Things members delete leave it after 30 days.
**If the cloud server is lost:** `AldewaniahCopy` is a complete data folder. Set `ALDEWANIAH_DATA` to it, add
`service-account.json`, start `start-windows.cmd`, and point the tunnel at the PC.

## Set up a Windows PC instead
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
A copy of the database is saved daily in `backups/` (last 14 kept). It is on the same machine, so also copy
the data folder somewhere else. `media/` is not included in the daily copy.

## Settings (`config.json` in the data folder, optional)
`{ "port": 8787, "aiModel": "gemma4:12b", "aiTokens": 700, "aiSeconds": 90, "aiKeep": "30m", "site": "https://app.aldewaniah.com", "keepBackups": 14 }`

## Tests
- The Linux setup runs for real on a throwaway ARM machine after every change here (GitHub → Actions → Server on Linux).
- Server and website connector: `node --test --test-force-exit server/test/*.test.js`
- iPhone app: run `node server/test/native-host.js`; it prints an address and login tokens for made-up members. Then
  `xcodebuild test` with `TEST_RUNNER_HOME_SERVER=<base>` and `TEST_RUNNER_HOME_TOKEN=<sara>`, plus `TEST_RUNNER_HOME_ADMIN=<admin>`
  and `TEST_RUNNER_HOME_NEW=<new>` for the walkthrough. Without them the same command tests the Google side.

`rules.js` and `../firestore.rules` hold the same policy; until Firebase is retired, change both.
