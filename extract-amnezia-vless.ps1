$ErrorActionPreference = "Stop"

function Pause-BeforeExit {
    Write-Host ""
    Read-Host "Press Enter to exit"
}

function Fail($msg) {
    Write-Host ""
    Write-Host "ERROR: $msg" -ForegroundColor Red
    Pause-BeforeExit
    exit 1
}

function SingleQuote-ForBash($s) {
    return "'" + ($s -replace "'", "'\''") + "'"
}

function Invoke-SshSafe {
    param(
        [string[]]$ArgsArray,
        [string]$RemoteCommand
    )

    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    try {
        $output = & ssh @ArgsArray $RemoteCommand 2>&1
        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $oldEap
    }

    return [PSCustomObject]@{
        ExitCode = $exitCode
        Output   = @($output)
        Text     = ($output -join "`n")
    }
}

function Invoke-SshKeygenNoPassphrase {
    param(
        [string]$KeyPath
    )

    $quotedKeyPath = '"' + $KeyPath.Replace('"', '\"') + '"'

    $psi = New-Object System.Diagnostics.ProcessStartInfo
    $psi.FileName = "ssh-keygen.exe"
    $psi.Arguments = "-q -t ed25519 -f $quotedKeyPath " + '-N ""'
    $psi.UseShellExecute = $false
    $psi.RedirectStandardOutput = $true
    $psi.RedirectStandardError = $true
    $psi.CreateNoWindow = $true

    $process = New-Object System.Diagnostics.Process
    $process.StartInfo = $psi

    [void]$process.Start()

    $stdout = $process.StandardOutput.ReadToEnd()
    $stderr = $process.StandardError.ReadToEnd()

    $process.WaitForExit()

    if ($process.ExitCode -ne 0) {
        if (![string]::IsNullOrWhiteSpace($stdout)) {
            Write-Host $stdout
        }

        if (![string]::IsNullOrWhiteSpace($stderr)) {
            Write-Host $stderr
        }

        Fail "ssh-keygen failed."
    }
}

function Ensure-LocalSshKey {
    param(
        [string]$KeyPath
    )

    $keyDir = Split-Path -Parent $KeyPath
    $pubKeyPath = "$KeyPath.pub"

    if (!(Test-Path -LiteralPath $keyDir)) {
        New-Item -ItemType Directory -Path $keyDir | Out-Null
    }

    if (!(Test-Path -LiteralPath $KeyPath)) {
        Write-Host ""
        Write-Host "Local SSH key not found. Creating a new key:"
        Write-Host $KeyPath -ForegroundColor Cyan

        Invoke-SshKeygenNoPassphrase -KeyPath $KeyPath
    } else {
        Write-Host ""
        Write-Host "Using local SSH key:"
        Write-Host $KeyPath -ForegroundColor Cyan
    }

    if (!(Test-Path -LiteralPath $pubKeyPath)) {
        Fail "Public key file not found: $pubKeyPath"
    }

    return $pubKeyPath
}

function Test-KeyLogin {
    param(
        [string]$Target,
        [string]$KeyPath
    )

    $args = @(
        "-i", $KeyPath,
        "-o", "BatchMode=yes",
        "-o", "PasswordAuthentication=no",
        "-o", "KbdInteractiveAuthentication=no",
        "-o", "ConnectTimeout=10",
        "-o", "StrictHostKeyChecking=accept-new",
        $Target
    )

    $test = Invoke-SshSafe -ArgsArray $args -RemoteCommand "echo SSH_OK"

    return [PSCustomObject]@{
        Ok       = ($test.ExitCode -eq 0 -and $test.Text -match "SSH_OK")
        ExitCode = $test.ExitCode
        Text     = $test.Text
        Args     = $args
    }
}

function Install-PublicKey-Interactive {
    param(
        [string]$Target,
        [string]$PublicKeyPath
    )

    $publicKey = Get-Content -LiteralPath $PublicKeyPath -Raw
    $publicKey = $publicKey.Trim()

    if ([string]::IsNullOrWhiteSpace($publicKey)) {
        Fail "Public key is empty: $PublicKeyPath"
    }

    if ($publicKey -notmatch '^(ssh-ed25519|ssh-rsa|ecdsa-sha2-)') {
        Fail "Public key format looks wrong: $PublicKeyPath"
    }

    $pubB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($publicKey))

    $remoteInstallScript = @'
