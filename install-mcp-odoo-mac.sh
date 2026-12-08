#!/bin/bash
# Installation du serveur MCP Odoo (mcp-server-odoo) pour Claude Desktop
# Edite directement le fichier de config JSON (pas besoin de la CLI `claude`)
set -euo pipefail

echo "=== Installation MCP Server Odoo ==="
echo ""

# 1. Verifier/installer les Xcode Command Line Tools (fournissent python3, git, etc.)
if ! xcode-select -p &>/dev/null; then
    echo "Outils de developpement Mac (Xcode Command Line Tools) non trouves, installation..."
    xcode-select --install
    echo "Une fenetre va s'ouvrir : cliquez sur 'Installer', puis patientez (peut prendre plusieurs minutes)."
    until xcode-select -p &>/dev/null; do
        sleep 5
    done
    echo "Outils de developpement installes."
fi
echo ""

if ! command -v python3 &>/dev/null; then
    echo "Erreur : python3 introuvable meme apres l'installation des outils de developpement."
    exit 1
fi

# 2. Verifier/installer uv (fournit uvx)
if ! command -v uvx &>/dev/null; then
    echo "uvx non trouve, installation de uv..."
    curl -LsSf https://astral.sh/uv/install.sh | sh
    export PATH="$HOME/.local/bin:$PATH"
fi
UVX_PATH=$(command -v uvx)
echo "uvx trouve : $UVX_PATH"
echo ""

# 3. Demander les identifiants Odoo
echo "Pour info :"
echo "  - URL Odoo : l'adresse de votre instance (ex: https://nalios.odoo.com)"
echo "  - Base de donnees : visible dans le selecteur de base au login, ou dans l'URL"
echo "  - Email / utilisateur : votre identifiant de connexion Odoo"
echo "  - Cle API : Odoo > votre profil (en haut a droite) > Compte > Securite du compte > Nouvelle cle API"
echo ""
read -rp "Nom du serveur MCP (ex: odoo) [odoo] : " MCP_NAME </dev/tty
MCP_NAME="${MCP_NAME:-odoo}"
read -rp "URL Odoo (ex: https://nalios.odoo.com) : " ODOO_URL </dev/tty
read -rp "Nom de la base de donnees : " ODOO_DB </dev/tty
read -rp "Email / utilisateur Odoo : " ODOO_USER </dev/tty
read -rsp "Cle API Odoo : " ODOO_API_KEY </dev/tty
echo ""
echo ""

# 4. Mettre a jour la config Claude Desktop
update_config() {
    local config_path="$1"
    local label="$2"

    mkdir -p "$(dirname "$config_path")"
    if [ ! -f "$config_path" ]; then
        echo "{}" > "$config_path"
    fi

    python3 - "$config_path" "$UVX_PATH" "$ODOO_URL" "$ODOO_DB" "$ODOO_USER" "$ODOO_API_KEY" "$label" "$MCP_NAME" <<'EOF'
import json, re, sys, urllib.request
from urllib.parse import urlsplit

config_path, uvx_path, url, db, user, api_key, label, mcp_name = sys.argv[1:9]

if "://" not in url:
    url = "https://" + url
_parts = urlsplit(url.strip())
_clean = f"{_parts.scheme}://{_parts.netloc}"
if _clean != url.strip().rstrip("/"):
    print(f"URL Odoo nettoyee : {url} -> {_clean}")
url = _clean

with open(config_path) as f:
    config = json.load(f)

config.setdefault("mcpServers", {})

config["mcpServers"][mcp_name] = {
    "command": uvx_path,
    "args": ["mcp-server-odoo@0.9.0"],
    "env": {
        "ODOO_URL": url,
        "ODOO_DB": db,
        "ODOO_USER": user,
        "ODOO_API_KEY": api_key,
        "ODOO_YOLO": "true",
        "ODOO_MCP_DEFAULT_LIMIT": "100",
        "ODOO_MCP_MAX_LIMIT": "1000",
    },
}

major = None
try:
    req = urllib.request.Request(
        url.rstrip("/") + "/web/webclient/version_info",
        data=b'{"jsonrpc":"2.0","method":"call","params":{}}',
        headers={"Content-Type": "application/json"},
    )
    with urllib.request.urlopen(req, timeout=15) as r:
        major = int(re.search(r"\d+", json.load(r)["result"]["server_version"]).group())
except Exception:
    pass

if major is None:
    print("Version d'Odoo non detectee, protocole automatique conserve.")
elif major < 19:
    config["mcpServers"][mcp_name]["env"]["ODOO_RPC_TRANSPORT"] = "xmlrpc"
    print(f"Odoo {major} detecte : ajout de ODOO_RPC_TRANSPORT=xmlrpc (l'API JSON-2 n'existe qu'a partir d'Odoo 19).")
else:
    print(f"Odoo {major} detecte : protocole automatique (JSON-2).")

with open(config_path, "w") as f:
    json.dump(config, f, indent=2)

print(f"{label} mis a jour : {config_path}")
EOF
}

# Claude Desktop
DESKTOP_CONFIG="$HOME/Library/Application Support/Claude/claude_desktop_config.json"
if [ -d "$HOME/Library/Application Support/Claude" ]; then
    update_config "$DESKTOP_CONFIG" "Claude Desktop"
else
    echo "Claude Desktop non detecte ($DESKTOP_CONFIG) - etape ignoree."
fi

echo ""
echo "=== Termine ==="
echo "Redemarre Claude Desktop pour activer le serveur MCP '$MCP_NAME'."
