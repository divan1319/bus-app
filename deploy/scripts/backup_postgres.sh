#!/usr/bin/env bash
set -euo pipefail

SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
REPO_ROOT="$(cd "${SCRIPT_DIR}/../.." && pwd)"
ENV_FILE="${1:-${REPO_ROOT}/.env.prod}"
COMPOSE_FILE="${REPO_ROOT}/compose.prod.yaml"

if [[ ! -f "${ENV_FILE}" ]]; then
    echo "ERROR: Environment file not found: ${ENV_FILE}" >&2
    exit 1
fi

set -a
# shellcheck source=/dev/null
source "${ENV_FILE}"
set +a

POSTGRES_USER="${POSTGRES_USER:-busapp}"
POSTGRES_DB="${POSTGRES_DB:-busapp}"
BACKUP_DIR="${BACKUP_DIR:-/var/backups/busapp}"
BACKUP_RETENTION_DAYS="${BACKUP_RETENTION_DAYS:-14}"

mkdir -p "${BACKUP_DIR}"

TIMESTAMP="$(date -u +%Y%m%d_%H%M%S)"
DUMP_FILE="${BACKUP_DIR}/${POSTGRES_DB}_${TIMESTAMP}.dump"

echo "[$(date -u +%FT%TZ)] Starting PostgreSQL backup (schemas: public + admin) -> ${DUMP_FILE}"

docker compose -f "${COMPOSE_FILE}" --env-file "${ENV_FILE}" exec -T postgres \
    pg_dump -U "${POSTGRES_USER}" -d "${POSTGRES_DB}" --format=custom --no-owner \
    > "${DUMP_FILE}"

if [[ ! -s "${DUMP_FILE}" ]]; then
    echo "ERROR: Dump file is empty: ${DUMP_FILE}" >&2
    rm -f "${DUMP_FILE}"
    exit 1
fi

chmod 600 "${DUMP_FILE}"
echo "[$(date -u +%FT%TZ)] Backup completed ($(du -h "${DUMP_FILE}" | cut -f1))"

if [[ -n "${RCLONE_REMOTE:-}" ]]; then
    if command -v rclone >/dev/null 2>&1; then
        echo "[$(date -u +%FT%TZ)] Uploading backup to ${RCLONE_REMOTE}"
        rclone copy "${DUMP_FILE}" "${RCLONE_REMOTE}"
        echo "[$(date -u +%FT%TZ)] Offsite upload completed"
    else
        echo "WARNING: RCLONE_REMOTE is set but 'rclone' is not installed; skipping offsite upload." >&2
    fi
fi

find "${BACKUP_DIR}" -type f -name "${POSTGRES_DB}_*.dump" -mtime "+${BACKUP_RETENTION_DAYS}" -delete
echo "[$(date -u +%FT%TZ)] Pruned local backups older than ${BACKUP_RETENTION_DAYS} days"