#!/usr/bin/env bash
set -e

PUB_B64="__PUB_B64__"

PUB="$(printf '%s' "$PUB_B64" | base64 -d | tr -d '\r\n')"

if [ -z "$PUB" ]; then
  echo "PUBLIC_KEY_EMPTY"
  exit 1
fi

case "$PUB" in
  ssh-ed25519*|ssh-rsa*|ecdsa-sha2-*)
    ;;
  *)
    echo "PUBLIC_KEY_BAD_FORMAT"
    exit 1
    ;;
esac

umask 077
mkdir -p "$HOME/.ssh"
touch "$HOME/.ssh/authorized_keys"

if ! grep -qxF "$PUB" "$HOME/.ssh/authorized_keys"; then
  printf '%s\n' "$PUB" >> "$HOME/.ssh/authorized_keys"
fi

chmod 700 "$HOME/.ssh"
chmod 600 "$HOME/.ssh/authorized_keys"

if grep -qxF "$PUB" "$HOME/.ssh/authorized_keys"; then
  echo "SSH_KEY_INSTALLED"
else
  echo "SSH_KEY_INSTALL_CHECK_FAILED"
  exit 1
fi
'@

    $remoteInstallScript = $remoteInstallScript.Replace("__PUB_B64__", $pubB64)

    $installB64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($remoteInstallScript))

    $remoteCommand = "printf '%s' '$installB64' | base64 -d | tr -d '\r' | bash"

    Write-Host ""
    Write-Host "The key is not installed on the server yet."
    Write-Host "A normal interactive SSH connection will start now."
    Write-Host "If the server asks for a password, enter it manually in the console."
    Write-Host ""
    Write-Host "Connection:"
    Write-Host "ssh $Target" -ForegroundColor Cyan
    Write-Host ""

    $oldEap = $ErrorActionPreference
    $ErrorActionPreference = "Continue"

    try {
        & ssh `
            -o StrictHostKeyChecking=accept-new `
            $Target `
            $remoteCommand

        $exitCode = $LASTEXITCODE
    } finally {
        $ErrorActionPreference = $oldEap
    }

    if ($exitCode -ne 0) {
        Fail "SSH key installation failed.

Possible reasons:
- wrong password;
- wrong SSH user;
- SSH access is denied;
- the server does not allow PasswordAuthentication;
- bash or base64 is not installed on the server;
- the user has no write permission for ~/.ssh/authorized_keys."
    }
}

Write-Host ""
Write-Host "=== Amnezia Xray VLESS Reality extractor ==="
Write-Host ""

$sshCmd = Get-Command ssh.exe -ErrorAction SilentlyContinue
if ($null -eq $sshCmd) {
    Fail "ssh.exe not found.

OpenSSH Client is required on Windows.

Check:
ssh -V"
}

$sshKeygenCmd = Get-Command ssh-keygen.exe -ErrorAction SilentlyContinue
if ($null -eq $sshKeygenCmd) {
    Fail "ssh-keygen.exe not found.

OpenSSH Client is required on Windows."
}

$serverIp = Read-Host "Enter server IP address"
if ([string]::IsNullOrWhiteSpace($serverIp)) {
    Fail "Server IP is empty."
}
$serverIp = $serverIp.Trim()

$sshUser = Read-Host "Enter SSH username, for example root, ubuntu, debian, aiops"
if ([string]::IsNullOrWhiteSpace($sshUser)) {
    Fail "SSH user is empty."
}
$sshUser = $sshUser.Trim()

$target = "$sshUser@$serverIp"

Write-Host ""
Write-Host "SSH connection will be made as:"
Write-Host $target -ForegroundColor Cyan

$defaultKeyPath = Join-Path -Path $env:USERPROFILE -ChildPath ".ssh\id_ed25519_amnezia_auto"
$pubKeyPath = Ensure-LocalSshKey -KeyPath $defaultKeyPath

Write-Host ""
Write-Host "Checking key-based login without password..."

$keyTest = Test-KeyLogin -Target $target -KeyPath $defaultKeyPath

if (!$keyTest.Ok) {
    if (![string]::IsNullOrWhiteSpace($keyTest.Text)) {
        Write-Host ""
        Write-Host $keyTest.Text -ForegroundColor DarkGray
    }

    Install-PublicKey-Interactive -Target $target -PublicKeyPath $pubKeyPath

    Write-Host ""
    Write-Host "Checking key-based login without password again..."

    $keyTest = Test-KeyLogin -Target $target -KeyPath $defaultKeyPath

    if (!$keyTest.Ok) {
        if (![string]::IsNullOrWhiteSpace($keyTest.Text)) {
            Write-Host ""
            Write-Host $keyTest.Text
        }

        Fail "Key was installed, but key-based SSH login still failed.

Check manually:
ssh -i `"$defaultKeyPath`" $target

If manual login also fails, possible reasons are:
- the server does not allow PubkeyAuthentication;
- the server does not allow root login by key;
- the wrong user is being used;
- the server has non-standard sshd settings;
- the user's home directory or ~/.ssh permissions are incompatible with StrictModes."
    }
}

