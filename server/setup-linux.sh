#!/usr/bin/env bash
# Sets up the Aldewaniah server on a fresh Ubuntu 24.04 machine (made for Oracle's free ARM server).
# Run:  sudo bash setup-linux.sh        Safe to run again: it then updates the app and keeps all data.
# To link the home PC:  sudo PC_KEY="ssh-ed25519 AAAA... home-pc" bash setup-linux.sh
set -euo pipefail
[ "$(id -u)" = 0 ] || { echo "Run it with sudo."; exit 1; }
REPO=${REPO:-https://github.com/Abosallom/Aldewaniah-App.git}
MODEL=${AI_MODEL:-gemma4:e2b}
APP=/opt/aldewaniah; DATA=/var/lib/aldewaniah
case "$(uname -m)" in aarch64) ARCH=arm64;; x86_64) ARCH=x64;; *) echo "Unsupported processor"; exit 1;; esac

echo "== 1/5 basics"
export DEBIAN_FRONTEND=noninteractive
apt-get update -q; apt-get install -yq git curl ca-certificates xz-utils zstd

echo "== 2/5 Node.js"
if ! /usr/local/bin/node -e 'process.exit(+process.versions.node.split(".")[0] >= 24 ? 0 : 1)' 2>/dev/null; then
  T=$(mktemp -d); cd "$T"
  curl -fsSLO https://nodejs.org/dist/latest-v24.x/SHASUMS256.txt
  F=$(grep -o "node-v[0-9.]*-linux-$ARCH.tar.xz" SHASUMS256.txt | head -1)
  curl -fsSLO "https://nodejs.org/dist/latest-v24.x/$F"
  grep " $F\$" SHASUMS256.txt | sha256sum -c -
  mkdir -p /opt/node; tar -xJf "$F" -C /opt/node --strip-components=1
  ln -sf /opt/node/bin/node /usr/local/bin/node; cd /; rm -rf "$T"
fi

echo "== 3/5 the app"
id aldewaniah >/dev/null 2>&1 || useradd --system --home-dir "$DATA" --shell /usr/sbin/nologin aldewaniah
if [ -d "$APP/.git" ]; then git -C "$APP" pull -q --ff-only; else git clone -q --depth 1 "$REPO" "$APP"; fi
install -d -o aldewaniah -g aldewaniah -m 700 "$DATA"
if [ ! -f "$DATA/config.json" ]; then
  # Short answers and a model that stays loaded: this machine has no graphics card.
  echo "{ \"aiModel\": \"$MODEL\", \"aiTokens\": 220, \"aiSeconds\": 85, \"aiKeep\": -1 }" > "$DATA/config.json"
  chown aldewaniah:aldewaniah "$DATA/config.json"
fi
if [ -n "${PC_KEY:-}" ]; then
  # The PC may only lend its AI (11435) and reach the server's own port. No shell, no files, nothing else.
  id pclink >/dev/null 2>&1 || useradd --system --create-home --shell /usr/sbin/nologin pclink
  install -d -o pclink -g pclink -m 700 /home/pclink/.ssh
  echo "restrict,port-forwarding,permitlisten=\"127.0.0.1:11435\",permitopen=\"127.0.0.1:8787\" $PC_KEY" > /home/pclink/.ssh/authorized_keys
  chown pclink:pclink /home/pclink/.ssh/authorized_keys; chmod 600 /home/pclink/.ssh/authorized_keys
  /usr/local/bin/node -e 'const fs=require("fs"),f=process.argv[1],c=JSON.parse(fs.readFileSync(f));c.pcAi=c.pcAi||{url:"http://127.0.0.1:11435",model:process.argv[2]};fs.writeFileSync(f,JSON.stringify(c,null,2))' "$DATA/config.json" "${PC_MODEL:-gemma4:12b}"
fi
cat > /etc/systemd/system/aldewaniah.service <<UNIT
[Unit]
Description=Aldewaniah server
Wants=network-online.target
After=network-online.target
[Service]
User=aldewaniah
Environment=ALDEWANIAH_DATA=$DATA
ExecStart=/usr/local/bin/node $APP/server/server.js
Restart=always
RestartSec=5
NoNewPrivileges=true
ProtectSystem=strict
ProtectHome=true
PrivateTmp=true
ReadWritePaths=$DATA
[Install]
WantedBy=multi-user.target
UNIT
systemctl daemon-reload; systemctl enable -q aldewaniah; systemctl restart aldewaniah

echo "== 4/5 the assistant (Ollama, $MODEL)"
command -v ollama >/dev/null || curl -fsSL https://ollama.com/install.sh | sh
systemctl enable -q --now ollama   # its installer skips this when the machine has only just started
for _ in $(seq 30); do curl -fs http://127.0.0.1:11434/api/version >/dev/null && break; sleep 1; done
ollama pull "$MODEL" > /tmp/ollama-pull.log 2>&1 || { tail -c 400 /tmp/ollama-pull.log; echo; echo "Could not download the model; everything else still works. Later: ollama pull $MODEL"; }

echo "== 5/5 Cloudflare Tunnel program"
if ! command -v cloudflared >/dev/null; then
  curl -fsSL https://pkg.cloudflare.com/cloudflare-main.gpg -o /usr/share/keyrings/cloudflare-main.gpg
  echo "deb [signed-by=/usr/share/keyrings/cloudflare-main.gpg] https://pkg.cloudflare.com/cloudflared any main" > /etc/apt/sources.list.d/cloudflared.list
  apt-get update -q; apt-get install -yq cloudflared
fi

for _ in $(seq 20); do curl -fs http://127.0.0.1:8787/health >/dev/null && break; sleep 1; done
curl -fsS http://127.0.0.1:8787/health && echo && echo "Ready. Data is in $DATA. Next: server/README.md, 'After the setup'."
