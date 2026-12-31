#!/usr/bin/env bash
# Dockerless local deploy for Decepticon.
#
# The supported production path is the Docker Compose stack
# (`make smoke` / `make dogfood`, see README "Install"). This script is for
# hosts where Docker is unavailable (CI sandboxes, restricted VMs): it
# provisions a local `.env` with generated installation secrets, syncs the
# locked Python environment with uv, and serves the LangGraph API
# (in-memory runtime, no Postgres/Neo4j/LiteLLM sidecars) on
# ${DECEPTICON_LOCAL_PORT:-2024}.
#
# Requirements: Python 3.13 (or $UV_PYTHON pointing at one) and uv.
# Agent runs additionally need a real LLM provider key in `.env`
# (ANTHROPIC_API_KEY etc.); without one the graphs still load in the
# factory's no-credentials fallback mode, but no model turn will succeed.
set -euo pipefail

cd "$(dirname "$0")/.."

if ! command -v uv >/dev/null 2>&1; then
  echo "error: uv not found on PATH (install: pip install uv)" >&2
  exit 1
fi

# --- .env ------------------------------------------------------------------
# Mirror the launcher/make-smoke secret set so `docker compose config` and
# the Python settings both see non-empty installation secrets. Existing
# values are never overwritten.
if [ ! -f .env ]; then
  cp .env.example .env
  python3 - <<'PYEOF'
import re
import secrets
from pathlib import Path

path = Path(".env")
text = path.read_text()
secrets_map = {
    "LITELLM_MASTER_KEY": "sk-" + secrets.token_hex(32),
    "LITELLM_SALT_KEY": "sk-" + secrets.token_hex(32),
    "POSTGRES_PASSWORD": secrets.token_hex(24),
    "NEO4J_PASSWORD": secrets.token_hex(32),
    "BHCE_POSTGRES_PASSWORD": secrets.token_hex(24),
    "BHCE_NEO4J_PASSWORD": secrets.token_hex(32),
    "BHCE_DEFAULT_ADMIN_PASSWORD": "Bhce-" + secrets.token_hex(16) + "-9!",
    "BHCE_JWT_SIGNING_KEY": secrets.token_hex(32),
    "DECEPTICON_QUANTUM_API_TOKEN": secrets.token_hex(32),
}
for key, value in secrets_map.items():
    text, count = re.subn(rf"^{key}=.*$", f"{key}={value}", text, flags=re.M)
    if count == 0:
        text += f"\n{key}={value}\n"
path.write_text(text)
print("[deploy-local] created .env with generated installation secrets")
PYEOF
fi

# --- Python environment -----------------------------------------------------
# --frozen keeps the checked-in uv.lock authoritative.
uv sync --frozen

# --- Serve ------------------------------------------------------------------
port="${DECEPTICON_LOCAL_PORT:-2024}"
host="${DECEPTICON_LOCAL_HOST:-0.0.0.0}"
echo "[deploy-local] LangGraph API on http://${host}:${port} (docs: /docs, health: /ok)"
exec uv run --no-sync langgraph dev \
  --host "$host" \
  --port "$port" \
  --no-browser \
  --no-reload