Write-Host ""
Write-Host "SSH_OK" -ForegroundColor Green
Write-Host "Using key:"
Write-Host $defaultKeyPath -ForegroundColor Cyan

$sshArgs = $keyTest.Args
$profileName = "Amnezia-$serverIp"

$remoteScript = @'
#!/usr/bin/env bash
set -euo pipefail

SERVER_IP="${1:-}"
PROFILE="${2:-}"

err() {
  echo "ERROR: $*" >&2
  exit 1
}

if [ -z "$SERVER_IP" ] || [ -z "$PROFILE" ]; then
  err "Internal error: missing SERVER_IP or PROFILE."
fi

if [ "$(id -u)" -eq 0 ]; then
  DOCKER=(docker)
elif docker ps >/dev/null 2>&1; then
  DOCKER=(docker)
elif sudo -n docker ps >/dev/null 2>&1; then
  DOCKER=(sudo -n docker)
else
  err "Docker access denied: Need root, docker group access, or sudo -n."
fi

if ! "${DOCKER[@]}" ps >/dev/null 2>&1; then
  err "Docker access denied: Need root, docker group access, or sudo -n."
fi

CONTAINER="$("${DOCKER[@]}" ps --format '{{.Names}}' | grep -Ei 'amnezia.*xray|xray' | head -n 1 || true)"

if [ -z "$CONTAINER" ]; then
  echo "ERROR: Xray container not found." >&2
  echo "" >&2
  echo "Running containers:" >&2
  "${DOCKER[@]}" ps --format 'table {{.Names}}\t{{.Image}}\t{{.Ports}}' >&2 || true
  exit 1
fi

read_config_file() {
  local path="$1"

  if [ -r "$path" ]; then
    cat "$path"
    return 0
  fi

  if command -v sudo >/dev/null 2>&1 && sudo -n test -r "$path" >/dev/null 2>&1; then
    sudo -n cat "$path"
    return 0
  fi

  return 1
}

CFG_JSON=""

if [ -f /opt/amnezia/xray/server.json ]; then
  if CFG_JSON="$(read_config_file /opt/amnezia/xray/server.json 2>/dev/null)"; then
    :
  else
    CFG_JSON=""
  fi
elif command -v sudo >/dev/null 2>&1 && sudo -n test -f /opt/amnezia/xray/server.json >/dev/null 2>&1; then
  if CFG_JSON="$(read_config_file /opt/amnezia/xray/server.json 2>/dev/null)"; then
    :
  else
    CFG_JSON=""
  fi
fi

if [ -z "$CFG_JSON" ]; then
  if command -v sudo >/dev/null 2>&1 && sudo -n true >/dev/null 2>&1; then
    CFG_LIST="$(sudo -n find /opt/amnezia -name '*.json' -type f 2>/dev/null || true)"
  else
    CFG_LIST="$(find /opt/amnezia -name '*.json' -type f 2>/dev/null || true)"
  fi

  while IFS= read -r cfg; do
    [ -z "$cfg" ] && continue

    if candidate="$(read_config_file "$cfg" 2>/dev/null)"; then
      if printf '%s' "$candidate" | grep -q '"realitySettings"'; then
        CFG_JSON="$candidate"
        break
      fi
    fi
  done <<< "$CFG_LIST"
fi

if [ -z "$CFG_JSON" ]; then
  if "${DOCKER[@]}" exec "$CONTAINER" sh -c 'test -f /opt/amnezia/xray/server.json' >/dev/null 2>&1; then
    CFG_JSON="$("${DOCKER[@]}" exec "$CONTAINER" sh -c 'cat /opt/amnezia/xray/server.json' 2>/dev/null || true)"
  fi
fi

if [ -z "$CFG_JSON" ]; then
  err "Xray config not found."
fi

PYTHON_BIN=""

if command -v python3 >/dev/null 2>&1; then
  PYTHON_BIN="python3"
elif command -v python >/dev/null 2>&1; then
  PYTHON_BIN="python"
else
  err "VLESS Reality parameters missing: python3/python not found for JSON parsing."
fi

TMP_JSON="$(mktemp /tmp/amnezia-xray-json.XXXXXX)"
trap 'rm -f "$TMP_JSON"' EXIT

printf '%s' "$CFG_JSON" > "$TMP_JSON"

PARSED="$("$PYTHON_BIN" - "$TMP_JSON" <<'PY'
import sys, json

path = sys.argv[1]

try:
    with open(path, "r", encoding="utf-8") as f:
        data = json.load(f)
except Exception:
    print("PARSE_ERROR")
    sys.exit(0)

inbounds = data.get("inbounds") or []
selected = None

for inbound in inbounds:
    settings = inbound.get("settings") or {}
    clients = settings.get("clients") or []
    stream = inbound.get("streamSettings") or {}

    if not clients:
        continue

    if stream.get("security") == "reality" or stream.get("realitySettings"):
        selected = inbound
        break

if not selected:
    print("MISSING")
    sys.exit(0)

settings = selected.get("settings") or {}
clients = settings.get("clients") or []
client = clients[0] if clients else {}

stream = selected.get("streamSettings") or {}
reality = stream.get("realitySettings") or {}

port = selected.get("port")
uuid = client.get("id") or ""
flow = client.get("flow") or ""
network = stream.get("network") or "tcp"
security = stream.get("security") or ""
server_names = reality.get("serverNames") or []
short_ids = reality.get("shortIds") or []

sni = server_names[0] if server_names else ""
short_id = short_ids[0] if short_ids else ""
private_key = reality.get("privateKey") or ""

values = [
    str(port or ""),
    str(uuid),
    str(flow),
    str(network),
    str(security),
    str(sni),
    str(short_id),
    str(private_key),
]

for value in values:
    print(value)
PY
)"

if [ "$PARSED" = "PARSE_ERROR" ] || [ "$PARSED" = "MISSING" ]; then
  err "VLESS Reality parameters missing."
fi

mapfile -t VALS <<< "$PARSED"

IN_PORT="${VALS[0]:-}"
UUID="${VALS[1]:-}"
FLOW="${VALS[2]:-}"
NETWORK="${VALS[3]:-tcp}"
SECURITY="${VALS[4]:-}"
SNI="${VALS[5]:-}"
SHORT_ID="${VALS[6]:-}"
PRIVATE_KEY="${VALS[7]:-}"

if [ -z "$IN_PORT" ] || [ -z "$UUID" ] || [ -z "$NETWORK" ] || [ -z "$SECURITY" ] || [ -z "$SNI" ] || [ -z "$SHORT_ID" ] || [ -z "$PRIVATE_KEY" ]; then
  err "VLESS Reality parameters missing."
fi

if [ "$SECURITY" != "reality" ]; then
  err "VLESS Reality parameters missing: streamSettings.security is not reality."
fi

XOUT="$("${DOCKER[@]}" exec "$CONTAINER" xray x25519 -i "$PRIVATE_KEY" 2>/dev/null || true)"
PUBLIC_KEY="$(printf '%s\n' "$XOUT" | awk -F': ' '/Public key/ {print $2; exit}')"

if [ -z "$PUBLIC_KEY" ]; then
  err "publicKey calculation failed."
fi

PORTMAP="$("${DOCKER[@]}" port "$CONTAINER" "${IN_PORT}/tcp" 2>/dev/null | head -n 1 || true)"

if [ -n "$PORTMAP" ]; then
  EXTERNAL_PORT="${PORTMAP##*:}"
else
  EXTERNAL_PORT="$IN_PORT"
fi

if [ -z "$EXTERNAL_PORT" ]; then
  EXTERNAL_PORT="$IN_PORT"
fi

make_link() {
  local fp="$1"
  local flow_part=""

  if [ -n "$FLOW" ]; then
    flow_part="&flow=${FLOW}"
  fi

  echo "vless://${UUID}@${SERVER_IP}:${EXTERNAL_PORT}?type=${NETWORK}&security=reality&pbk=${PUBLIC_KEY}&fp=${fp}&sni=${SNI}&sid=${SHORT_ID}${flow_part}#${PROFILE}-${fp}"
}

make_link "firefox"
make_link "safari"
make_link "edge"
'@

$b64 = [Convert]::ToBase64String([System.Text.Encoding]::UTF8.GetBytes($remoteScript))

$safeIpForTmp = ($serverIp -replace '[^0-9A-Za-z_.-]', '_')
$tmpRemote = "/tmp/extract-amnezia-vless-$safeIpForTmp.sh"

$quotedTmp = SingleQuote-ForBash $tmpRemote
$quotedIp = SingleQuote-ForBash $serverIp
$quotedProfile = SingleQuote-ForBash $profileName

$remoteCommand = "printf '%s' '$b64' | base64 -d | tr -d '\r' > $quotedTmp; chmod 700 $quotedTmp; bash $quotedTmp $quotedIp $quotedProfile; rc=`$?; rm -f $quotedTmp; exit `$rc"

Write-Host ""
Write-Host "Connecting to server:"
Write-Host $target -ForegroundColor Cyan
Write-Host ""
Write-Host "Extracting VLESS Reality parameters without changing Docker/nginx/firewall/Amnezia..."

$run = Invoke-SshSafe -ArgsArray $sshArgs -RemoteCommand $remoteCommand

if ($run.ExitCode -ne 0) {
    Write-Host ""
    Write-Host $run.Text

    if ($run.Text -match "Docker access denied") {
        Fail "Docker access denied.

SSH connection works, but the user has no Docker access.

One of the following is required:
- connect as root;
- add the user to the docker group;
- configure sudo -n docker without a password prompt."
    }

    if ($run.Text -match "Xray container not found") {
        Fail "Xray container not found.

SSH connection works and Docker is available, but the Xray container was not found.

There is no running container with a name similar to:
amnezia.*xray
or
xray"
    }

    if ($run.Text -match "Xray config not found") {
        Fail "Xray config not found.

The Xray container was found, but the Amnezia Xray config was not found in:
/opt/amnezia/xray/server.json
or other JSON files inside /opt/amnezia."
    }

    if ($run.Text -match "VLESS Reality parameters missing") {
        Fail "VLESS Reality parameters missing.

The config was found, but the full set of Reality parameters could not be extracted:
- inbound port;
- UUID;
- network;
- security=reality;
- SNI;
- shortId;
- privateKey."
    }

    if ($run.Text -match "publicKey calculation failed") {
        Fail "publicKey calculation failed.

privateKey was found, but the command:
docker exec <container> xray x25519 -i <privateKey>

did not return Public key."
    }

    Fail "Extraction failed."
}

$links = @($run.Output | Where-Object { $_ -match '^vless://' })

if ($links.Count -lt 1) {
    Write-Host ""
    Write-Host $run.Text
    Fail "VLESS links were not produced."
}

$outDir = (Get-Location).Path

if (!(Test-Path -LiteralPath $outDir)) {
    New-Item -ItemType Directory -Path $outDir | Out-Null
}

$safeIpForFile = ($serverIp -replace '[\\/:*?"<>|]', '_')
$outFile = Join-Path -Path $outDir -ChildPath "amnezia-vless-reality-links-$safeIpForFile.txt"

$links | Set-Content -LiteralPath $outFile -Encoding UTF8

Write-Host ""
Write-Host "Done. Links saved to file:" -ForegroundColor Green
Write-Host $outFile
Write-Host ""
Write-Host "VLESS Reality links:"
Write-Host ""

foreach ($link in $links) {
    Write-Host $link
}

Write-Host ""
Write-Host "Recommended fingerprint test order in Shadowrocket:"
Write-Host "1. firefox"
Write-Host "2. safari"
Write-Host "3. edge"
Write-Host ""
Write-Host ""

Pause-BeforeExit